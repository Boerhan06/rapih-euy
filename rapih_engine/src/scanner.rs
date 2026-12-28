use crate::fs_utils::{self, DriveConcurrencyGate, DriveProfile};
use crate::models::{
    category_display_label, format_bytes, CategorySummary, FileCategory, ScanResult, ScannedFile,
};
use rayon::prelude::*;
use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::{self, Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime};
use walkdir::WalkDir;

const MAX_UI_ITEMS: usize = 800;

#[derive(Debug, Clone)]
pub struct ScanProgressUpdate {
    pub phase: String,
    pub progress: f64,
    pub scanned_files: usize,
    pub candidates_found: usize,
    pub reclaimable_bytes: u64,
    pub worker_summary: String,
    pub current_target: String,
}

const DRIVE_ROOT_MIN_DUP_BYTES: u64 = 512 * 1024; // 512 KB for whole-drive scans
const FOLDER_MIN_DUP_BYTES: u64 = 4096; // 4 KB for targeted folder scans
const FULL_HASH_MAX_BYTES: u64 = 32 * 1024 * 1024; // Full BLAKE3 up to 32 MB; 5-point sample above

#[derive(Clone)]
struct DirWalkTask {
    path: PathBuf,
    is_temp_dir: bool,
    max_depth: usize,
    collect_duplicates: bool,
    min_dup_bytes: u64,
    skip_root_empty_check: bool,
}

struct CacheTargetSpec {
    path: PathBuf,
    label: String,
    category: FileCategory,
    reason: &'static str,
    recommended: bool,
    min_bytes: u64,
}

struct ProgressTracker<F> {
    scanned_files: AtomicUsize,
    candidates_found: AtomicUsize,
    reclaimable_bytes: AtomicU64,
    worker_summary: String,
    emitter: Mutex<(Instant, String, F)>,
}

impl<F: FnMut(ScanProgressUpdate) + Send> ProgressTracker<F> {
    fn new(worker_summary: String, on_progress: F) -> Self {
        Self {
            scanned_files: AtomicUsize::new(0),
            candidates_found: AtomicUsize::new(0),
            reclaimable_bytes: AtomicU64::new(0),
            worker_summary,
            emitter: Mutex::new((Instant::now() - Duration::from_secs(1), String::new(), on_progress)),
        }
    }

    fn emit(&self, phase: &str, progress: f64, current_target: &str, force: bool) {
        let mut guard = self.emitter.lock().unwrap_or_else(|e| e.into_inner());
        let phase_changed = guard.1 != phase;
        if !force && !phase_changed && guard.0.elapsed() < Duration::from_millis(120) {
            return;
        }
        guard.0 = Instant::now();
        guard.1 = phase.to_string();
        (guard.2)(ScanProgressUpdate {
            phase: phase.to_string(),
            progress: progress.clamp(0.0, 1.0),
            scanned_files: self.scanned_files.load(Ordering::Relaxed),
            candidates_found: self.candidates_found.load(Ordering::Relaxed),
            reclaimable_bytes: self.reclaimable_bytes.load(Ordering::Relaxed),
            worker_summary: self.worker_summary.clone(),
            current_target: current_target.to_string(),
        });
    }

    fn record_hit(&self, bytes: u64) {
        self.candidates_found.fetch_add(1, Ordering::Relaxed);
        self.reclaimable_bytes.fetch_add(bytes, Ordering::Relaxed);
    }
}

pub struct Scanner;

impl Scanner {
    pub fn scan_recommendations(custom_targets: Option<Vec<PathBuf>>) -> ScanResult {
        Self::scan_recommendations_with_progress(custom_targets, true, None, |_| {})
    }

