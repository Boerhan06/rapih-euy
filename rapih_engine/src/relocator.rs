use crate::fs_utils::{self, DriveConcurrencyGate, DrivePermit, DriveProfile};
use crate::models::format_bytes;
use chrono::Utc;
use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use sysinfo::{Disks, System};
use walkdir::WalkDir;

const DEFAULT_DEST_ROOT: &str = r"D:\RapihMoved";
const MIN_LARGE_FILE_BYTES: u64 = 50 * 1024 * 1024; // 50 MB
const MIN_APP_FOLDER_BYTES: u64 = 25 * 1024 * 1024; // 25 MB
const DEST_SAFETY_BUFFER_BYTES: u64 = 64 * 1024 * 1024; // 64 MB safety buffer

static HISTORY_LOCK: OnceLock<Mutex<()>> = OnceLock::new();
static ENV_LOCK: OnceLock<Mutex<()>> = OnceLock::new();
static RELOC_SEQ: AtomicU64 = AtomicU64::new(1);

fn history_lock() -> &'static Mutex<()> {
    HISTORY_LOCK.get_or_init(|| Mutex::new(()))
}

fn env_lock() -> &'static Mutex<()> {
    ENV_LOCK.get_or_init(|| Mutex::new(()))
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub enum RelocateCategory {
    App,
    DevCache,
    LargeFile,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RelocateCandidate {
    pub id: String,
    pub name: String,
    pub source_path: String,
    pub target_path: String,
    pub is_dir: bool,
    pub size_bytes: u64,
    pub human_size: String,
    pub category: RelocateCategory,
    pub automation_label: String,
    pub env_var_name: Option<String>,
    pub is_running: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RelocateScanResult {
    pub target_drive_root: String,
    pub target_drive_available: bool,
    pub target_drive_free_bytes: u64,
    pub human_target_free: String,
    pub total_candidates: usize,
    pub total_movable_bytes: u64,
    pub human_movable: String,
    pub items: Vec<RelocateCandidate>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RelocateMoveItem {
    pub source_path: String,
    pub target_path: String,
    pub is_dir: bool,
    pub auto_link_path: bool,
    pub env_var_name: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RelocateMovedRecord {
    pub id: String,
    pub name: String,
    pub source_path: String,
    pub target_path: String,
    pub is_dir: bool,
    pub junction_created: bool,
    pub updated_env_vars: Vec<String>,
    #[serde(default)]
    pub env_var_name: Option<String>,
    pub size_bytes: u64,
    pub human_size: String,
    pub moved_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RelocateExecuteResult {
    pub moved_count: usize,
    pub skipped_count: usize,
    pub freed_bytes: u64,
    pub human_freed: String,
    pub updated_paths_count: usize,
    pub moved_paths: Vec<String>,
    pub errors: Vec<String>,
}

#[derive(Debug, Clone, Serialize)]
struct EnvBatchItem {
    old_path: String,
    new_path: String,
    env_var: Option<String>,
}

struct SpaceAndTargetReserver {
    remaining_free_by_mount: HashMap<String, u64>,
    reserved_targets: HashSet<String>,
}

impl SpaceAndTargetReserver {
    fn new(free_by_mount: HashMap<String, u64>) -> Self {
        Self {
            remaining_free_by_mount: free_by_mount,
            reserved_targets: HashSet::new(),
        }
    }

    fn reserve_space(
        &mut self,
        mount_point: &str,
        required_bytes: u64,
    ) -> Result<(), String> {
        let mount_key = normalize_mount_key(mount_point);
        let avail = self
            .remaining_free_by_mount
            .get(&mount_key)
            .copied()
            .unwrap_or(0);
        let needed_with_buffer = required_bytes.saturating_add(DEST_SAFETY_BUFFER_BYTES);
        if avail < needed_with_buffer {
            return Err(format!(
                "Ruang disk tujuan {} tidak cukup (butuh {}, tersisa {} termasuk buffer 64 MB)",
                mount_point,
                format_bytes(required_bytes),
                format_bytes(avail)
            ));
        }
        self.remaining_free_by_mount
            .insert(mount_key, avail.saturating_sub(required_bytes));
        Ok(())
    }

    fn release_space(&mut self, mount_point: &str, bytes: u64) {
        let mount_key = normalize_mount_key(mount_point);
        if let Some(entry) = self.remaining_free_by_mount.get_mut(&mount_key) {
            *entry = entry.saturating_add(bytes);
        }
    }

    fn reserve_target(&mut self, desired: &Path) -> PathBuf {
        let initial = fs_utils::resolve_collision(desired);
        let initial_key = initial.to_string_lossy().to_lowercase();
        if !initial.exists() && self.reserved_targets.insert(initial_key) {
            return initial;
        }

        let stem = desired
            .file_stem()
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_default();
        let ext = desired
            .extension()
            .map(|e| format!(".{}", e.to_string_lossy()))
            .unwrap_or_default();
        let parent = desired.parent().unwrap_or_else(|| Path::new("."));

        let mut counter = 1usize;
        loop {
            let candidate = parent.join(format!("{}_{}{}", stem, counter, ext));
            let key = candidate.to_string_lossy().to_lowercase();
            if !candidate.exists() && self.reserved_targets.insert(key) {
                return candidate;
            }
            counter += 1;
        }
    }
}

pub struct Relocator;

impl Relocator {
    pub fn scan_candidates(dest_root_opt: Option<&str>) -> RelocateScanResult {
        let (profiles, free_by_mount) = Self::collect_drive_state();
        let gate = DriveConcurrencyGate::from_profiles(&profiles);

        let dest_root = Self::resolve_scan_dest_root(dest_root_opt, &profiles);
        let dest_path = PathBuf::from(&dest_root);
        let dest_profile = fs_utils::profile_for_path(&dest_path, &profiles);
        let dest_mount_key = normalize_mount_key(&dest_profile.mount_point);
        let target_free = free_by_mount.get(&dest_mount_key).copied().unwrap_or(0);
        let target_available = !dest_profile.mount_point.is_empty()
            && Self::validate_relocation_destination(&dest_path, &profiles).is_ok();

        let running_exes = Self::running_process_paths();
        let current_exe_dir = std::env::current_exe()
            .ok()
            .and_then(|p| p.parent().map(|d| d.to_string_lossy().to_lowercase()))
            .unwrap_or_default();

        let mut items = Vec::new();
        let mut seen_paths = HashSet::new();

        Self::scan_app_candidates(
            &dest_path,
            &running_exes,
            &current_exe_dir,
            &gate,
            &mut seen_paths,
            &mut items,
        );

        Self::scan_dev_cache_candidates(
            &dest_path,
            &running_exes,
            &gate,
            &mut seen_paths,
            &mut items,
        );

        Self::scan_large_file_candidates(&dest_path, &gate, &mut seen_paths, &mut items);

        items.sort_by(|a, b| b.size_bytes.cmp(&a.size_bytes));

        let total_candidates = items.len();
        let total_movable_bytes: u64 = items.iter().map(|i| i.size_bytes).sum();

        RelocateScanResult {
            target_drive_root: dest_root,
            target_drive_available: target_available,
            target_drive_free_bytes: target_free,
            human_target_free: format_bytes(target_free),
            total_candidates,
            total_movable_bytes,
            human_movable: format_bytes(total_movable_bytes),
            items,
        }
    }

    pub fn execute_relocation(items: &[RelocateMoveItem]) -> RelocateExecuteResult {
        let (profiles, free_by_mount) = Self::collect_drive_state();
        let history_path = Self::get_history_path();
        Self::execute_relocation_with_context(
            items,
            &profiles,
            free_by_mount,
            &history_path,
            true,
        )
    }

    fn execute_relocation_with_context(
        items: &[RelocateMoveItem],
        profiles: &[DriveProfile],
        free_by_mount: HashMap<String, u64>,
        history_path: &Path,
        apply_windows_env: bool,
    ) -> RelocateExecuteResult {
        let mut moved_count = 0usize;
        let mut skipped_count = 0usize;
        let mut freed_bytes = 0u64;
        let mut updated_paths_count = 0usize;
        let mut moved_paths = Vec::new();
        let mut errors = Vec::new();

        if items.is_empty() {
            return RelocateExecuteResult {
                moved_count,
                skipped_count,
                freed_bytes,
                human_freed: format_bytes(0),
                updated_paths_count,
                moved_paths,
                errors,
            };
        }

        let running_exes = Self::running_process_paths();
        let gate = DriveConcurrencyGate::from_profiles(profiles);

        struct ValidatedCandidate {
            index: usize,
            item: RelocateMoveItem,
            size_bytes: u64,
            mount_point: String,
        }

        // Phase 1: Parallel pre-flight validation + size measurement (outside Move permits)
        let phase1: Vec<(usize, Result<ValidatedCandidate, String>)> = items
            .par_iter()
            .enumerate()
            .map(|(index, item)| {
                let src = Path::new(&item.source_path);
                let dest = Path::new(&item.target_path);

                let meta = match fs::symlink_metadata(src) {
                    Ok(m) => m,
                    Err(_) => {
                        return (
                            index,
                            Err(format!("Sumber tidak ditemukan: {}", item.source_path)),
                        );
                    }
                };

                if fs_utils::is_reparse_point(src) {
                    return (
                        index,
                        Err(format!("Sudah terhubung ke drive lain: {}", item.source_path)),
                    );
                }

                if Self::is_dest_inside_src(src, dest) {
                    return (
                        index,
                        Err(format!(
                            "Folder tujuan tidak boleh berada di dalam sumber: {}",
                            item.target_path
                        )),
                    );
                }

                let src_lower = item.source_path.to_lowercase();
                if item.is_dir && Self::is_path_in_use(&src_lower, &running_exes) {
                    return (
                        index,
                        Err(format!(
                            "Tutup aplikasi yang sedang berjalan di {}",
                            item.source_path
                        )),
                    );
                }

                let dest_profile = match Self::validate_relocation_destination(dest, profiles) {
                    Ok(p) => p,
                    Err(msg) => return (index, Err(msg)),
                };

                let size_bytes = if item.is_dir {
                    fs_utils::dir_size_bytes_with_gate(src, &gate)
                } else {
                    meta.len()
                };

                (
                    index,
                    Ok(ValidatedCandidate {
                        index,
                        item: item.clone(),
                        size_bytes,
                        mount_point: dest_profile.mount_point,
                    }),
                )
            })
            .collect();

        // Phase 2: Atomic per-drive space reservation (with 64MB buffer) & collision-free target reservation
        let mut reserver = SpaceAndTargetReserver::new(free_by_mount);

        struct ReservedMove {
            index: usize,
            item: RelocateMoveItem,
            actual_dest: PathBuf,
            size_bytes: u64,
        }

        let mut reserved_moves = Vec::new();
        for (_, res) in phase1 {
            match res {
                Err(err_msg) => {
                    skipped_count += 1;
                    errors.push(err_msg);
                }
                Ok(cand) => {
                    if let Err(space_err) =
                        reserver.reserve_space(&cand.mount_point, cand.size_bytes)
                    {
                        skipped_count += 1;
                        errors.push(format!("{} ({})", space_err, cand.item.source_path));
                        continue;
                    }
                    let desired_dest = Path::new(&cand.item.target_path);
                    let actual_dest = reserver.reserve_target(desired_dest);
                    if let Some(parent) = actual_dest.parent() {
                        if let Err(e) = fs::create_dir_all(parent) {
                            reserver.release_space(&cand.mount_point, cand.size_bytes);
                            skipped_count += 1;
                            errors.push(format!("Gagal membuat folder tujuan: {}", e));
                            continue;
                        }
                    }
                    reserved_moves.push(ReservedMove {
                        index: cand.index,
                        item: cand.item,
                        actual_dest,
                        size_bytes: cand.size_bytes,
                    });
                }
            }
        }

        // Phase 3: Parallel file/dir relocation + NTFS junction creation with rollback on failure
        struct MoveSuccess {
            index: usize,
            item: RelocateMoveItem,
            actual_dest: PathBuf,
            size_bytes: u64,
            junction_created: bool,
        }

        let move_outcomes: Vec<Result<MoveSuccess, String>> = reserved_moves
            .into_par_iter()
            .map(|mv| {
                let src = Path::new(&mv.item.source_path);
                let _permits = Self::acquire_move_permits(&gate, src, &mv.actual_dest);

                if let Err(e) = fs_utils::move_path_safely(src, &mv.actual_dest) {
                    return Err(format!("Gagal memindahkan {}: {}", mv.item.source_path, e));
                }

                let mut junction_created = false;
                if mv.item.is_dir && mv.item.auto_link_path {
                    match Self::create_ntfs_junction(src, &mv.actual_dest) {
                        Ok(()) => {
                            junction_created = true;
                        }
                        Err(j_err) => {
                            let rollback_msg =
                                match fs_utils::move_path_safely(&mv.actual_dest, src) {
                                    Ok(()) => format!(
                                        "Gagal membuat NTFS junction untuk {} ({}); file dikembalikan ke lokasi asal",
                                        mv.item.source_path, j_err
                                    ),
                                    Err(rb_err) => format!(
                                        "Gagal membuat NTFS junction untuk {} ({}); rollback juga gagal ({}) — file berada di {}",
                                        mv.item.source_path,
                                        j_err,
                                        rb_err,
                                        mv.actual_dest.display()
                                    ),
                                };
                            return Err(rollback_msg);
                        }
                    }
                }

                Ok(MoveSuccess {
                    index: mv.index,
                    item: mv.item,
                    actual_dest: mv.actual_dest,
                    size_bytes: mv.size_bytes,
                    junction_created,
                })
            })
            .collect();

        let mut successes = Vec::new();
        for outcome in move_outcomes {
            match outcome {
                Ok(s) => successes.push(s),
                Err(msg) => {
                    skipped_count += 1;
                    errors.push(msg);
                }
            }
        }

        successes.sort_by_key(|s| s.index);

        // Phase 4: Single batched Windows PATH & Env var update across all moved dirs
        let mut env_requests = Vec::new();
        let mut env_request_owners = Vec::new();
        for (s_idx, s) in successes.iter().enumerate() {
            if s.item.is_dir && s.item.auto_link_path {
                env_requests.push(EnvBatchItem {
                    old_path: s.item.source_path.clone(),
                    new_path: s.actual_dest.to_string_lossy().to_string(),
                    env_var: s.item.env_var_name.clone(),
                });
                env_request_owners.push(s_idx);
            }
        }

        let mut updated_vars_by_success: Vec<Vec<String>> = vec![Vec::new(); successes.len()];
        if apply_windows_env && !env_requests.is_empty() {
            let batch_results = Self::sync_windows_env_and_path_batch(&env_requests);
            for (req_idx, s_idx) in env_request_owners.into_iter().enumerate() {
                if let Some(vars) = batch_results.get(req_idx) {
                    updated_vars_by_success[s_idx] = vars.clone();
                }
            }
        }

        // Phase 5: Record moved items + atomic history persistence
        let mut new_records = Vec::with_capacity(successes.len());
        for (s_idx, s) in successes.into_iter().enumerate() {
            let updated_envs = std::mem::take(&mut updated_vars_by_success[s_idx]);
            if s.junction_created || !updated_envs.is_empty() {
                updated_paths_count += 1;
            }

            let src_path = Path::new(&s.item.source_path);
            let name = src_path
                .file_name()
                .unwrap_or_default()
                .to_string_lossy()
                .to_string();
            let seq = RELOC_SEQ.fetch_add(1, Ordering::Relaxed);

            new_records.push(RelocateMovedRecord {
                id: format!(
                    "rel_{}_{}_{}",
                    Utc::now().timestamp_millis(),
                    seq,
                    blake3::hash(s.item.source_path.as_bytes()).to_hex()
                ),
                name,
                source_path: s.item.source_path.clone(),
                target_path: s.actual_dest.to_string_lossy().to_string(),
                is_dir: s.item.is_dir,
                junction_created: s.junction_created,
                updated_env_vars: updated_envs,
                env_var_name: s.item.env_var_name.clone(),
                size_bytes: s.size_bytes,
                human_size: format_bytes(s.size_bytes),
                moved_at: Utc::now().to_rfc3339(),
            });

            moved_count += 1;
            freed_bytes = freed_bytes.saturating_add(s.size_bytes);
            moved_paths.push(s.item.source_path);
        }

        if !new_records.is_empty() {
            if let Err(e) = Self::append_history_at(history_path, new_records) {
                errors.push(format!("Gagal menyimpan riwayat relokasi: {}", e));
            }
        }

        RelocateExecuteResult {
            moved_count,
            skipped_count,
            freed_bytes,
            human_freed: format_bytes(freed_bytes),
            updated_paths_count,
            moved_paths,
            errors,
        }
    }

    pub fn list_history() -> Vec<RelocateMovedRecord> {
        Self::load_history()
    }

    pub fn restore_relocated(ids: &[String]) -> Result<usize, String> {
        let history_path = Self::get_history_path();
        Self::restore_relocated_at(ids, &history_path, true)
    }

    fn restore_relocated_at(
        ids: &[String],
        history_path: &Path,
        apply_windows_env: bool,
    ) -> Result<usize, String> {
        if ids.is_empty() {
            return Ok(0);
        }
        let target_ids: HashSet<&str> = ids.iter().map(String::as_str).collect();
        let history = Self::load_history_from(history_path);
        let running_exes = Self::running_process_paths();
        let profiles = fs_utils::detect_drive_profiles();
        let gate = DriveConcurrencyGate::from_profiles(&profiles);

        let mut remaining = Vec::new();
        let mut restored = 0usize;
        let mut env_restore_batch: Vec<EnvBatchItem> = Vec::new();
        let mut junction_err: Option<String> = None;

        for record in history {
            if junction_err.is_some() || !target_ids.contains(record.id.as_str()) {
                remaining.push(record);
                continue;
            }

            let src = Path::new(&record.source_path);
            let target = Path::new(&record.target_path);

            if !target.exists() {
                continue;
            }

            if record.is_dir
                && (Self::is_path_in_use(&record.source_path.to_lowercase(), &running_exes)
                    || Self::is_path_in_use(&record.target_path.to_lowercase(), &running_exes))
            {
                remaining.push(record);
                continue;
            }

            if fs_utils::is_reparse_point(src) {
                if let Err(e) = Self::remove_junction(src) {
                    remaining.push(record);
                    junction_err = Some(format!("Gagal melepas junction: {}", e));
                    continue;
                }
            } else if src.exists() {
                remaining.push(record);
                continue;
            }

            if let Some(parent) = src.parent() {
                let _ = fs::create_dir_all(parent);
            }

            let moved_back = {
                let _permits = Self::acquire_move_permits(&gate, target, src);
                fs_utils::move_path_safely(target, src)
            };

            if moved_back.is_ok() {
                let restore_env_var = Self::infer_restore_env_var(&record);
                if !record.updated_env_vars.is_empty() || restore_env_var.is_some() {
                    env_restore_batch.push(EnvBatchItem {
                        old_path: record.target_path.clone(),
                        new_path: record.source_path.clone(),
                        env_var: restore_env_var,
                    });
                }
                restored += 1;
            } else {
                remaining.push(record);
            }
        }

        if apply_windows_env && !env_restore_batch.is_empty() {
            if env_restore_batch.len() == 1 {
                let item = &env_restore_batch[0];
                let _ = Self::sync_windows_env_and_path(
                    &item.old_path,
                    &item.new_path,
                    item.env_var.as_deref(),
                );
            } else {
                let _ = Self::sync_windows_env_and_path_batch(&env_restore_batch);
            }
        }

        Self::save_history_to(history_path, &remaining)
            .map_err(|e| format!("Gagal menyimpan riwayat relokasi: {}", e))?;

        if let Some(err) = junction_err {
            return Err(err);
        }

        Ok(restored)
    }

    pub(crate) fn infer_restore_env_var(record: &RelocateMovedRecord) -> Option<String> {
        record
            .env_var_name
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string)
            .or_else(|| {
                record
                    .updated_env_vars
                    .iter()
                    .find(|v| !v.eq_ignore_ascii_case("Path") && !v.trim().is_empty())
                    .cloned()
            })
    }

    pub(crate) fn validate_relocation_destination(
        dest_path: &Path,
        profiles: &[DriveProfile],
    ) -> Result<DriveProfile, String> {
        let raw = dest_path.to_string_lossy();
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            return Err("Folder tujuan relokasi tidak boleh kosong".to_string());
        }

        let profile = fs_utils::profile_for_path(dest_path, profiles);
        if profile.mount_point.is_empty() {
            return Err(format!(
                "Drive tujuan relokasi tidak ditemukan atau tidak terpasang: {}",
                trimmed
            ));
        }

        let mount_upper = profile.mount_point.trim().to_ascii_uppercase();
        let os_drive_upper = std::env::var("SystemDrive")
            .unwrap_or_else(|_| "C:".to_string())
            .trim()
            .to_ascii_uppercase();

        if mount_upper.starts_with("C:")
            || (!os_drive_upper.is_empty() && mount_upper.starts_with(&os_drive_upper))
        {
            return Err(format!(
                "Tujuan relokasi tidak boleh berada di drive sistem ({}): {}",
                profile.mount_point, trimmed
            ));
        }

        if profile.is_removable {
            return Err(format!(
                "Tujuan relokasi tidak boleh di drive removable / USB ({}): {}",
                profile.drive_badge, trimmed
            ));
        }

        if profile.is_read_only {
            return Err(format!(
                "Drive tujuan bersifat read-only dan tidak dapat ditulisi: {}",
                trimmed
            ));
        }

        if !profile.file_system.trim().eq_ignore_ascii_case("NTFS") {
            let fs_name = if profile.file_system.trim().is_empty() {
                "Tidak diketahui"
            } else {
                profile.file_system.trim()
            };
            return Err(format!(
                "Drive tujuan harus berformat NTFS untuk mendukung NTFS Junction (ditemukan {}): {}",
                fs_name, trimmed
            ));
        }

        Ok(profile)
    }

    fn resolve_scan_dest_root(dest_root_opt: Option<&str>, profiles: &[DriveProfile]) -> String {
        if let Some(raw) = dest_root_opt.map(str::trim).filter(|s| !s.is_empty()) {
            return raw.to_string();
        }

        let default_path = Path::new(DEFAULT_DEST_ROOT);
        if Self::validate_relocation_destination(default_path, profiles).is_ok() {
            return DEFAULT_DEST_ROOT.to_string();
        }

        for profile in profiles {
            if profile.mount_point.is_empty() {
                continue;
            }
            let mount_root = if profile.mount_point.len() == 2
                && profile.mount_point.as_bytes()[1] == b':'
            {
                PathBuf::from(format!("{}\\", profile.mount_point))
            } else {
                PathBuf::from(&profile.mount_point)
            };
            let candidate = mount_root.join("RapihMoved");
            if Self::validate_relocation_destination(&candidate, profiles).is_ok() {
                return candidate.to_string_lossy().to_string();
            }
        }

        DEFAULT_DEST_ROOT.to_string()
    }

    fn collect_drive_state() -> (Vec<DriveProfile>, HashMap<String, u64>) {
        let disks = Disks::new_with_refreshed_list();
        let mut profiles = Vec::with_capacity(disks.list().len());
        let mut free_by_mount = HashMap::new();

        for disk in disks.iter() {
            let mount_point = disk.mount_point().to_string_lossy().to_string();
            let file_system = disk.file_system().to_string_lossy().to_string();
            let profile = fs_utils::classify_drive_profile(
                mount_point.clone(),
                disk.kind(),
                disk.is_removable(),
                file_system,
                disk.is_read_only(),
            );
            free_by_mount.insert(normalize_mount_key(&mount_point), disk.available_space());
            profiles.push(profile);
        }

        (profiles, free_by_mount)
    }

    fn is_dest_inside_src(src: &Path, dest: &Path) -> bool {
        let src_norm = src
            .to_string_lossy()
            .trim()
            .replace('/', "\\")
            .trim_end_matches('\\')
            .to_lowercase();
        let dest_norm = dest
            .to_string_lossy()
            .trim()
            .replace('/', "\\")
            .trim_end_matches('\\')
            .to_lowercase();
        if src_norm.is_empty() {
            return false;
        }
        dest_norm == src_norm || dest_norm.starts_with(&format!("{}\\", src_norm))
    }

    fn scan_app_candidates(
        dest_root: &Path,
        running_exes: &[String],
        current_exe_dir: &str,
        gate: &DriveConcurrencyGate,
        seen: &mut HashSet<String>,
        items: &mut Vec<RelocateCandidate>,
    ) {
        struct PendingApp {
            path: PathBuf,
            name: String,
            target_path: PathBuf,
            automation_label: &'static str,
            is_running: bool,
        }

        let mut pending: Vec<PendingApp> = Vec::new();
        let mut app_roots: Vec<(PathBuf, &str)> = Vec::new();

        if let Ok(local_app) = std::env::var("LOCALAPPDATA") {
            let local_path = PathBuf::from(&local_app);
            let programs = local_path.join("Programs");
            if programs.exists() {
                app_roots.push((programs, "Apps"));
            }

            // CapCut stores heavy installed binaries inside Local\CapCut\Apps
            let capcut_apps = local_path.join("CapCut").join("Apps");
            if capcut_apps.exists() && !fs_utils::is_reparse_point(&capcut_apps) {
                let path_str = capcut_apps.to_string_lossy().to_string();
                let lower = path_str.to_lowercase();
                if lower.starts_with("c:") && seen.insert(lower.clone()) {
                    pending.push(PendingApp {
                        path: capcut_apps,
                        name: "CapCut (Apps)".to_string(),
                        target_path: dest_root.join("Apps").join("CapCutApps"),
                        automation_label: "Junction",
                        is_running: Self::is_path_in_use(&lower, running_exes),
                    });
                }
            }
        }

        for extra in [r"C:\src", r"C:\tools"] {
            let p = PathBuf::from(extra);
            if p.exists() {
                app_roots.push((p, "Tools"));
            }
        }

        for (root, group) in app_roots {
            let entries = match fs::read_dir(&root) {
                Ok(e) => e,
                Err(_) => continue,
            };

            for entry in entries.filter_map(Result::ok) {
                let path = entry.path();
                if !path.is_dir() || fs_utils::is_reparse_point(&path) {
                    continue;
                }

                let path_str = path.to_string_lossy().to_string();
                let lower = path_str.to_lowercase();
                if lower.contains("common")
                    || lower.contains("windows")
                    || (!current_exe_dir.is_empty() && current_exe_dir.starts_with(&lower))
                {
                    continue;
                }

                if !seen.insert(lower.clone()) {
                    continue;
                }

                let name = entry.file_name().to_string_lossy().to_string();
                let target_path = dest_root.join(group).join(&name);
                let is_running = Self::is_path_in_use(&lower, running_exes);

                pending.push(PendingApp {
                    path,
                    name,
                    target_path,
                    automation_label: "Junction + PATH",
                    is_running,
                });
            }
        }

        let measured: Vec<RelocateCandidate> = pending
            .into_par_iter()
            .filter_map(|cand| {
                let size = fs_utils::dir_size_bytes_with_gate(&cand.path, gate);
                if size < MIN_APP_FOLDER_BYTES {
                    return None;
                }
                let path_str = cand.path.to_string_lossy().to_string();
                Some(RelocateCandidate {
                    id: format!("app_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                    name: cand.name,
                    source_path: path_str,
                    target_path: cand.target_path.to_string_lossy().to_string(),
                    is_dir: true,
                    size_bytes: size,
                    human_size: format_bytes(size),
                    category: RelocateCategory::App,
                    automation_label: cand.automation_label.to_string(),
                    env_var_name: None,
                    is_running: cand.is_running,
                })
            })
            .collect();

        items.extend(measured);
    }

    fn scan_dev_cache_candidates(
        dest_root: &Path,
        running_exes: &[String],
        gate: &DriveConcurrencyGate,
        seen: &mut HashSet<String>,
        items: &mut Vec<RelocateCandidate>,
    ) {
        let user_profile = match std::env::var("USERPROFILE") {
            Ok(p) => PathBuf::from(p),
            Err(_) => return,
        };
        let local_app = std::env::var("LOCALAPPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|_| user_profile.join("AppData").join("Local"));
        let roaming_app = std::env::var("APPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|_| user_profile.join("AppData").join("Roaming"));

        let known_caches: Vec<(PathBuf, &str, &str, Option<&str>)> = vec![
            (user_profile.join(".rustup"), "Rustup Toolchains", "Rustup", Some("RUSTUP_HOME")),
            (user_profile.join(".cargo"), "Cargo Cache", "Cargo", Some("CARGO_HOME")),
            (user_profile.join(".gradle"), "Gradle Cache", "Gradle", Some("GRADLE_USER_HOME")),
            (user_profile.join(".m2"), "Maven Cache", "Maven", None),
            (user_profile.join(".cache"), "User Cache (.cache)", "DotCache", None),
            (local_app.join("Pub").join("Cache"), "Pub Cache (Flutter)", "PubCache", Some("PUB_CACHE")),
            (local_app.join("Android").join("Sdk"), "Android SDK", "AndroidSdk", Some("ANDROID_HOME")),
            (local_app.join("Arduino15").join("packages"), "Arduino Packages", "ArduinoPackages", None),
            (local_app.join("npm-cache"), "npm Cache", "NpmCache", None),
            (roaming_app.join("npm-cache"), "npm Cache", "NpmCacheRoaming", None),
            (local_app.join("pip").join("Cache"), "pip Cache", "PipCache", None),
            (local_app.join("uv").join("cache"), "uv Cache", "UvCache", None),
        ];

        struct PendingDev {
            path: PathBuf,
            display_name: String,
            folder_name: String,
            env_var: Option<String>,
            is_running: bool,
        }

        let mut pending = Vec::new();
        for (path, display_name, folder_name, env_var) in known_caches {
            if !path.exists() || !path.is_dir() || fs_utils::is_reparse_point(&path) {
                continue;
            }
            let path_str = path.to_string_lossy().to_string();
            let lower = path_str.to_lowercase();
            if !lower.starts_with("c:") || !seen.insert(lower.clone()) {
                continue;
            }
            pending.push(PendingDev {
                path,
                display_name: display_name.to_string(),
                folder_name: folder_name.to_string(),
                env_var: env_var.map(str::to_string),
                is_running: Self::is_path_in_use(&lower, running_exes),
            });
        }

        let measured: Vec<RelocateCandidate> = pending
            .into_par_iter()
            .filter_map(|cand| {
                let size = fs_utils::dir_size_bytes_with_gate(&cand.path, gate);
                if size < MIN_APP_FOLDER_BYTES {
                    return None;
                }
                let path_str = cand.path.to_string_lossy().to_string();
                let target_path = dest_root.join("DevCache").join(&cand.folder_name);
                let auto_label = if cand.env_var.is_some() {
                    "Junction + Env".to_string()
                } else {
                    "Junction".to_string()
                };
                Some(RelocateCandidate {
                    id: format!("dev_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                    name: cand.display_name,
                    source_path: path_str,
                    target_path: target_path.to_string_lossy().to_string(),
                    is_dir: true,
                    size_bytes: size,
                    human_size: format_bytes(size),
                    category: RelocateCategory::DevCache,
                    automation_label: auto_label,
                    env_var_name: cand.env_var,
                    is_running: cand.is_running,
                })
            })
            .collect();

        items.extend(measured);
    }

    fn scan_large_file_candidates(
        dest_root: &Path,
        gate: &DriveConcurrencyGate,
        seen: &mut HashSet<String>,
        items: &mut Vec<RelocateCandidate>,
    ) {
        let user_profile = match std::env::var("USERPROFILE") {
            Ok(p) => PathBuf::from(p),
            Err(_) => return,
        };

        let folders: Vec<(&str, PathBuf)> = ["Downloads", "Videos", "Documents", "Desktop", "Pictures"]
            .into_iter()
            .filter_map(|folder| {
                let dir = user_profile.join(folder);
                if !dir.exists() || fs_utils::is_reparse_point(&dir) {
                    return None;
                }
                let lower_dir = dir.to_string_lossy().to_lowercase();
                if !lower_dir.starts_with("c:") {
                    return None;
                }
                Some((folder, dir))
            })
            .collect();

        let per_folder: Vec<Vec<RelocateCandidate>> = folders
            .into_par_iter()
            .map(|(folder, dir)| {
                let _permit = gate.acquire(&dir);
                let mut found = Vec::new();
                for entry in WalkDir::new(&dir)
                    .max_depth(3)
                    .follow_links(false)
                    .into_iter()
                    .filter_entry(|e| !fs_utils::is_reparse_point(e.path()))
                    .filter_map(Result::ok)
                {
                    if fs_utils::is_reparse_point(entry.path()) || !entry.file_type().is_file() {
                        continue;
                    }
                    let Ok(meta) = entry.metadata() else {
                        continue;
                    };
                    let size = meta.len();
                    if size < MIN_LARGE_FILE_BYTES {
                        continue;
                    }
                    let path_str = entry.path().to_string_lossy().to_string();
                    let filename = entry.file_name().to_string_lossy().to_string();
                    let target_path = dest_root.join("Files").join(folder).join(&filename);
                    found.push(RelocateCandidate {
                        id: format!("file_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                        name: filename,
                        source_path: path_str,
                        target_path: target_path.to_string_lossy().to_string(),
                        is_dir: false,
                        size_bytes: size,
                        human_size: format_bytes(size),
                        category: RelocateCategory::LargeFile,
                        automation_label: "Pindah Bersih".to_string(),
                        env_var_name: None,
                        is_running: false,
                    });
                }
                found
            })
            .collect();

        for list in per_folder {
            for cand in list {
                if seen.insert(cand.source_path.to_lowercase()) {
                    items.push(cand);
                }
            }
        }
    }

    fn running_process_paths() -> Vec<String> {
        let mut sys = System::new();
        sys.refresh_processes(sysinfo::ProcessesToUpdate::All, true);
        sys.processes()
            .values()
            .filter_map(|p| p.exe())
            .map(|p| p.to_string_lossy().to_lowercase())
            .collect()
    }

    fn is_path_in_use(dir_lower: &str, running_exes: &[String]) -> bool {
        let prefix = if dir_lower.ends_with('\\') {
            dir_lower.to_string()
        } else {
            format!("{}\\", dir_lower)
        };
        running_exes
            .iter()
            .any(|exe| exe == dir_lower || exe.starts_with(&prefix))
    }

    fn acquire_move_permits<'a>(
        gate: &'a DriveConcurrencyGate,
        src: &Path,
        dest: &Path,
    ) -> (DrivePermit, Option<DrivePermit>) {
        let profiles = gate.profiles();
        let m1 = fs_utils::profile_for_path(src, profiles)
            .mount_point
            .to_lowercase();
        let m2 = fs_utils::profile_for_path(dest, profiles)
            .mount_point
            .to_lowercase();
        if m1 == m2 {
            (gate.acquire(src), None)
        } else if m1 <= m2 {
            let p1 = gate.acquire(src);
            let p2 = gate.acquire(dest);
            (p1, Some(p2))
        } else {
            let p2 = gate.acquire(dest);
            let p1 = gate.acquire(src);
            (p1, Some(p2))
        }
    }

    fn create_ntfs_junction(junction_path: &Path, target_path: &Path) -> Result<(), String> {
        #[cfg(windows)]
        {
            let output = Command::new("cmd")
                .args([
                    "/C",
                    "mklink",
                    "/J",
                    &junction_path.to_string_lossy(),
                    &target_path.to_string_lossy(),
                ])
                .output()
                .map_err(|e| e.to_string())?;

            if output.status.success() {
                Ok(())
            } else {
                let err = String::from_utf8_lossy(&output.stderr).trim().to_string();
                let out = String::from_utf8_lossy(&output.stdout).trim().to_string();
                if err.is_empty() {
                    Err(out)
                } else {
                    Err(err)
                }
            }
        }
        #[cfg(not(windows))]
        {
            let _ = (junction_path, target_path);
            Ok(())
        }
    }

    fn remove_junction(junction_path: &Path) -> Result<(), String> {
        #[cfg(windows)]
        {
            let output = Command::new("cmd")
                .args(["/C", "rmdir", &junction_path.to_string_lossy()])
                .output()
                .map_err(|e| e.to_string())?;

            if output.status.success() {
                Ok(())
            } else {
                Err(String::from_utf8_lossy(&output.stderr).to_string())
            }
        }
        #[cfg(not(windows))]
        {
            let _ = junction_path;
            Ok(())
        }
    }

    fn sync_windows_env_and_path(
        old_path: &str,
        new_path: &str,
        env_var_name: Option<&str>,
    ) -> Vec<String> {
        let mut results = Self::sync_windows_env_and_path_batch(&[EnvBatchItem {
            old_path: old_path.to_string(),
            new_path: new_path.to_string(),
            env_var: env_var_name.map(str::to_string),
        }]);
        results.pop().unwrap_or_default()
    }

    fn sync_windows_env_and_path_batch(updates: &[EnvBatchItem]) -> Vec<Vec<String>> {
        if updates.is_empty() {
            return Vec::new();
        }

        #[cfg(windows)]
        {
            let _guard = env_lock().lock().unwrap_or_else(|e| e.into_inner());
            let Ok(payload_json) = serde_json::to_string(updates) else {
                return vec![Vec::new(); updates.len()];
            };

            let ps_script = r#"
$raw = $env:RAPIH_ENV_BATCH
if (-not $raw) { exit 0 }
$items = ConvertFrom-Json $raw
if ($items -isnot [System.Array]) { $items = @($items) }

$envKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
if (-not $envKey) { exit 1 }

$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$parts = if ($userPath) { $userPath -split ';' } else { @() }
$pathChanged = $false
$joinedPath = $userPath

$perItemUpdated = @()
for ($i = 0; $i -lt $items.Count; $i++) {
    $perItemUpdated += ,(New-Object System.Collections.Generic.List[string])
}

if ($parts.Count -gt 0) {
    $newParts = for ($pIdx = 0; $pIdx -lt $parts.Count; $pIdx++) {
        $part = $parts[$pIdx]
        $replaced = $part
        if ($part) {
            $trimmedPart = $part.Trim().TrimEnd('\', '/')
            for ($i = 0; $i -lt $items.Count; $i++) {
                $oldNorm = ([string]$items[$i].old_path).Trim().TrimEnd('\', '/')
                $newNorm = ([string]$items[$i].new_path).Trim().TrimEnd('\', '/')
                if ($oldNorm) {
                    $prefix = $oldNorm + '\'
                    if ($trimmedPart.Equals($oldNorm, [StringComparison]::OrdinalIgnoreCase)) {
                        $replaced = $newNorm
                        $pathChanged = $true
                        if (-not $perItemUpdated[$i].Contains('Path')) { $perItemUpdated[$i].Add('Path') }
                        break
                    } elseif ($trimmedPart.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
                        $suffix = $trimmedPart.Substring($oldNorm.Length)
                        $replaced = $newNorm + $suffix
                        $pathChanged = $true
                        if (-not $perItemUpdated[$i].Contains('Path')) { $perItemUpdated[$i].Add('Path') }
                        break
                    }
                }
            }
        }
        $replaced
    }
    if ($pathChanged) {
        $joinedPath = $newParts -join ';'
        $kind = try { $envKey.GetValueKind('Path') } catch { [Microsoft.Win32.RegistryValueKind]::ExpandString }
        $envKey.SetValue('Path', $joinedPath, $kind)
    }
}

$anyEnvWritten = $pathChanged
$lastVarName = $null
$lastVarVal = $null
for ($i = 0; $i -lt $items.Count; $i++) {
    $knownVar = ([string]$items[$i].env_var).Trim()
    if ($knownVar) {
        $newNorm = ([string]$items[$i].new_path).Trim().TrimEnd('\', '/')
        $envKey.SetValue($knownVar, $newNorm, [Microsoft.Win32.RegistryValueKind]::String)
        $perItemUpdated[$i].Add($knownVar)
        $anyEnvWritten = $true
        $lastVarName = $knownVar
        $lastVarVal = $newNorm
    }
}
$envKey.Close()

if ($anyEnvWritten) {
    try {
        $sig = '[DllImport("user32.dll", SetLastError=true, CharSet=CharSet.Auto)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);'
        $u32 = Add-Type -Namespace Win32 -Name RapihEnvBroadcast -MemberDefinition $sig -PassThru -ErrorAction Stop
        $res = [UIntPtr]::Zero
        [void]$u32::SendMessageTimeout([IntPtr]0xffff, 0x001A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$res)
    } catch {
        if ($lastVarName) {
            [Environment]::SetEnvironmentVariable($lastVarName, $lastVarVal, 'User')
        } elseif ($pathChanged) {
            [Environment]::SetEnvironmentVariable('Path', $joinedPath, 'User')
        }
    }
}

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
for ($i = 0; $i -lt $items.Count; $i++) {
    Write-Output ("$i=" + ($perItemUpdated[$i] -join ','))
}
"#;

            let mut cmd = Command::new("powershell");
            cmd.env("RAPIH_ENV_BATCH", payload_json);
            cmd.args(["-NoProfile", "-NonInteractive", "-Command", ps_script]);

            let mut out = vec![Vec::new(); updates.len()];
            if let Ok(output) = cmd.output() {
                if output.status.success() {
                    let stdout = String::from_utf8_lossy(&output.stdout);
                    for line in stdout.lines() {
                        if let Some((idx_s, vars_s)) = line.trim().split_once('=') {
                            if let Ok(idx) = idx_s.parse::<usize>() {
                                if idx < out.len() {
                                    out[idx] = vars_s
                                        .split(',')
                                        .map(|s| s.trim().to_string())
                                        .filter(|s| !s.is_empty())
                                        .collect();
                                }
                            }
                        }
                    }
                }
            }
            out
        }
        #[cfg(not(windows))]
        {
            vec![Vec::new(); updates.len()]
        }
    }

    #[cfg(test)]
    fn apply_batch_path_updates(
        user_path: &str,
        updates: &[EnvBatchItem],
    ) -> (String, bool, Vec<Vec<String>>) {
        let mut per_item: Vec<Vec<String>> = updates
            .iter()
            .map(|u| {
                u.env_var
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(|s| vec![s.to_string()])
                    .unwrap_or_default()
            })
            .collect();

        if user_path.is_empty() {
            return (String::new(), false, per_item);
        }

        let mut changed = false;
        let new_parts: Vec<String> = user_path
            .split(';')
            .map(|part| {
                let trimmed = part.trim().trim_end_matches(&['\\', '/'][..]);
                if trimmed.is_empty() {
                    return part.to_string();
                }
                for (i, upd) in updates.iter().enumerate() {
                    let old_norm = upd.old_path.trim().trim_end_matches(&['\\', '/'][..]);
                    let new_norm = upd.new_path.trim().trim_end_matches(&['\\', '/'][..]);
                    if old_norm.is_empty() {
                        continue;
                    }
                    let prefix = format!("{}\\", old_norm);
                    if trimmed.eq_ignore_ascii_case(old_norm) {
                        changed = true;
                        if !per_item[i].iter().any(|v| v == "Path") {
                            per_item[i].insert(0, "Path".to_string());
                        }
                        return new_norm.to_string();
                    }
                    let trimmed_lower = trimmed.to_lowercase();
                    let prefix_lower = prefix.to_lowercase();
                    if trimmed_lower.starts_with(&prefix_lower) {
                        let suffix = &trimmed[old_norm.len()..];
                        changed = true;
                        if !per_item[i].iter().any(|v| v == "Path") {
                            per_item[i].insert(0, "Path".to_string());
                        }
                        return format!("{}{}", new_norm, suffix);
                    }
                }
                part.to_string()
            })
            .collect();

        (new_parts.join(";"), changed, per_item)
    }

    fn get_history_path() -> PathBuf {
        if let Ok(local_app) = std::env::var("LOCALAPPDATA") {
            let trimmed = local_app.trim();
            if !trimmed.is_empty() {
                return PathBuf::from(trimmed)
                    .join("RapihEuy")
                    .join("relocation_history.json");
            }
        }
        PathBuf::from(".rapih_relocation_history.json")
    }

    fn load_history() -> Vec<RelocateMovedRecord> {
        Self::load_history_from(&Self::get_history_path())
    }

    fn load_history_from(path: &Path) -> Vec<RelocateMovedRecord> {
        let _guard = history_lock().lock().unwrap_or_else(|e| e.into_inner());
        Self::read_history_unlocked(path)
    }

    fn read_history_unlocked(path: &Path) -> Vec<RelocateMovedRecord> {
        if !path.exists() {
            return Vec::new();
        }
        fs::read_to_string(path)
            .ok()
            .and_then(|c| serde_json::from_str(&c).ok())
            .unwrap_or_default()
    }

    fn save_history_to(path: &Path, records: &[RelocateMovedRecord]) -> io::Result<()> {
        let _guard = history_lock().lock().unwrap_or_else(|e| e.into_inner());
        let json = serde_json::to_string_pretty(records)?;
        fs_utils::write_file_atomic(path, json.as_bytes())
    }

    fn append_history_at(path: &Path, added: Vec<RelocateMovedRecord>) -> io::Result<()> {
        let _guard = history_lock().lock().unwrap_or_else(|e| e.into_inner());
        let mut records = Self::read_history_unlocked(path);
        let mut existing_ids: HashSet<String> =
            records.iter().map(|r| r.id.clone()).collect();
        for rec in added {
            if existing_ids.insert(rec.id.clone()) {
                records.push(rec);
            }
        }
        let json = serde_json::to_string_pretty(&records)?;
        fs_utils::write_file_atomic(path, json.as_bytes())
    }
}

fn normalize_mount_key(mount: &str) -> String {
    let mut s = mount
        .trim()
        .trim_start_matches(r"\\?\")
        .replace('/', "\\")
        .to_lowercase();
    if s.len() == 2 && s.as_bytes()[1] == b':' {
        s.push('\\');
    }
    #[cfg(windows)]
    if !s.is_empty() && !s.ends_with('\\') {
        s.push('\\');
    }
    s
}

#[cfg(test)]
mod tests {
    use super::*;
    use sysinfo::DiskKind;

    fn mock_profile(
        mount: &str,
        kind: DiskKind,
        is_removable: bool,
        fs_name: &str,
        is_read_only: bool,
    ) -> DriveProfile {
        fs_utils::classify_drive_profile(
            mount.to_string(),
            kind,
            is_removable,
            fs_name.to_string(),
            is_read_only,
        )
    }

    #[test]
    fn test_move_junction_and_restore_dir() {
        let base = std::env::temp_dir().join(format!("rapih_reloc_test_{}", std::process::id()));
        let src_dir = base.join("src_app");
        let dest_dir = base.join("dest_d").join("src_app");

        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&src_dir).unwrap();
        fs::write(src_dir.join("app.dat"), b"hello-rapih").unwrap();

        assert!(!fs_utils::is_reparse_point(&src_dir));

        fs_utils::move_dir_safely(&src_dir, &dest_dir).unwrap();
        assert!(!src_dir.exists());
        assert!(dest_dir.join("app.dat").exists());

        Relocator::create_ntfs_junction(&src_dir, &dest_dir).unwrap();
        assert!(fs_utils::is_reparse_point(&src_dir));
        assert_eq!(fs::read(src_dir.join("app.dat")).unwrap(), b"hello-rapih");

        Relocator::remove_junction(&src_dir).unwrap();
        assert!(!src_dir.exists());
        assert!(dest_dir.join("app.dat").exists());

        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn test_destination_guard_blocks_c_usb_readonly_and_fat32() {
        let profiles = vec![
            mock_profile(r"C:\", DiskKind::SSD, false, "NTFS", false),
            mock_profile(r"D:\", DiskKind::HDD, false, "NTFS", false),
            mock_profile(r"E:\", DiskKind::Unknown(0), true, "NTFS", false),
            mock_profile(r"F:\", DiskKind::HDD, false, "FAT32", false),
            mock_profile(r"G:\", DiskKind::SSD, false, "exFAT", false),
            mock_profile(r"H:\", DiskKind::HDD, false, "NTFS", true),
        ];

        assert!(Relocator::validate_relocation_destination(
            Path::new(r"C:\RapihMoved\Apps"),
            &profiles
        )
        .is_err());

        assert!(Relocator::validate_relocation_destination(
            Path::new(r"E:\RapihMoved\Apps"),
            &profiles
        )
        .is_err());

        assert!(Relocator::validate_relocation_destination(
            Path::new(r"F:\RapihMoved\Apps"),
            &profiles
        )
        .is_err());

        assert!(Relocator::validate_relocation_destination(
            Path::new(r"G:\RapihMoved\Apps"),
            &profiles
        )
        .is_err());

        assert!(Relocator::validate_relocation_destination(
            Path::new(r"H:\RapihMoved\Apps"),
            &profiles
        )
        .is_err());

        assert!(Relocator::validate_relocation_destination(
            Path::new(r"Z:\RapihMoved\Apps"),
            &profiles
        )
        .is_err());

        let ok_prof = Relocator::validate_relocation_destination(
            Path::new(r"D:\RapihMoved\Apps"),
            &profiles,
        )
        .unwrap();
        assert_eq!(ok_prof.mount_point, r"D:\");
    }

    #[test]
    fn test_parallel_free_space_reservation_and_collision() {
        let mut free_map = HashMap::new();
        // 200 MB total free on D:\ -> with 64 MB buffer, at most 136 MB can be committed
        free_map.insert(normalize_mount_key(r"D:\"), 200 * 1024 * 1024);

        let mut reserver = SpaceAndTargetReserver::new(free_map);
        assert!(reserver.reserve_space(r"D:\", 80 * 1024 * 1024).is_ok());
        // Remaining is 120 MB; second 80 MB + 64 MB buffer = 144 MB > 120 MB -> blocked!
        assert!(reserver.reserve_space(r"D:\", 80 * 1024 * 1024).is_err());
        // Smaller 40 MB + 64 MB buffer = 104 MB <= 120 MB -> allowed!
        assert!(reserver.reserve_space(r"D:\", 40 * 1024 * 1024).is_ok());

        // Collision reservation on identical destination paths
        let base = std::env::temp_dir().join(format!("rapih_res_coll_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&base).unwrap();
        let target = base.join("Tool");
        let t1 = reserver.reserve_target(&target);
        let t2 = reserver.reserve_target(&target);
        assert_ne!(t1, t2);
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn test_execute_relocation_guard_blocks_usb_without_moving() {
        let base = std::env::temp_dir().join(format!("rapih_reloc_usb_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let src_dir = base.join("my_cache");
        let dest_dir = base.join("usb_mount").join("my_cache");
        let history_path = base.join("relocation_history.json");
        fs::create_dir_all(&src_dir).unwrap();
        fs::write(src_dir.join("data.bin"), vec![5u8; 4096]).unwrap();

        let mount_usb = format!("{}\\", base.join("usb_mount").to_string_lossy());
        let profiles = vec![
            mock_profile(r"C:\", DiskKind::SSD, false, "NTFS", false),
            mock_profile(&mount_usb, DiskKind::Unknown(0), true, "NTFS", false),
        ];
        let mut free_map = HashMap::new();
        free_map.insert(normalize_mount_key(&mount_usb), 10 * 1024 * 1024 * 1024);

        let res = Relocator::execute_relocation_with_context(
            &[RelocateMoveItem {
                source_path: src_dir.to_string_lossy().to_string(),
                target_path: dest_dir.to_string_lossy().to_string(),
                is_dir: true,
                auto_link_path: true,
                env_var_name: Some("CARGO_HOME".to_string()),
            }],
            &profiles,
            free_map,
            &history_path,
            false,
        );

        assert_eq!(res.moved_count, 0);
        assert_eq!(res.skipped_count, 1);
        assert_eq!(res.errors.len(), 1);
        assert!(src_dir.join("data.bin").exists());
        assert!(!dest_dir.exists());

        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn test_env_batch_path_replacement_and_restore_env_inference() {
        let updates = vec![
            EnvBatchItem {
                old_path: r"C:\Users\Dev\.cargo".to_string(),
                new_path: r"D:\RapihMoved\DevCache\Cargo".to_string(),
                env_var: Some("CARGO_HOME".to_string()),
            },
            EnvBatchItem {
                old_path: r"C:\Users\Dev\AppData\Local\Programs\App".to_string(),
                new_path: r"D:\RapihMoved\Apps\App".to_string(),
                env_var: None,
            },
        ];

        let input_path =
            r"C:\Windows\System32;C:\Users\Dev\.cargo\bin;C:\Users\Dev\.cargo2\bin;c:\users\dev\appdata\local\programs\app";
        let (rewritten, changed, per_item) =
            Relocator::apply_batch_path_updates(input_path, &updates);

        assert!(changed);
        assert_eq!(
            rewritten,
            r"C:\Windows\System32;D:\RapihMoved\DevCache\Cargo\bin;C:\Users\Dev\.cargo2\bin;D:\RapihMoved\Apps\App"
        );
        assert_eq!(per_item[0], vec!["Path", "CARGO_HOME"]);
        assert_eq!(per_item[1], vec!["Path"]);

        // Test restore env var resolution for all named dev caches (explicit & legacy fallback)
        for var in [
            "RUSTUP_HOME",
            "CARGO_HOME",
            "GRADLE_USER_HOME",
            "PUB_CACHE",
            "ANDROID_HOME",
        ] {
            let rec = RelocateMovedRecord {
                id: "rel_1".to_string(),
                name: var.to_string(),
                source_path: r"C:\src".to_string(),
                target_path: r"D:\dest".to_string(),
                is_dir: true,
                junction_created: true,
                updated_env_vars: vec!["Path".to_string(), var.to_string()],
                env_var_name: Some(var.to_string()),
                size_bytes: 1024,
                human_size: "1.0 KB".to_string(),
                moved_at: "2026-12-28T00:00:00Z".to_string(),
            };
            assert_eq!(Relocator::infer_restore_env_var(&rec).as_deref(), Some(var));

            let legacy_rec = RelocateMovedRecord {
                env_var_name: None,
                ..rec
            };
            assert_eq!(
                Relocator::infer_restore_env_var(&legacy_rec).as_deref(),
                Some(var)
            );
        }
    }
}