    pub fn scan_recommendations_with_progress<F>(
        custom_targets: Option<Vec<PathBuf>>,
        include_duplicates: bool,
        cancel_flag: Option<&AtomicBool>,
        on_progress: F,
    ) -> ScanResult
    where
        F: FnMut(ScanProgressUpdate) + Send,
    {
        let start_time = Instant::now();
        let profiles = fs_utils::detect_drive_profiles();
        let gate = Arc::new(DriveConcurrencyGate::from_profiles(&profiles));
        let excluded_exact = Self::excluded_exact_roots();

        let normalized_targets = custom_targets.and_then(|targets| {
            let mut seen = HashSet::new();
            let mut out = Vec::new();
            for t in targets {
                let resolved = Self::normalize_target_path(t);
                if !resolved.exists() {
                    continue;
                }
                let key = resolved.to_string_lossy().to_lowercase();
                if seen.insert(key) {
                    out.push(resolved);
                }
            }
            if out.is_empty() {
                None
            } else {
                Some(out)
            }
        });

        let is_default_os_scan = normalized_targets.is_none();
        let target_list_for_summary: Vec<PathBuf> = match &normalized_targets {
            Some(v) => v.clone(),
            None => vec![Self::os_drive_root()],
        };
        let worker_summary = Self::format_worker_summary(&target_list_for_summary, &profiles);
        let scanned_targets: Vec<String> = target_list_for_summary
            .iter()
            .map(|p| p.to_string_lossy().to_string())
            .collect();

        let tracker = ProgressTracker::new(worker_summary.clone(), on_progress);
        tracker.emit("Menyiapkan pemindaian", 0.03, "", true);

        let mut include_os_cleanable_zones = is_default_os_scan;
        let mut custom_scan_targets: Vec<PathBuf> = Vec::new();

        if let Some(targets) = normalized_targets {
            let os_root_norm = Self::os_drive_root().to_string_lossy().to_lowercase();
            for target in targets {
                let t_norm = Self::normalize_drive_key(&target);
                if t_norm == os_root_norm {
                    include_os_cleanable_zones = true;
                } else {
                    custom_scan_targets.push(target);
                }
            }
        }

        let mut candidate_items: Vec<ScannedFile> = Vec::new();
        let mut dup_candidates: Vec<(u64, PathBuf)> = Vec::new();

        // Phase 1: Grouped OS caches (Temp/Dev/App/Runtime) when scanning default or OS drive root
        if include_os_cleanable_zones && !Self::is_cancelled(cancel_flag) {
            let cache_specs = Self::collect_all_cache_specs();
            tracker.emit("Memindai cache aplikasi & dev", 0.12, "", true);

            let cache_hits: Vec<ScannedFile> = cache_specs
                .par_iter()
                .filter_map(|spec| {
                    if Self::is_cancelled(cancel_flag) {
                        return None;
                    }
                    if !spec.path.exists()
                        || !spec.path.is_dir()
                        || fs_utils::is_reparse_point(&spec.path)
                        || Self::is_excluded_exact(&spec.path, &excluded_exact)
                    {
                        return None;
                    }
                    tracker.scanned_files.fetch_add(1, Ordering::Relaxed);
                    let path_str = spec.path.to_string_lossy().to_string();
                    tracker.emit("Memindai cache aplikasi & dev", 0.22, &path_str, false);

                    let size = fs_utils::dir_size_bytes_with_gate(&spec.path, &gate);
                    if size < spec.min_bytes {
                        return None;
                    }

                    tracker.record_hit(size);
                    Some(ScannedFile {
                        id: format!("cache_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                        path: path_str,
                        filename: spec.label.clone(),
                        size_bytes: size,
                        human_size: format_bytes(size),
                        category: spec.category.clone(),
                        reason: spec.reason.to_string(),
                        last_modified: None,
                        hash: None,
                        recommended_for_deletion: spec.recommended,
                        is_dir: true,
                        media_type: None,
                    })
                })
                .collect();

            candidate_items.extend(cache_hits);
        }

        // Phase 2: Build parallel directory walk tasks (OS temp + user dirs + custom targets/drives)
        let mut walk_tasks: Vec<DirWalkTask> = Vec::new();
        let mut pre_scanned_items: Vec<ScannedFile> = Vec::new();
        let mut pre_dup_candidates: Vec<(u64, PathBuf)> = Vec::new();

        if include_os_cleanable_zones && !Self::is_cancelled(cancel_flag) {
            for temp_dir in Self::default_temp_dirs() {
                Self::expand_target_into_tasks(
                    &temp_dir,
                    true,
                    4,
                    false,
                    FOLDER_MIN_DUP_BYTES,
                    &excluded_exact,
                    &mut walk_tasks,
                    &mut pre_scanned_items,
                    &mut pre_dup_candidates,
                );
            }

            for user_dir in Self::default_user_dirs() {
                Self::expand_target_into_tasks(
                    &user_dir,
                    false,
                    4,
                    include_duplicates,
                    FOLDER_MIN_DUP_BYTES,
                    &excluded_exact,
                    &mut walk_tasks,
                    &mut pre_scanned_items,
                    &mut pre_dup_candidates,
                );
            }

            // Optional safe loose files on C:\ root only (max_depth 1)
            let os_root = Self::os_drive_root();
            if os_root.exists() {
                Self::collect_root_loose_files(
                    &os_root,
                    &excluded_exact,
                    &mut pre_scanned_items,
                );
            }
        }

        for target in &custom_scan_targets {
            if Self::is_cancelled(cancel_flag) {
                break;
            }
            if fs_utils::is_reparse_point(target) || Self::is_excluded_exact(target, &excluded_exact)
            {
                continue;
            }
            if target.is_file() {
                if let Some(item) = Self::classify_file_candidate(target, false, None) {
                    pre_scanned_items.push(item);
                }
                if include_duplicates {
                    if let Ok(m) = fs::symlink_metadata(target) {
                        if m.len() > 4096 {
                            pre_dup_candidates.push((m.len(), target.clone()));
                        }
                    }
                }
                continue;
            }
            let is_temp_target = Self::is_system_temp_target(target);
            let min_dup_bytes = if Self::is_drive_root(target) {
                DRIVE_ROOT_MIN_DUP_BYTES
            } else {
                FOLDER_MIN_DUP_BYTES
            };
            Self::expand_target_into_tasks(
                target,
                is_temp_target,
                6,
                include_duplicates && !is_temp_target,
                min_dup_bytes,
                &excluded_exact,
                &mut walk_tasks,
                &mut pre_scanned_items,
                &mut pre_dup_candidates,
            );
        }

        for item in &pre_scanned_items {
            tracker.record_hit(item.size_bytes);
        }
        candidate_items.extend(pre_scanned_items);
        dup_candidates.extend(pre_dup_candidates);

        // Execute all directory walk tasks in parallel, gated per physical drive
        if !walk_tasks.is_empty() && !Self::is_cancelled(cancel_flag) {
            tracker.emit("Memindai file & folder", 0.35, "", true);

            let walk_results: Vec<(Vec<ScannedFile>, Vec<(u64, PathBuf)>)> = walk_tasks
                .par_iter()
                .map(|task| {
                    if Self::is_cancelled(cancel_flag) {
                        return (Vec::new(), Vec::new());
                    }
                    let _permit = gate.acquire(&task.path);
                    Self::execute_walk_task(task, &excluded_exact, cancel_flag, &tracker)
                })
                .collect();

            for (items, dups) in walk_results {
                candidate_items.extend(items);
                dup_candidates.extend(dups);
            }
        }

        // Phase 3: Parallel 2-stage BLAKE3 duplicate verification (no extra directory walk)
        let mut duplicate_items: Vec<ScannedFile> = Vec::new();
        if include_duplicates && !dup_candidates.is_empty() && !Self::is_cancelled(cancel_flag) {
            duplicate_items = Self::resolve_duplicates_parallel(
                dup_candidates,
                &gate,
                cancel_flag,
                &tracker,
            );
        }

        // Phase 4: Merge deterministically by unique lowercase path (preferring Duplicate over non-temp large/media/archive hits)
        let mut by_path: HashMap<String, ScannedFile> = HashMap::with_capacity(
            candidate_items.len() + duplicate_items.len(),
        );

        for item in candidate_items {
            let key = item.path.to_lowercase();
            by_path.entry(key).or_insert(item);
        }

        for dup in duplicate_items {
            let key = dup.path.to_lowercase();
            match by_path.get(&key) {
                None => {
                    by_path.insert(key, dup);
                }
                Some(existing)
                    if matches!(
                        existing.category,
                        FileCategory::Media
                            | FileCategory::LargeForgotten
                            | FileCategory::Archives
                            | FileCategory::OldInstaller
                    ) =>
                {
                    by_path.insert(key, dup);
                }
                _ => {}
            }
        }

        let mut items: Vec<ScannedFile> = by_path.into_values().collect();
        items.sort_by(|a, b| {
            b.size_bytes
                .cmp(&a.size_bytes)
                .then_with(|| a.path.to_lowercase().cmp(&b.path.to_lowercase()))
        });

        let total_scanned_files = tracker.scanned_files.load(Ordering::Relaxed);
        let total_candidates = items.len();
        let total_reclaimable_bytes: u64 = items.iter().map(|f| f.size_bytes).sum();
        let human_reclaimable = format_bytes(total_reclaimable_bytes);
        let category_breakdown = Self::build_category_breakdown(&items);

        if items.len() > MAX_UI_ITEMS {
            items.truncate(MAX_UI_ITEMS);
        }

        tracker.candidates_found.store(total_candidates, Ordering::Relaxed);
        tracker
            .reclaimable_bytes
            .store(total_reclaimable_bytes, Ordering::Relaxed);

        let final_phase = if Self::is_cancelled(cancel_flag) {
            "Dibatalkan"
        } else {
            "Selesai"
        };
        tracker.emit(final_phase, 1.0, "", true);

        let scan_duration_ms = start_time.elapsed().as_millis();

        ScanResult {
            total_scanned_files,
            total_candidates,
            total_reclaimable_bytes,
            human_reclaimable,
            items,
            scan_duration_ms,
            category_breakdown,
            worker_summary,
            scanned_targets,
        }
    }

    fn is_cancelled(cancel_flag: Option<&AtomicBool>) -> bool {
        cancel_flag.map(|f| f.load(Ordering::Relaxed)).unwrap_or(false)
    }

    fn os_drive_root() -> PathBuf {
        let drive = std::env::var("SystemDrive").unwrap_or_else(|_| "C:".to_string());
        let trimmed = drive.trim().trim_end_matches('\\');
        PathBuf::from(format!("{}\\", trimmed))
    }

    fn normalize_target_path(path: PathBuf) -> PathBuf {
        let raw = path.to_string_lossy();
        let trimmed = raw.trim();
        if trimmed.len() == 2 && trimmed.as_bytes()[1] == b':' {
            PathBuf::from(format!("{}\\", trimmed))
        } else {
            path
        }
    }

    fn normalize_drive_key(path: &Path) -> String {
        let mut s = path.to_string_lossy().trim().replace('/', "\\").to_lowercase();
        if s.len() == 2 && s.as_bytes()[1] == b':' {
            s.push('\\');
        }
        s
    }

    fn format_worker_summary(targets: &[PathBuf], profiles: &[DriveProfile]) -> String {
        let mut labels: Vec<String> = Vec::new();
        for t in targets {
            let prof = fs_utils::profile_for_path(t, profiles);
            let tier = if prof.is_removable {
                if prof.drive_badge == "HDD Eksternal" {
                    "HDD Eks"
                } else {
                    "USB"
                }
            } else if prof.kind == "SSD" {
                "SSD"
            } else if prof.kind == "HDD" {
                "HDD"
            } else {
                "Drive"
            };
            let entry = format!("{} {}x", tier, prof.recommended_workers);
            if !labels.contains(&entry) {
                labels.push(entry);
            }
        }
        if labels.is_empty() {
            "Auto 2x".to_string()
        } else {
            labels.join(" • ")
        }
    }

    fn excluded_exact_roots() -> Vec<String> {
        let mut out = Vec::new();
        let thumbs = std::env::temp_dir().join("rapih_thumbs");
        out.push(thumbs.to_string_lossy().to_lowercase());
        if let Ok(temp) = std::env::var("TEMP") {
            out.push(PathBuf::from(temp).join("rapih_thumbs").to_string_lossy().to_lowercase());
        }
        if let Ok(local_app) = std::env::var("LOCALAPPDATA") {
            out.push(PathBuf::from(local_app).join("RapihEuy").to_string_lossy().to_lowercase());
        }
        out.sort();
        out.dedup();
        out
    }

    fn is_excluded_exact(path: &Path, excluded_exact: &[String]) -> bool {
        let lower = path.to_string_lossy().to_lowercase();
        excluded_exact
            .iter()
            .any(|ex| lower == *ex || lower.starts_with(&format!("{}\\", ex)))
    }

    fn is_drive_root(path: &Path) -> bool {
        let s = path.to_string_lossy();
        let trimmed = s.trim().trim_end_matches(['\\', '/']);
        trimmed.len() == 2 && trimmed.as_bytes()[1] == b':'
    }

    fn is_protected_dir_name(name_lower: &str, is_temp_dir: bool) -> bool {
        if matches!(
            name_lower,
            "$recycle.bin"
                | "system volume information"
                | "$winreagent"
                | "msocache"
                | ".rapih_quarantine"
                | "rapihmoved"
                | "vsbuildtools"
                | "windowsapps"
                | "pubcache"
                | ".dart_tool"
                | ".venv"
                | "__pycache__"
                | ".git"
                | "node_modules"
        ) {
            return true;
        }
        if !is_temp_dir {
            return matches!(
                name_lower,
                "windows"
                    | "program files"
                    | "program files (x86)"
                    | "programdata"
                    | "recovery"
                    | "rapiheuy"
            );
        }
        false
    }

    fn should_skip_walk_entry(
        entry_path: &Path,
        depth: usize,
        is_temp_dir: bool,
        excluded_exact: &[String],
    ) -> bool {
        if fs_utils::is_reparse_point(entry_path) {
            return true;
        }
        if Self::is_excluded_exact(entry_path, excluded_exact) {
            return true;
        }
        if depth > 0 {
            if let Some(name) = entry_path.file_name() {
                let lower = name.to_string_lossy().to_lowercase();
                if Self::is_protected_dir_name(&lower, is_temp_dir) {
                    return true;
                }
            }
        }
        false
    }

    fn is_system_temp_target(target: &Path) -> bool {
        let norm_target = target
            .to_string_lossy()
            .trim_end_matches(['\\', '/'])
            .to_lowercase();
        if Self::default_temp_dirs().into_iter().any(|td| {
            td.to_string_lossy()
                .trim_end_matches(['\\', '/'])
                .to_lowercase()
                == norm_target
        }) {
            return true;
        }
        target
            .file_name()
            .and_then(|n| n.to_str())
            .map(|n| matches!(n.to_ascii_lowercase().as_str(), "temp" | "tmp" | "crashdumps"))
            .unwrap_or(false)
    }

    fn default_temp_dirs() -> Vec<PathBuf> {
        let mut dirs = Vec::new();
        let mut seen = HashSet::new();
        let candidates = [
            std::env::var("TEMP").ok().map(PathBuf::from),
            Some(PathBuf::from(r"C:\Windows\Temp")),
            std::env::var("LOCALAPPDATA")
                .ok()
                .map(|p| PathBuf::from(p).join("CrashDumps")),
        ];
        for cand in candidates.into_iter().flatten() {
            if cand.exists() && !fs_utils::is_reparse_point(&cand) {
                let key = cand.to_string_lossy().to_lowercase();
                if seen.insert(key) {
                    dirs.push(cand);
                }
            }
        }
        dirs
    }

    fn default_user_dirs() -> Vec<PathBuf> {
        let user_profile = match std::env::var("USERPROFILE") {
            Ok(p) => PathBuf::from(p),
            Err(_) => return Vec::new(),
        };
        ["Downloads", "Desktop", "Documents", "Videos", "Pictures"]
            .into_iter()
            .map(|name| user_profile.join(name))
            .filter(|p| p.exists() && !fs_utils::is_reparse_point(p))
            .collect()
    }

    fn collect_all_cache_specs() -> Vec<CacheTargetSpec> {
        let mut specs = Vec::new();
        let user_profile = match std::env::var("USERPROFILE") {
            Ok(p) => PathBuf::from(p),
            Err(_) => return specs,
        };
        let local_app = std::env::var("LOCALAPPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|_| user_profile.join("AppData").join("Local"));
        let roaming_app = std::env::var("APPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|_| user_profile.join("AppData").join("Roaming"));

        const MIN_CACHE: u64 = 20 * 1024 * 1024; // 20 MB
        const MIN_RUNTIME: u64 = 50 * 1024 * 1024; // 50 MB

        // 1. Dev caches
        let dev_targets: Vec<(PathBuf, &str, &str)> = vec![
            (local_app.join("npm-cache"), "Cache npm", "Cache paket Node.js"),
            (roaming_app.join("npm-cache"), "Cache npm (Roaming)", "Cache paket Node.js"),
            (local_app.join("pnpm-cache"), "Cache pnpm", "Cache paket pnpm"),
            (local_app.join("pip").join("Cache"), "Cache pip", "Cache unduhan Python pip"),
            (local_app.join("uv").join("cache"), "Cache uv", "Cache paket Python uv"),
            (local_app.join("go-build"), "Cache Go Build", "Cache kompilasi Go"),
            (local_app.join("Arduino15").join("staging"), "Arduino Staging", "Arsip installer board Arduino"),
            (user_profile.join(".gradle").join("caches"), "Cache Gradle", "Cache build Gradle"),
            (user_profile.join(".m2").join("repository"), "Cache Maven", "Cache dependensi Maven"),
            (user_profile.join(".cargo").join("registry").join("cache"), "Cache Cargo", "Arsip crate Rust"),
            (local_app.join("Pub").join("Cache"), "Cache Pub (Dart)", "Cache paket Flutter/Dart"),
        ];
        for (path, label, reason) in dev_targets {
            specs.push(CacheTargetSpec {
                path,
                label: label.to_string(),
                category: FileCategory::DevCache,
                reason,
                recommended: true,
                min_bytes: MIN_CACHE,
            });
        }

        // 2. CapCut safe caches only
        let capcut_ud = local_app.join("CapCut").join("User Data");
        for (sub, label) in [
            ("Cache", "Cache CapCut"),
            ("SmartProxy", "Proxy Render CapCut"),
            ("log", "Log CapCut"),
        ] {
            specs.push(CacheTargetSpec {
                path: capcut_ud.join(sub),
                label: label.to_string(),
                category: FileCategory::AppCache,
                reason: "Cache render & sementara CapCut",
                recommended: true,
                min_bytes: MIN_CACHE,
            });
        }

        // 3. Chromium browsers safe cache subfolders
        let browser_user_data = [
            (local_app.join("Google").join("Chrome").join("User Data"), "Chrome"),
            (local_app.join("Microsoft").join("Edge").join("User Data"), "Edge"),
            (roaming_app.join("Opera Software").join("Opera Stable"), "Opera"),
        ];
        for (base, browser_name) in browser_user_data {
            if !base.exists() || fs_utils::is_reparse_point(&base) {
                continue;
            }
            let mut profile_dirs = vec![base.clone()];
            if let Ok(entries) = fs::read_dir(&base) {
                for entry in entries.filter_map(Result::ok) {
                    let p = entry.path();
                    if !fs_utils::is_reparse_point(&p) && p.is_dir() {
                        let fname = entry.file_name().to_string_lossy().to_string();
                        if fname == "Default" || fname.starts_with("Profile ") {
                            profile_dirs.push(p);
                        }
                    }
                }
            }
            for prof in profile_dirs {
                let prof_name = prof.file_name().unwrap_or_default().to_string_lossy().to_string();
                for (sub, label_prefix) in [
                    (prof.join("Cache"), "Cache"),
                    (prof.join("Code Cache"), "Code Cache"),
                    (prof.join("GPUCache"), "GPU Cache"),
                    (prof.join("Service Worker").join("CacheStorage"), "SW Cache"),
                ] {
                    specs.push(CacheTargetSpec {
                        path: sub,
                        label: format!("{} {} ({})", label_prefix, browser_name, prof_name),
                        category: FileCategory::AppCache,
                        reason: "Cache web browser",
                        recommended: true,
                        min_bytes: MIN_CACHE,
                    });
                }
            }
        }

        // 4. Discord & Spotify caches
        for (path, label, reason) in [
            (roaming_app.join("discord").join("Cache"), "Cache Discord", "Cache media Discord"),
            (roaming_app.join("discord").join("Code Cache"), "Code Cache Discord", "Cache kode Discord"),
            (local_app.join("Spotify").join("Data"), "Cache Spotify", "Cache audio offline Spotify"),
            (local_app.join("Spotify").join("Storage"), "Storage Spotify", "Cache media Spotify"),
        ] {
            specs.push(CacheTargetSpec {
                path,
                label: label.to_string(),
                category: FileCategory::AppCache,
                reason,
                recommended: true,
                min_bytes: MIN_CACHE,
            });
        }

        // 5. JetBrains IDE caches
        let jb = local_app.join("JetBrains");
        if jb.exists() && !fs_utils::is_reparse_point(&jb) {
            if let Ok(entries) = fs::read_dir(&jb) {
                for entry in entries.filter_map(Result::ok) {
                    let p = entry.path();
                    if fs_utils::is_reparse_point(&p) {
                        continue;
                    }
                    let caches = p.join("caches");
                    let name = entry.file_name().to_string_lossy().to_string();
                    specs.push(CacheTargetSpec {
                        path: caches,
                        label: format!("Cache {}", name),
                        category: FileCategory::AppCache,
                        reason: "Cache indeks IDE JetBrains",
                        recommended: true,
                        min_bytes: MIN_CACHE,
                    });
                }
            }
        }

        // 6. Runtime caches (unchecked by default)
        let runtimes = [
            (user_profile.join(".cache").join("whisper"), "Model Whisper AI", "Perlu unduh ulang jika dipakai"),
            (user_profile.join(".cache").join("codex-runtimes"), "Codex Runtimes", "Runtime tool · unduh ulang jika perlu"),
            (user_profile.join(".cache").join("huggingface"), "Cache HuggingFace", "Model AI · unduh ulang jika perlu"),
            (local_app.join("ms-playwright"), "Browser Playwright", "Browser uji otomatis · bisa diinstal ulang"),
        ];
        for (path, label, reason) in runtimes {
            specs.push(CacheTargetSpec {
                path,
                label: label.to_string(),
                category: FileCategory::RuntimeCache,
                reason,
                recommended: false,
                min_bytes: MIN_RUNTIME,
            });
        }

        specs
    }

    fn collect_root_loose_files(
        os_root: &Path,
        excluded_exact: &[String],
        items: &mut Vec<ScannedFile>,
    ) {
        let Ok(entries) = fs::read_dir(os_root) else {
            return;
        };
        for entry in entries.filter_map(Result::ok) {
            let p = entry.path();
            if fs_utils::is_reparse_point(&p) || Self::is_excluded_exact(&p, excluded_exact) {
                continue;
            }
            let Ok(ft) = entry.file_type() else {
                continue;
            };
            if !ft.is_file() {
                continue;
            }
            let name_lower = entry.file_name().to_string_lossy().to_lowercase();
            if matches!(
                name_lower.as_str(),
                "pagefile.sys" | "hiberfil.sys" | "swapfile.sys" | "bootmgr" | "bootnxt"
            ) {
                continue;
            }
            if let Some(item) = Self::classify_file_candidate(&p, false, entry.metadata().ok().as_ref()) {
                if matches!(item.category, FileCategory::WindowsTemp) {
                    items.push(item);
                }
            }
        }
    }

    fn expand_target_into_tasks(
        target: &Path,
        is_temp_dir: bool,
        total_depth: usize,
        collect_duplicates: bool,
        min_dup_bytes: u64,
        excluded_exact: &[String],
        tasks: &mut Vec<DirWalkTask>,
        pre_items: &mut Vec<ScannedFile>,
        pre_dups: &mut Vec<(u64, PathBuf)>,
    ) {
        if !target.exists()
            || fs_utils::is_reparse_point(target)
            || Self::is_excluded_exact(target, excluded_exact)
        {
            return;
        }

        // Guard against scanning a protected directory passed directly (unless explicitly temp)
        if !is_temp_dir {
            if let Some(name) = target.file_name() {
                let lower = name.to_string_lossy().to_lowercase();
                if Self::is_protected_dir_name(&lower, false) {
                    return;
                }
            }
        }

        let Ok(entries) = fs::read_dir(target) else {
            return;
        };

        let mut child_dirs = Vec::new();
        for entry in entries.filter_map(Result::ok) {
            let p = entry.path();
            if fs_utils::is_reparse_point(&p) || Self::is_excluded_exact(&p, excluded_exact) {
                continue;
            }
            let Ok(ft) = entry.file_type() else {
                continue;
            };
            if ft.is_dir() {
                if let Some(name) = p.file_name() {
                    let lower = name.to_string_lossy().to_lowercase();
                    if Self::is_protected_dir_name(&lower, is_temp_dir) {
                        continue;
                    }
                }
                child_dirs.push(p);
            } else if ft.is_file() {
                let meta = entry.metadata().ok();
                if let Some(item) = Self::classify_file_candidate(&p, is_temp_dir, meta.as_ref()) {
                    pre_items.push(item);
                }
                if collect_duplicates {
                    if let Some(m) = meta {
                        if m.len() >= min_dup_bytes {
                            pre_dups.push((m.len(), p));
                        }
                    }
                }
            }
        }

        if total_depth <= 1 {
            return;
        }

        // Split top-level child directories into parallel tasks so even single-folder scans saturate SSD workers
        let remaining_depth = total_depth.saturating_sub(1);
        for sub in child_dirs {
            tasks.push(DirWalkTask {
                path: sub,
                is_temp_dir,
                max_depth: remaining_depth,
                collect_duplicates,
                min_dup_bytes,
                skip_root_empty_check: false,
            });
        }
    }

    fn execute_walk_task<F: FnMut(ScanProgressUpdate) + Send>(
        task: &DirWalkTask,
        excluded_exact: &[String],
        cancel_flag: Option<&AtomicBool>,
        tracker: &ProgressTracker<F>,
    ) -> (Vec<ScannedFile>, Vec<(u64, PathBuf)>) {
        let mut items = Vec::new();
        let mut dups = Vec::new();
        let root_str = task.path.to_string_lossy().to_string();

        let walker = WalkDir::new(&task.path)
            .max_depth(task.max_depth)
            .follow_links(false)
            .into_iter()
            .filter_entry(|e| {
                !Self::should_skip_walk_entry(
                    e.path(),
                    e.depth(),
                    task.is_temp_dir,
                    excluded_exact,
                )
            });

        for entry in walker.filter_map(Result::ok) {
            if Self::is_cancelled(cancel_flag) {
                break;
            }
            let path = entry.path();
            if fs_utils::is_reparse_point(path) {
                continue;
            }

            let scanned = tracker.scanned_files.fetch_add(1, Ordering::Relaxed) + 1;
            if scanned % 64 == 0 {
                tracker.emit("Memindai file & folder", 0.52, &root_str, false);
            }

            if entry.file_type().is_dir() {
                if task.skip_root_empty_check && path == task.path {
                    continue;
                }
                if let Ok(mut read_dir) = fs::read_dir(path) {
                    if read_dir.next().is_none() {
                        let path_str = path.to_string_lossy().to_string();
                        items.push(ScannedFile {
                            id: format!("empty_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                            path: path_str,
                            filename: path
                                .file_name()
                                .unwrap_or_default()
                                .to_string_lossy()
                                .to_string(),
                            size_bytes: 0,
                            human_size: "0 B".to_string(),
                            category: FileCategory::EmptyFolder,
                            reason: "Folder kosong".to_string(),
                            last_modified: None,
                            hash: None,
                            recommended_for_deletion: true,
                            is_dir: true,
                            media_type: None,
                        });
                        tracker.record_hit(0);
                    }
                }
                continue;
            }

            if !entry.file_type().is_file() {
                continue;
            }

            let meta = match entry.metadata() {
                Ok(m) => m,
                Err(_) => continue,
            };

            if task.collect_duplicates && meta.len() >= task.min_dup_bytes {
                dups.push((meta.len(), path.to_path_buf()));
            }

            if let Some(item) = Self::classify_file_candidate(path, task.is_temp_dir, Some(&meta)) {
                tracker.record_hit(item.size_bytes);
                items.push(item);
            }
        }

        (items, dups)
    }

    fn classify_file_candidate(
        path: &Path,
        is_temp_dir: bool,
        meta_opt: Option<&fs::Metadata>,
    ) -> Option<ScannedFile> {
        let owned_meta;
        let metadata = match meta_opt {
            Some(m) => m,
            None => {
                owned_meta = fs::symlink_metadata(path).ok()?;
                &owned_meta
            }
        };

        let size = metadata.len();
        let filename = path
            .file_name()
            .unwrap_or_default()
            .to_string_lossy()
            .to_string();
        let path_str = path.to_string_lossy().to_string();
        let ext = path
            .extension()
            .map(|e| e.to_string_lossy().to_lowercase())
            .unwrap_or_default();

        let last_mod_system = metadata.modified().unwrap_or(SystemTime::UNIX_EPOCH);
        let age_days = SystemTime::now()
            .duration_since(last_mod_system)
            .unwrap_or(Duration::ZERO)
            .as_secs()
            / 86400;

        let last_modified_str = chrono::DateTime::<chrono::Utc>::from(last_mod_system)
            .format("%Y-%m-%d %H:%M")
            .to_string();

        // Candidate A: Temp & Junk (both inside Temp folders and obvious junk in normal folders)
        let is_obvious_temp_junk = matches!(ext.as_str(), "tmp" | "temp" | "dmp")
            || filename.starts_with("~$")
            || filename.eq_ignore_ascii_case("thumbs.db")
            || filename.eq_ignore_ascii_case(".ds_store")
            || (ext == "log" && age_days >= 7);

        let is_temp_candidate = if is_temp_dir {
            age_days >= 1 || matches!(ext.as_str(), "tmp" | "temp" | "log" | "bak" | "dmp") || filename.starts_with("~$")
        } else {
            is_obvious_temp_junk
        };

        if is_temp_candidate {
            return Some(ScannedFile {
                id: format!("temp_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                path: path_str,
                filename,
                size_bytes: size,
                human_size: format_bytes(size),
                category: FileCategory::WindowsTemp,
                reason: if is_temp_dir {
                    format!("Usia {} hari", age_days)
                } else {
                    format!("File sementara · {} hari", age_days)
                },
                last_modified: Some(last_modified_str),
                hash: None,
                recommended_for_deletion: true,
                is_dir: false,
                media_type: None,
            });
        }

        // Candidate B: Archives (.zip, .rar, .7z, .tar, .gz, .xz, .tgz, .iso) old or large
        const ARCHIVE_LARGE_MIN: u64 = 10 * 1024 * 1024;
        const ARCHIVE_OLD_MIN: u64 = 1024 * 1024;
        if matches!(
            ext.as_str(),
            "zip" | "rar" | "7z" | "tar" | "gz" | "xz" | "tgz" | "iso"
        ) && (size >= ARCHIVE_LARGE_MIN || (age_days >= 30 && size >= ARCHIVE_OLD_MIN))
        {
            return Some(ScannedFile {
                id: format!("arch_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                path: path_str,
                filename,
                size_bytes: size,
                human_size: format_bytes(size),
                category: FileCategory::Archives,
                reason: format!("Arsip · {} hari", age_days),
                last_modified: Some(last_modified_str),
                hash: None,
                recommended_for_deletion: false,
                is_dir: false,
                media_type: None,
            });
        }

        // Candidate C: Media (Video >= 5 MB or Image >= 1 MB)
        const VIDEO_MIN: u64 = 5 * 1024 * 1024;
        const IMAGE_MIN: u64 = 1024 * 1024;
        let is_video = matches!(ext.as_str(), "mp4" | "mov" | "mkv" | "avi" | "webm" | "m4v");
        let is_image = matches!(ext.as_str(), "jpg" | "jpeg" | "png" | "webp" | "gif" | "bmp");
        if (is_video && size >= VIDEO_MIN) || (is_image && size >= IMAGE_MIN) {
            return Some(ScannedFile {
                id: format!("media_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                path: path_str,
                filename,
                size_bytes: size,
                human_size: format_bytes(size),
                category: FileCategory::Media,
                reason: format!(
                    "{} · {} hari",
                    if is_video { "Video" } else { "Foto" },
                    age_days
                ),
                last_modified: Some(last_modified_str),
                hash: None,
                recommended_for_deletion: false,
                is_dir: false,
                media_type: Some(if is_video { "video" } else { "image" }.to_string()),
            });
        }

        // Candidate D: Old Installers (.exe / .msi / .msix / .appx / .dmg / .crdownload)
        let is_pkg_installer = matches!(ext.as_str(), "msi" | "msix" | "appx" | "dmg" | "crdownload");
        let is_exe_installer = ext == "exe" && Self::is_likely_installer_exe(path, &filename);
        if (is_pkg_installer || is_exe_installer) && age_days >= 7 {
            return Some(ScannedFile {
                id: format!("installer_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                path: path_str,
                filename,
                size_bytes: size,
                human_size: format_bytes(size),
                category: FileCategory::OldInstaller,
                reason: format!("Installer · {} hari lalu", age_days),
                last_modified: Some(last_modified_str),
                hash: None,
                recommended_for_deletion: age_days >= 14,
                is_dir: false,
                media_type: None,
            });
        }

        // Candidate E: Other Large Files (>= 25 MB)
        const LARGE_FILE_THRESHOLD: u64 = 25 * 1024 * 1024;
        if size >= LARGE_FILE_THRESHOLD {
            return Some(ScannedFile {
                id: format!("large_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                path: path_str,
                filename,
                size_bytes: size,
                human_size: format_bytes(size),
                category: FileCategory::LargeForgotten,
                reason: format!("{} hari tak dibuka", age_days),
                last_modified: Some(last_modified_str),
                hash: None,
                recommended_for_deletion: false,
                is_dir: false,
                media_type: None,
            });
        }

        None
    }

    fn is_likely_installer_exe(path: &Path, filename: &str) -> bool {
        let fname_lower = filename.to_lowercase();
        let has_installer_keyword = fname_lower.contains("setup")
            || fname_lower.contains("install")
            || fname_lower.contains("redist")
            || fname_lower.contains("vcredist")
            || fname_lower.contains("update")
            || fname_lower.contains("driver");
        if has_installer_keyword {
            return true;
        }
        let path_lower = path.to_string_lossy().to_lowercase();
        let in_downloads_or_desktop =
            path_lower.contains("\\downloads\\") || path_lower.contains("\\desktop\\");
        if in_downloads_or_desktop {
            return true;
        }
        // Avoid flagging installed apps/games that live alongside sibling DLLs
        !Self::dir_has_sibling_dll(path.parent())
    }

    fn dir_has_sibling_dll(parent_opt: Option<&Path>) -> bool {
        let Some(parent) = parent_opt else {
            return false;
        };
        let Ok(entries) = fs::read_dir(parent) else {
            return false;
        };
        for entry in entries.filter_map(Result::ok).take(128) {
            let p = entry.path();
            if let Some(ext) = p.extension() {
                if ext.to_string_lossy().eq_ignore_ascii_case("dll") {
                    return true;
                }
            }
        }
        false
    }

    fn resolve_duplicates_parallel<F: FnMut(ScanProgressUpdate) + Send>(
        dup_candidates: Vec<(u64, PathBuf)>,
        gate: &DriveConcurrencyGate,
        cancel_flag: Option<&AtomicBool>,
        tracker: &ProgressTracker<F>,
    ) -> Vec<ScannedFile> {
        let mut size_map: HashMap<u64, Vec<PathBuf>> = HashMap::new();
        let mut seen_dup_paths: HashSet<String> = HashSet::with_capacity(dup_candidates.len());

        for (size, path) in dup_candidates {
            let key = path.to_string_lossy().to_lowercase();
            if seen_dup_paths.insert(key) {
                size_map.entry(size).or_default().push(path);
            }
        }

        let size_groups: Vec<(u64, PathBuf)> = size_map
            .into_iter()
            .filter(|(_, paths)| paths.len() >= 2)
            .flat_map(|(size, paths)| paths.into_iter().map(move |p| (size, p)))
            .collect();

        if size_groups.is_empty() || Self::is_cancelled(cancel_flag) {
            return Vec::new();
        }

        tracker.emit("Membandingkan kandidat duplikat", 0.72, "", true);

        // Stage 1: Parallel 3-point quick hash (head + middle + tail 64KB + size)
        let total_quick = size_groups.len().max(1);
        let quick_done = AtomicUsize::new(0);
        let quick_results: Vec<(u64, String, PathBuf)> = size_groups
            .par_iter()
            .filter_map(|(size, path)| {
                if Self::is_cancelled(cancel_flag) {
                    return None;
                }
                let _permit = gate.acquire(path);
                let res = Self::compute_quick_hash(path, *size)
                    .ok()
                    .map(|qhash| (*size, qhash, path.clone()));
                let done = quick_done.fetch_add(1, Ordering::Relaxed) + 1;
                if done % 32 == 0 || done == total_quick {
                    let frac = 0.72 + (done as f64 / total_quick as f64) * 0.12;
                    tracker.emit("Membandingkan kandidat duplikat", frac, "", false);
                }
                res
            })
            .collect();

        if Self::is_cancelled(cancel_flag) {
            return Vec::new();
        }

        let mut quick_buckets: HashMap<(u64, String), Vec<PathBuf>> = HashMap::new();
        for (size, qhash, path) in quick_results {
            quick_buckets.entry((size, qhash)).or_default().push(path);
        }

        let full_hash_targets: Vec<(u64, PathBuf)> = quick_buckets
            .into_iter()
            .filter(|(_, paths)| paths.len() >= 2)
            .flat_map(|((size, _), paths)| paths.into_iter().map(move |p| (size, p)))
            .collect();

        if full_hash_targets.is_empty() || Self::is_cancelled(cancel_flag) {
            return Vec::new();
        }

        tracker.emit("Verifikasi hash BLAKE3", 0.85, "", true);

        // Stage 2: Full BLAKE3 up to 32 MB; 5-point sampled BLAKE3 above 32 MB for rapid HDD/SSD verification
        let total_full = full_hash_targets.len().max(1);
        let full_done = AtomicUsize::new(0);
        let full_results: Vec<(u64, String, PathBuf)> = full_hash_targets
            .par_iter()
            .filter_map(|(size, path)| {
                if Self::is_cancelled(cancel_flag) {
                    return None;
                }
                let _permit = gate.acquire(path);
                let hash_res = if *size <= FULL_HASH_MAX_BYTES {
                    Self::compute_file_hash_cancellable(path, cancel_flag)
                } else {
                    Self::compute_sampled_hash_cancellable(path, *size, cancel_flag)
                };
                let done = full_done.fetch_add(1, Ordering::Relaxed) + 1;
                if done % 16 == 0 || done == total_full {
                    let frac = 0.85 + (done as f64 / total_full as f64) * 0.12;
                    tracker.emit("Verifikasi hash BLAKE3", frac, "", false);
                }
                hash_res.ok().map(|hash| (*size, hash, path.clone()))
            })
            .collect();

        if Self::is_cancelled(cancel_flag) {
            return Vec::new();
        }

        let mut hash_buckets: HashMap<(u64, String), Vec<PathBuf>> = HashMap::new();
        for (size, hash, path) in full_results {
            hash_buckets.entry((size, hash)).or_default().push(path);
        }

        let mut out = Vec::new();
        for ((size, hash), mut dupes) in hash_buckets {
            if dupes.len() < 2 {
                continue;
            }
            // Deterministic ordering so original vs copy stays consistent across parallel runs
            dupes.sort_by(|a, b| {
                let da = a.components().count();
                let db = b.components().count();
                da.cmp(&db).then_with(|| {
                    a.to_string_lossy()
                        .to_lowercase()
                        .cmp(&b.to_string_lossy().to_lowercase())
                })
            });

            let orig_name = dupes[0]
                .file_name()
                .unwrap_or_default()
                .to_string_lossy()
                .to_string();

            for dupe_path in dupes.iter().skip(1) {
                let path_str = dupe_path.to_string_lossy().to_string();
                let filename = dupe_path
                    .file_name()
                    .unwrap_or_default()
                    .to_string_lossy()
                    .to_string();

                let ext = dupe_path
                    .extension()
                    .map(|e| e.to_string_lossy().to_lowercase())
                    .unwrap_or_default();
                let media_type =
                    if matches!(ext.as_str(), "mp4" | "mov" | "mkv" | "avi" | "webm" | "m4v") {
                        Some("video".to_string())
                    } else if matches!(ext.as_str(), "jpg" | "jpeg" | "png" | "webp" | "gif" | "bmp") {
                        Some("image".to_string())
                    } else {
                        None
                    };

                tracker.record_hit(size);
                out.push(ScannedFile {
                    id: format!("dup_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                    path: path_str,
                    filename,
                    size_bytes: size,
                    human_size: format_bytes(size),
                    category: FileCategory::Duplicate,
                    reason: format!("Sama dengan {}", orig_name),
                    last_modified: None,
                    hash: Some(hash.clone()),
                    recommended_for_deletion: true,
                    is_dir: false,
                    media_type,
                });
            }
        }

        out
    }

    fn build_category_breakdown(items: &[ScannedFile]) -> Vec<CategorySummary> {
        let mut counts: HashMap<FileCategory, (usize, u64)> = HashMap::new();
        for item in items {
            let entry = counts.entry(item.category.clone()).or_insert((0, 0));
            entry.0 += 1;
            entry.1 = entry.1.saturating_add(item.size_bytes);
        }

        let mut summaries: Vec<CategorySummary> = counts
            .into_iter()
            .map(|(category, (count, total_bytes))| CategorySummary {
                label: category_display_label(&category).to_string(),
                category,
                count,
                total_bytes,
                human_size: format_bytes(total_bytes),
            })
            .collect();

        summaries.sort_by(|a, b| {
            b.total_bytes
                .cmp(&a.total_bytes)
                .then_with(|| b.count.cmp(&a.count))
                .then_with(|| a.label.cmp(&b.label))
        });

        summaries
    }

    fn compute_quick_hash(path: &Path, size: u64) -> Result<String, io::Error> {
        const CHUNK: usize = 65536;
        let mut file = fs::File::open(path)?;
        let mut hasher = blake3::Hasher::new();
        hasher.update(&size.to_le_bytes());
        let mut buffer = vec![0u8; CHUNK];

        let head_read = file.read(&mut buffer)?;
        hasher.update(&buffer[..head_read]);

        if size > (CHUNK as u64) * 3 {
            let mid_offset = (size / 2).saturating_sub((CHUNK / 2) as u64);
            file.seek(SeekFrom::Start(mid_offset))?;
            let mid_read = file.read(&mut buffer)?;
            hasher.update(&buffer[..mid_read]);
        }

        if size > (CHUNK as u64) * 2 {
            file.seek(SeekFrom::End(-(CHUNK as i64)))?;
            let tail_read = file.read(&mut buffer)?;
            hasher.update(&buffer[..tail_read]);
        }

        Ok(hasher.finalize().to_hex().to_string())
    }

    fn compute_sampled_hash_cancellable(
        path: &Path,
        size: u64,
        cancel_flag: Option<&AtomicBool>,
    ) -> Result<String, io::Error> {
        const CHUNK: usize = 65536;
        let mut file = fs::File::open(path)?;
        let mut hasher = blake3::Hasher::new();
        hasher.update(&size.to_le_bytes());
        let mut buffer = vec![0u8; CHUNK];
        let max_start = size.saturating_sub(CHUNK as u64);
        let offsets = [
            0u64,
            max_start / 4,
            max_start / 2,
            (max_start / 4).saturating_mul(3),
            max_start,
        ];

        for offset in offsets {
            if Self::is_cancelled(cancel_flag) {
                return Err(io::Error::new(io::ErrorKind::Interrupted, "Scan dibatalkan"));
            }
            file.seek(SeekFrom::Start(offset))?;
            let read_n = file.read(&mut buffer)?;
            if read_n > 0 {
                hasher.update(&buffer[..read_n]);
            }
        }

        Ok(hasher.finalize().to_hex().to_string())
    }

    fn compute_file_hash_cancellable(
        path: &Path,
        cancel_flag: Option<&AtomicBool>,
    ) -> Result<String, io::Error> {
        let mut file = fs::File::open(path)?;
        let mut hasher = blake3::Hasher::new();
        let mut buffer = [0u8; 65536];

        loop {
            if Self::is_cancelled(cancel_flag) {
                return Err(io::Error::new(io::ErrorKind::Interrupted, "cancelled"));
            }
            let bytes_read = file.read(&mut buffer)?;
            if bytes_read == 0 {
                break;
            }
            hasher.update(&buffer[..bytes_read]);
        }

        Ok(hasher.finalize().to_hex().to_string())
    }

    pub fn compute_file_hash(path: &Path) -> Result<String, io::Error> {
        Self::compute_file_hash_cancellable(path, None)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn create_test_sandbox(name: &str) -> PathBuf {
        let base = std::env::temp_dir().join(format!("rapih_scanner_{}_{}", name, std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&base).unwrap();
        base
    }

    #[test]
    fn test_single_pass_parallel_blake3_duplicates() {
        let base = create_test_sandbox("dups");
        let payload_a = vec![42u8; 16 * 1024];
        let payload_b = vec![99u8; 16 * 1024];

        fs::write(base.join("alpha.txt"), &payload_a).unwrap();
        fs::write(base.join("alpha_copy.txt"), &payload_a).unwrap();
        fs::write(base.join("beta.txt"), &payload_b).unwrap();

        let res = Scanner::scan_recommendations(Some(vec![base.clone()]));
        let dup_items: Vec<&ScannedFile> = res
            .items
            .iter()
            .filter(|i| i.category == FileCategory::Duplicate)
            .collect();

        assert_eq!(dup_items.len(), 1);
        assert_eq!(dup_items[0].filename, "alpha_copy.txt");
        assert!(dup_items[0].recommended_for_deletion);
        assert!(dup_items[0].hash.is_some());
        assert_eq!(dup_items[0].size_bytes, 16 * 1024);

        let dup_summary = res
            .category_breakdown
            .iter()
            .find(|c| c.category == FileCategory::Duplicate)
            .unwrap();
        assert_eq!(dup_summary.count, 1);
        assert_eq!(dup_summary.total_bytes, 16 * 1024);

        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn test_scan_cancellation_stops_promptly() {
        let base = create_test_sandbox("cancel");
        fs::write(base.join("junk.tmp"), b"hello").unwrap();
        let cancel = AtomicBool::new(true);
        let mut updates = Vec::new();

        let res = Scanner::scan_recommendations_with_progress(
            Some(vec![base.clone()]),
            true,
            Some(&cancel),
            |u| updates.push(u),
        );

        assert_eq!(res.total_candidates, 0);
        assert!(!updates.is_empty());
        assert_eq!(updates.last().unwrap().phase, "Dibatalkan");
        assert_eq!(updates.last().unwrap().progress, 1.0);

        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn test_custom_scan_categories_and_protected_exclusions() {
        let base = create_test_sandbox("categories");
        fs::create_dir_all(base.join("empty_sub")).unwrap();
        fs::create_dir_all(base.join(".git")).unwrap();
        fs::create_dir_all(base.join("System Volume Information")).unwrap();
        fs::create_dir_all(base.join(".rapih_quarantine")).unwrap();

        fs::write(base.join("scratch.tmp"), vec![1u8; 512]).unwrap();
        fs::write(base.join("~$word_lock.docx"), vec![2u8; 256]).unwrap();
        fs::write(base.join("bundle.zip"), vec![3u8; 10 * 1024 * 1024]).unwrap();

        // Files inside protected folders MUST NOT appear in scan results
        fs::write(base.join(".git").join("hidden.tmp"), vec![4u8; 128]).unwrap();
        fs::write(
            base.join("System Volume Information").join("sys.tmp"),
            vec![5u8; 128],
        )
        .unwrap();
        fs::write(
            base.join(".rapih_quarantine").join("q.tmp"),
            vec![6u8; 128],
        )
        .unwrap();

        // Old installer with backdated mtime (20 days ago)
        let installer_path = base.join("legacy_setup.msi");
        {
            let f = fs::File::create(&installer_path).unwrap();
            use std::io::Write;
            let mut f = f;
            f.write_all(&vec![8u8; 4096]).unwrap();
            let old_time = SystemTime::now() - Duration::from_secs(20 * 86400);
            f.set_modified(old_time).unwrap();
        }

        let res = Scanner::scan_recommendations(Some(vec![base.clone()]));

        assert!(res.items.iter().any(|i| i.category == FileCategory::WindowsTemp && i.filename == "scratch.tmp"));
        assert!(res.items.iter().any(|i| i.category == FileCategory::WindowsTemp && i.filename == "~$word_lock.docx"));
        assert!(res.items.iter().any(|i| i.category == FileCategory::Archives && i.filename == "bundle.zip" && !i.recommended_for_deletion));
        assert!(res.items.iter().any(|i| i.category == FileCategory::EmptyFolder && i.filename == "empty_sub"));
        assert!(res.items.iter().any(|i| i.category == FileCategory::OldInstaller && i.filename == "legacy_setup.msi" && i.recommended_for_deletion));

        assert!(!res.items.iter().any(|i| i.path.contains(".git")));
        assert!(!res.items.iter().any(|i| i.path.contains("System Volume Information")));
        assert!(!res.items.iter().any(|i| i.path.contains(".rapih_quarantine")));

        // Category breakdown totals must equal ScanResult totals
        let breakdown_count: usize = res.category_breakdown.iter().map(|c| c.count).sum();
        let breakdown_bytes: u64 = res.category_breakdown.iter().map(|c| c.total_bytes).sum();
        assert_eq!(breakdown_count, res.total_candidates);
        assert_eq!(breakdown_bytes, res.total_reclaimable_bytes);

        let _ = fs::remove_dir_all(&base);
    }
}
