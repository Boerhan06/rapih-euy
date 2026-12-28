use crate::fs_utils::{self, DriveConcurrencyGate, DrivePermit, DriveProfile};
use crate::models::{
    format_bytes, DirectDeleteResult, QuarantineEntry, QuarantineIndex, QuarantineVaultOption,
};
use crate::scanner::Scanner;
use chrono::Utc;
use rayon::prelude::*;
use std::collections::{HashMap, HashSet};
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use sysinfo::Disks;

static INDEX_LOCK: OnceLock<Mutex<()>> = OnceLock::new();
static QUARANTINE_SEQ: AtomicU64 = AtomicU64::new(1);

fn index_lock() -> &'static Mutex<()> {
    INDEX_LOCK.get_or_init(|| Mutex::new(()))
}

#[derive(Debug, Clone)]
struct DriveSnapshot {
    profile: DriveProfile,
    available_bytes: u64,
}

pub struct QuarantineManager;

impl QuarantineManager {
    #[allow(dead_code)]
    pub fn get_vault_dir() -> PathBuf {
        let drives = Self::collect_drive_snapshots();
        let appdata_vault = Self::appdata_vault_dir();
        let vaults = Self::list_vaults_with_context(&[], &drives, &appdata_vault);
        let chosen = vaults
            .iter()
            .find(|v| v.recommended)
            .or_else(|| vaults.first())
            .map(|v| PathBuf::from(&v.path))
            .unwrap_or(appdata_vault);
        let _ = fs::create_dir_all(&chosen);
        chosen
    }

    pub fn list_vaults(source_paths: &[String]) -> Vec<QuarantineVaultOption> {
        let drives = Self::collect_drive_snapshots();
        let appdata_vault = Self::appdata_vault_dir();
        Self::list_vaults_with_context(source_paths, &drives, &appdata_vault)
    }

    pub fn load_index() -> QuarantineIndex {
        let drives = Self::collect_drive_snapshots();
        let registry_path = Self::vault_registry_path();
        let appdata_vault = Self::appdata_vault_dir();
        Self::load_index_with_context(&registry_path, &appdata_vault, &drives)
    }

    #[allow(dead_code)]
    pub fn save_index(index: &QuarantineIndex) -> io::Result<()> {
        let drives = Self::collect_drive_snapshots();
        let registry_path = Self::vault_registry_path();
        let appdata_vault = Self::appdata_vault_dir();
        Self::save_index_with_context(index, &registry_path, &appdata_vault, &drives)
    }

    pub fn quarantine_files(
        files: &[String],
        reason_map: Option<&HashMap<String, String>>,
        vault_root: Option<&str>,
    ) -> io::Result<Vec<QuarantineEntry>> {
        let drives = Self::collect_drive_snapshots();
        let registry_path = Self::vault_registry_path();
        let appdata_vault = Self::appdata_vault_dir();
        Self::quarantine_files_with_context(
            files,
            reason_map,
            vault_root,
            &registry_path,
            &appdata_vault,
            &drives,
        )
    }

    pub fn restore_files(entry_ids: &[String]) -> io::Result<usize> {
        let drives = Self::collect_drive_snapshots();
        let registry_path = Self::vault_registry_path();
        let appdata_vault = Self::appdata_vault_dir();
        Self::restore_files_with_context(entry_ids, &registry_path, &appdata_vault, &drives)
    }

    pub fn purge_files(entry_ids: &[String]) -> io::Result<usize> {
        let drives = Self::collect_drive_snapshots();
        let registry_path = Self::vault_registry_path();
        let appdata_vault = Self::appdata_vault_dir();
        Self::purge_files_with_context(entry_ids, &registry_path, &appdata_vault, &drives)
    }

    pub fn delete_files_directly(file_paths: &[String]) -> DirectDeleteResult {
        let profiles = fs_utils::detect_drive_profiles();
        let gate = DriveConcurrencyGate::from_profiles(&profiles);
        Self::delete_files_directly_with_gate(file_paths, &gate)
    }

    fn delete_files_directly_with_gate(
        file_paths: &[String],
        gate: &DriveConcurrencyGate,
    ) -> DirectDeleteResult {
        enum DeleteOutcome {
            DeletedFull(String, u64),
            DeletedPartial(u64, String),
            Skipped(String),
        }

        let outcomes: Vec<DeleteOutcome> = file_paths
            .par_iter()
            .map(|file_path_str| {
                let target = Path::new(file_path_str);
                if fs::symlink_metadata(target).is_err() {
                    return DeleteOutcome::Skipped(format!(
                        "Path tidak ditemukan: {}",
                        file_path_str
                    ));
                }

                if fs_utils::is_reparse_point(target) {
                    return DeleteOutcome::Skipped(format!(
                        "Dilewati karena reparse point / junction dilindungi: {}",
                        file_path_str
                    ));
                }

                let _permit = gate.acquire(target);
                let (ok, freed) = fs_utils::delete_path_best_effort(target);
                if ok {
                    if !target.exists() {
                        DeleteOutcome::DeletedFull(file_path_str.clone(), freed)
                    } else {
                        DeleteOutcome::DeletedPartial(
                            freed,
                            format!(
                                "Sebagian isi masih terkunci aplikasi lain: {}",
                                file_path_str
                            ),
                        )
                    }
                } else {
                    DeleteOutcome::Skipped(format!(
                        "Gagal menghapus (file terkunci atau akses ditolak): {}",
                        file_path_str
                    ))
                }
            })
            .collect();

        let mut deleted_count = 0usize;
        let mut skipped_count = 0usize;
        let mut freed_bytes = 0u64;
        let mut deleted_paths = Vec::new();
        let mut errors = Vec::new();

        for outcome in outcomes {
            match outcome {
                DeleteOutcome::DeletedFull(path, freed) => {
                    deleted_count += 1;
                    freed_bytes = freed_bytes.saturating_add(freed);
                    deleted_paths.push(path);
                }
                DeleteOutcome::DeletedPartial(freed, msg) => {
                    deleted_count += 1;
                    freed_bytes = freed_bytes.saturating_add(freed);
                    errors.push(msg);
                }
                DeleteOutcome::Skipped(msg) => {
                    skipped_count += 1;
                    errors.push(msg);
                }
            }
        }

        DirectDeleteResult {
            deleted_count,
            skipped_count,
            freed_bytes,
            human_freed: format_bytes(freed_bytes),
            deleted_paths,
            errors,
        }
    }

    fn collect_drive_snapshots() -> Vec<DriveSnapshot> {
        let disks = Disks::new_with_refreshed_list();
        disks
            .iter()
            .map(|disk| {
                let mount_point = disk.mount_point().to_string_lossy().to_string();
                let file_system = disk.file_system().to_string_lossy().to_string();
                let profile = fs_utils::classify_drive_profile(
                    mount_point,
                    disk.kind(),
                    disk.is_removable(),
                    file_system,
                    disk.is_read_only(),
                );
                DriveSnapshot {
                    profile,
                    available_bytes: disk.available_space(),
                }
            })
            .collect()
    }

    fn os_mount_norm() -> String {
        let drive = std::env::var("SystemDrive").unwrap_or_else(|_| "C:".to_string());
        Self::normalize_mount_str(&drive)
    }

    fn appdata_vault_dir() -> PathBuf {
        if let Ok(local_app) = std::env::var("LOCALAPPDATA") {
            let trimmed = local_app.trim();
            if !trimmed.is_empty() {
                return PathBuf::from(trimmed).join("RapihEuy").join("Quarantine");
            }
        }
        std::env::temp_dir().join("RapihEuy").join("Quarantine")
    }

    fn vault_registry_path() -> PathBuf {
        if let Ok(local_app) = std::env::var("LOCALAPPDATA") {
            let trimmed = local_app.trim();
            if !trimmed.is_empty() {
                return PathBuf::from(trimmed)
                    .join("RapihEuy")
                    .join("vault_registry.json");
            }
        }
        std::env::temp_dir()
            .join("RapihEuy")
            .join("vault_registry.json")
    }

    fn normalize_mount_str(raw: &str) -> String {
        let mut s = raw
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

    fn normalize_path_key(path: &Path) -> String {
        path.to_string_lossy()
            .trim()
            .trim_start_matches(r"\\?\")
            .replace('/', "\\")
            .trim_end_matches('\\')
            .to_lowercase()
    }

    fn drive_mount_root_path(mount_point: &str) -> PathBuf {
        let trimmed = mount_point.trim();
        if trimmed.len() == 2 && trimmed.as_bytes()[1] == b':' {
            PathBuf::from(format!("{}\\", trimmed))
        } else {
            PathBuf::from(trimmed)
        }
    }

    fn drive_letter_tag(mount_point: &str) -> String {
        let trimmed = mount_point.trim().trim_end_matches('\\');
        if trimmed.len() >= 2 && trimmed.as_bytes()[1] == b':' {
            trimmed[..2].to_ascii_uppercase()
        } else if trimmed.is_empty() {
            "Lokal".to_string()
        } else {
            trimmed.to_string()
        }
    }

    fn vault_id_for_mount(mount_point: &str, prefix: &str) -> String {
        let clean: String = mount_point
            .chars()
            .filter(|c| c.is_ascii_alphanumeric())
            .collect::<String>()
            .to_lowercase();
        if clean.is_empty() {
            format!("vault_{}", prefix)
        } else {
            format!("vault_{}_{}", prefix, clean)
        }
    }

    fn list_vaults_with_context(
        source_paths: &[String],
        drives: &[DriveSnapshot],
        appdata_vault: &Path,
    ) -> Vec<QuarantineVaultOption> {
        let profiles: Vec<DriveProfile> = drives.iter().map(|d| d.profile.clone()).collect();
        let os_mount = Self::os_mount_norm();

        let mut explicit_source_mounts: HashSet<String> = HashSet::new();
        for src in source_paths {
            let p = Path::new(src);
            let prof = fs_utils::profile_for_path(p, &profiles);
            if !prof.mount_point.is_empty() {
                explicit_source_mounts.insert(Self::normalize_mount_str(&prof.mount_point));
            } else {
                let s_norm = Self::normalize_mount_str(src);
                if s_norm.len() >= 3
                    && s_norm.as_bytes()[0].is_ascii_alphabetic()
                    && s_norm.as_bytes()[1] == b':'
                {
                    explicit_source_mounts.insert(s_norm[..3].to_string());
                }
            }
        }

        let effective_source_mounts: HashSet<String> = if explicit_source_mounts.is_empty() {
            let mut set = HashSet::new();
            set.insert(os_mount.clone());
            set
        } else {
            explicit_source_mounts.clone()
        };

        let mut candidates: Vec<QuarantineVaultOption> = Vec::new();
        let mut seen_vault_paths: HashSet<String> = HashSet::new();

        // 1. Secondary fixed writable drives (<drive>:\.rapih_quarantine)
        for snap in drives {
            if snap.profile.is_removable || snap.profile.is_read_only {
                continue;
            }
            let mount_norm = Self::normalize_mount_str(&snap.profile.mount_point);
            if mount_norm.is_empty() || mount_norm == os_mount {
                continue;
            }
            let vault_path = Self::drive_mount_root_path(&snap.profile.mount_point)
                .join(".rapih_quarantine");
            let path_key = Self::normalize_path_key(&vault_path);
            if !seen_vault_paths.insert(path_key) {
                continue;
            }

            let tag = Self::drive_letter_tag(&snap.profile.mount_point);
            let frees_source_space = !effective_source_mounts.contains(&mount_norm);

            candidates.push(QuarantineVaultOption {
                id: Self::vault_id_for_mount(&snap.profile.mount_point, "drive"),
                label: format!("Vault Drive {} ({})", tag, snap.profile.drive_badge),
                path: vault_path.to_string_lossy().to_string(),
                mount_point: Self::drive_mount_root_path(&snap.profile.mount_point)
                    .to_string_lossy()
                    .to_string(),
                available_bytes: snap.available_bytes,
                human_available: format_bytes(snap.available_bytes),
                is_removable: false,
                frees_source_space,
                recommended: false,
            });
        }

        // 2. AppData vault on OS / C: drive (or fallback when profile is writable)
        let appdata_profile = fs_utils::profile_for_path(appdata_vault, &profiles);
        let appdata_snap = drives.iter().find(|d| {
            Self::normalize_mount_str(&d.profile.mount_point)
                == Self::normalize_mount_str(&appdata_profile.mount_point)
        });
        let appdata_is_valid = if appdata_profile.mount_point.is_empty() {
            true
        } else {
            !appdata_profile.is_read_only && !appdata_profile.is_removable
        };

        if appdata_is_valid {
            let path_key = Self::normalize_path_key(appdata_vault);
            if seen_vault_paths.insert(path_key) {
                let mount_point = if appdata_profile.mount_point.is_empty() {
                    Self::drive_mount_root_path(&os_mount)
                        .to_string_lossy()
                        .to_string()
                } else {
                    Self::drive_mount_root_path(&appdata_profile.mount_point)
                        .to_string_lossy()
                        .to_string()
                };
                let mount_norm = Self::normalize_mount_str(&mount_point);
                let avail = appdata_snap.map(|s| s.available_bytes).unwrap_or(0);
                let tag = Self::drive_letter_tag(&mount_point);
                let frees_source_space = !effective_source_mounts.contains(&mount_norm);

                candidates.push(QuarantineVaultOption {
                    id: "vault_appdata".to_string(),
                    label: format!("Vault AppData ({})", tag),
                    path: appdata_vault.to_string_lossy().to_string(),
                    mount_point,
                    available_bytes: avail,
                    human_available: format_bytes(avail),
                    is_removable: false,
                    frees_source_space,
                    recommended: false,
                });
            }
        }

        // 3. Fast local quarantine on non-C source drives (including writable removable drives if user explicitly cleans one)
        for src_mount in &explicit_source_mounts {
            if *src_mount == os_mount {
                continue;
            }
            let Some(snap) = drives
                .iter()
                .find(|d| Self::normalize_mount_str(&d.profile.mount_point) == *src_mount)
            else {
                continue;
            };
            if snap.profile.is_read_only {
                continue;
            }
            let vault_path = Self::drive_mount_root_path(&snap.profile.mount_point)
                .join(".rapih_quarantine");
            let path_key = Self::normalize_path_key(&vault_path);
            if !seen_vault_paths.insert(path_key) {
                continue;
            }
            let tag = Self::drive_letter_tag(&snap.profile.mount_point);
            candidates.push(QuarantineVaultOption {
                id: Self::vault_id_for_mount(&snap.profile.mount_point, "local"),
                label: format!("Vault Lokal {} ({})", tag, snap.profile.drive_badge),
                path: vault_path.to_string_lossy().to_string(),
                mount_point: Self::drive_mount_root_path(&snap.profile.mount_point)
                    .to_string_lossy()
                    .to_string(),
                available_bytes: snap.available_bytes,
                human_available: format_bytes(snap.available_bytes),
                is_removable: snap.profile.is_removable,
                frees_source_space: false,
                recommended: false,
            });
        }

        // Select exactly one recommended non-removable vault:
        // Priority 1: non-OS fixed internal drive with frees_source_space (largest available space)
        // Priority 2: any fixed internal drive with frees_source_space (e.g. AppData when cleaning D:)
        // Priority 3: AppData vault fallback, or first non-removable vault
        let best_idx = candidates
            .iter()
            .enumerate()
            .filter(|(_, c)| !c.is_removable && c.frees_source_space)
            .max_by_key(|(_, c)| {
                let is_secondary = Self::normalize_mount_str(&c.mount_point) != os_mount;
                (is_secondary, c.available_bytes)
            })
            .map(|(idx, _)| idx)
            .or_else(|| {
                candidates
                    .iter()
                    .position(|c| !c.is_removable && c.id == "vault_appdata")
            })
            .or_else(|| candidates.iter().position(|c| !c.is_removable));

        if let Some(idx) = best_idx {
            candidates[idx].recommended = true;
        }

        candidates.sort_by(|a, b| {
            b.recommended
                .cmp(&a.recommended)
                .then_with(|| b.frees_source_space.cmp(&a.frees_source_space))
                .then_with(|| a.is_removable.cmp(&b.is_removable))
                .then_with(|| b.available_bytes.cmp(&a.available_bytes))
        });

        candidates
    }

    fn resolve_target_vault(
        files: &[String],
        vault_root: Option<&str>,
        drives: &[DriveSnapshot],
        appdata_vault: &Path,
    ) -> io::Result<PathBuf> {
        let profiles: Vec<DriveProfile> = drives.iter().map(|d| d.profile.clone()).collect();

        if let Some(raw) = vault_root.map(str::trim).filter(|s| !s.is_empty()) {
            let candidate = PathBuf::from(raw);
            if fs_utils::is_reparse_point(&candidate) {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidInput,
                    format!(
                        "Lokasi vault karantina tidak boleh berupa reparse point / junction: {}",
                        raw
                    ),
                ));
            }

            let profile = fs_utils::profile_for_path(&candidate, &profiles);
            if profile.is_read_only {
                return Err(io::Error::new(
                    io::ErrorKind::PermissionDenied,
                    format!("Drive vault karantina bersifat read-only: {}", raw),
                ));
            }

            #[cfg(windows)]
            if profile.mount_point.is_empty() && !candidate.exists() {
                let is_drive_prefixed = raw.len() >= 2
                    && raw.as_bytes()[0].is_ascii_alphabetic()
                    && raw.as_bytes()[1] == b':';
                if is_drive_prefixed {
                    return Err(io::Error::new(
                        io::ErrorKind::NotFound,
                        format!("Drive vault karantina tidak tersedia: {}", raw),
                    ));
                }
            }

            let vault_norm = Self::normalize_path_key(&candidate);
            for src in files {
                let src_norm = Self::normalize_path_key(Path::new(src));
                if !src_norm.is_empty()
                    && (vault_norm == src_norm
                        || vault_norm.starts_with(&format!("{}\\", src_norm)))
                {
                    return Err(io::Error::new(
                        io::ErrorKind::InvalidInput,
                        "Lokasi vault karantina tidak boleh berada di dalam file/folder yang dikarantina",
                    ));
                }
            }

            return Ok(candidate);
        }

        let options = Self::list_vaults_with_context(files, drives, appdata_vault);
        let chosen = options
            .iter()
            .find(|v| v.recommended)
            .or_else(|| options.iter().find(|v| !v.is_removable))
            .map(|v| PathBuf::from(&v.path))
            .unwrap_or_else(|| appdata_vault.to_path_buf());
        Ok(chosen)
    }

    fn read_registry_locked(registry_path: &Path) -> Vec<PathBuf> {
        if !registry_path.exists() {
            return Vec::new();
        }
        let Ok(content) = fs::read_to_string(registry_path) else {
            return Vec::new();
        };
        serde_json::from_str::<Vec<String>>(&content)
            .unwrap_or_default()
            .into_iter()
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .map(PathBuf::from)
            .collect()
    }

    fn register_vault_locked(registry_path: &Path, vault_dir: &Path) -> io::Result<()> {
        let mut vaults = Self::read_registry_locked(registry_path);
        let target_key = Self::normalize_path_key(vault_dir);
        if vaults
            .iter()
            .any(|v| Self::normalize_path_key(v) == target_key)
        {
            return Ok(());
        }
        vaults.push(vault_dir.to_path_buf());
        let raw_list: Vec<String> = vaults
            .into_iter()
            .map(|p| p.to_string_lossy().to_string())
            .collect();
        let json = serde_json::to_string_pretty(&raw_list)?;
        fs_utils::write_file_atomic(registry_path, json.as_bytes())
    }

    fn discover_vault_dirs_locked(
        registry_path: &Path,
        appdata_vault: &Path,
        drives: &[DriveSnapshot],
    ) -> Vec<PathBuf> {
        let mut dirs = Vec::new();
        let mut seen = HashSet::new();

        let mut push_unique = |p: PathBuf| {
            let key = Self::normalize_path_key(&p);
            if !key.is_empty() && seen.insert(key) {
                dirs.push(p);
            }
        };

        for reg in Self::read_registry_locked(registry_path) {
            push_unique(reg);
        }

        push_unique(appdata_vault.to_path_buf());

        for snap in drives {
            if snap.profile.mount_point.is_empty() {
                continue;
            }
            let candidate = Self::drive_mount_root_path(&snap.profile.mount_point)
                .join(".rapih_quarantine");
            if !snap.profile.is_removable || candidate.join("quarantine_index.json").exists() {
                push_unique(candidate);
            }
        }

        dirs
    }

    fn read_single_vault_index(vault_dir: &Path) -> QuarantineIndex {
        let index_path = vault_dir.join("quarantine_index.json");
        if !index_path.exists() {
            return QuarantineIndex {
                entries: Vec::new(),
                total_size_bytes: 0,
                human_total_size: "0 B".to_string(),
            };
        }
        match fs::read_to_string(&index_path) {
            Ok(content) => serde_json::from_str(&content).unwrap_or_else(|_| QuarantineIndex {
                entries: Vec::new(),
                total_size_bytes: 0,
                human_total_size: "0 B".to_string(),
            }),
            Err(_) => QuarantineIndex {
                entries: Vec::new(),
                total_size_bytes: 0,
                human_total_size: "0 B".to_string(),
            },
        }
    }

    fn write_single_vault_index(vault_dir: &Path, entries: Vec<QuarantineEntry>) -> io::Result<()> {
        fs::create_dir_all(vault_dir)?;
        let total_size_bytes: u64 = entries.iter().map(|e| e.size_bytes).sum();
        let index = QuarantineIndex {
            entries,
            total_size_bytes,
            human_total_size: format_bytes(total_size_bytes),
        };
        let json = serde_json::to_string_pretty(&index)?;
        fs_utils::write_file_atomic(&vault_dir.join("quarantine_index.json"), json.as_bytes())
    }

    fn load_index_with_context(
        registry_path: &Path,
        appdata_vault: &Path,
        drives: &[DriveSnapshot],
    ) -> QuarantineIndex {
        let _guard = index_lock().lock().unwrap_or_else(|e| e.into_inner());
        let vault_dirs = Self::discover_vault_dirs_locked(registry_path, appdata_vault, drives);

        let mut merged = Vec::new();
        let mut seen_ids = HashSet::new();

        for vault_dir in vault_dirs {
            let sub = Self::read_single_vault_index(&vault_dir);
            for entry in sub.entries {
                if seen_ids.insert(entry.id.clone()) {
                    merged.push(entry);
                }
            }
        }

        let total_size_bytes: u64 = merged.iter().map(|e| e.size_bytes).sum();
        QuarantineIndex {
            entries: merged,
            total_size_bytes,
            human_total_size: format_bytes(total_size_bytes),
        }
    }

    fn save_index_with_context(
        index: &QuarantineIndex,
        registry_path: &Path,
        appdata_vault: &Path,
        drives: &[DriveSnapshot],
    ) -> io::Result<()> {
        let _guard = index_lock().lock().unwrap_or_else(|e| e.into_inner());
        let mut by_vault: HashMap<String, (PathBuf, Vec<QuarantineEntry>)> = HashMap::new();

        for entry in &index.entries {
            let q_path = Path::new(&entry.quarantine_path);
            let vault_dir = q_path
                .parent()
                .filter(|p| !p.as_os_str().is_empty())
                .map(Path::to_path_buf)
                .unwrap_or_else(|| appdata_vault.to_path_buf());
            let key = Self::normalize_path_key(&vault_dir);
            by_vault
                .entry(key)
                .or_insert_with(|| (vault_dir, Vec::new()))
                .1
                .push(entry.clone());
        }

        let known_vaults = Self::discover_vault_dirs_locked(registry_path, appdata_vault, drives);
        for vault_dir in known_vaults {
            let key = Self::normalize_path_key(&vault_dir);
            if !by_vault.contains_key(&key) && vault_dir.join("quarantine_index.json").exists() {
                Self::write_single_vault_index(&vault_dir, Vec::new())?;
            }
        }

        if by_vault.is_empty() {
            Self::register_vault_locked(registry_path, appdata_vault)?;
            return Self::write_single_vault_index(appdata_vault, Vec::new());
        }

        for (_, (vault_dir, entries)) in by_vault {
            Self::register_vault_locked(registry_path, &vault_dir)?;
            Self::write_single_vault_index(&vault_dir, entries)?;
        }

        Ok(())
    }

    fn quarantine_files_with_context(
        files: &[String],
        reason_map: Option<&HashMap<String, String>>,
        vault_root: Option<&str>,
        registry_path: &Path,
        appdata_vault: &Path,
        drives: &[DriveSnapshot],
    ) -> io::Result<Vec<QuarantineEntry>> {
        if files.is_empty() {
            return Ok(Vec::new());
        }

        let vault_dir = Self::resolve_target_vault(files, vault_root, drives, appdata_vault)?;
        fs::create_dir_all(&vault_dir)?;

        {
            let _guard = index_lock().lock().unwrap_or_else(|e| e.into_inner());
            Self::register_vault_locked(registry_path, &vault_dir)?;
        }

        let profiles: Vec<DriveProfile> = drives.iter().map(|d| d.profile.clone()).collect();
        let gate = DriveConcurrencyGate::from_profiles(&profiles);
        let reserved_dests: Mutex<HashSet<String>> = Mutex::new(HashSet::new());

        let moved_entries: Vec<QuarantineEntry> = files
            .par_iter()
            .filter_map(|file_path_str| {
                let src = Path::new(file_path_str);
                let meta = fs::symlink_metadata(src).ok()?;
                if fs_utils::is_reparse_point(src) {
                    return None;
                }

                let is_dir = meta.is_dir();
                let size = if is_dir {
                    fs_utils::dir_size_bytes_with_gate(src, &gate)
                } else {
                    meta.len()
                };

                let hash = if !is_dir {
                    let _permit = gate.acquire(src);
                    Scanner::compute_file_hash(src).ok()
                } else {
                    None
                };

                let filename = src
                    .file_name()
                    .unwrap_or_default()
                    .to_string_lossy()
                    .to_string();

                let seq = QUARANTINE_SEQ.fetch_add(1, Ordering::Relaxed);
                let id = format!(
                    "quar_{}_{}_{}",
                    Utc::now().timestamp_millis(),
                    seq,
                    blake3::hash(file_path_str.as_bytes()).to_hex()
                );

                let desired = vault_dir.join(format!("{}_{}", id, filename));
                let dest_path = Self::reserve_collision_target(&desired, &reserved_dests);

                let _permits = Self::acquire_move_permits(&gate, src, &dest_path);
                if fs_utils::move_path_safely(src, &dest_path).is_err() {
                    return None;
                }

                let reason_str = Self::lookup_reason(reason_map, file_path_str)
                    .unwrap_or_else(|| "Dipilih pengguna".to_string());

                Some(QuarantineEntry {
                    id,
                    original_path: file_path_str.clone(),
                    quarantine_path: dest_path.to_string_lossy().to_string(),
                    filename,
                    size_bytes: size,
                    human_size: format_bytes(size),
                    quarantined_at: Utc::now().to_rfc3339(),
                    reason: reason_str,
                    hash,
                })
            })
            .collect();

        if !moved_entries.is_empty() {
            let _guard = index_lock().lock().unwrap_or_else(|e| e.into_inner());
            let mut existing = Self::read_single_vault_index(&vault_dir);
            let mut existing_ids: HashSet<String> =
                existing.entries.iter().map(|e| e.id.clone()).collect();
            for entry in &moved_entries {
                if existing_ids.insert(entry.id.clone()) {
                    existing.entries.push(entry.clone());
                }
            }
            Self::write_single_vault_index(&vault_dir, existing.entries)?;
        }

        Ok(moved_entries)
    }

    fn restore_files_with_context(
        entry_ids: &[String],
        registry_path: &Path,
        appdata_vault: &Path,
        drives: &[DriveSnapshot],
    ) -> io::Result<usize> {
        if entry_ids.is_empty() {
            return Ok(0);
        }
        let target_ids: HashSet<&str> = entry_ids.iter().map(String::as_str).collect();

        let matched: Vec<(PathBuf, QuarantineEntry)> = {
            let _guard = index_lock().lock().unwrap_or_else(|e| e.into_inner());
            let vault_dirs = Self::discover_vault_dirs_locked(registry_path, appdata_vault, drives);
            let mut list = Vec::new();
            for vault_dir in vault_dirs {
                let sub = Self::read_single_vault_index(&vault_dir);
                for entry in sub.entries {
                    if target_ids.contains(entry.id.as_str()) {
                        list.push((vault_dir.clone(), entry));
                    }
                }
            }
            list
        };

        if matched.is_empty() {
            return Ok(0);
        }

        let profiles: Vec<DriveProfile> = drives.iter().map(|d| d.profile.clone()).collect();
        let gate = DriveConcurrencyGate::from_profiles(&profiles);
        let reserved_dests: Mutex<HashSet<String>> = Mutex::new(HashSet::new());

        enum RestoreOutcome {
            Restored(PathBuf, String),
            Missing(PathBuf, String),
            Failed,
        }

        let outcomes: Vec<RestoreOutcome> = matched
            .into_par_iter()
            .map(|(vault_dir, entry)| {
                let q_path = Path::new(&entry.quarantine_path);
                if fs::symlink_metadata(q_path).is_err() {
                    return RestoreOutcome::Missing(vault_dir, entry.id);
                }
                if fs_utils::is_reparse_point(q_path) {
                    return RestoreOutcome::Failed;
                }

                let orig_path = Path::new(&entry.original_path);
                if let Some(parent) = orig_path.parent() {
                    if fs::create_dir_all(parent).is_err() {
                        return RestoreOutcome::Failed;
                    }
                }

                let dest_path = Self::reserve_collision_target(orig_path, &reserved_dests);
                let _permits = Self::acquire_move_permits(&gate, q_path, &dest_path);
                if fs_utils::move_path_safely(q_path, &dest_path).is_ok() {
                    RestoreOutcome::Restored(vault_dir, entry.id)
                } else {
                    RestoreOutcome::Failed
                }
            })
            .collect();

        let mut restored_count = 0usize;
        let mut remove_by_vault: HashMap<String, (PathBuf, HashSet<String>)> = HashMap::new();

        for outcome in outcomes {
            match outcome {
                RestoreOutcome::Restored(vault_dir, id) => {
                    restored_count += 1;
                    let key = Self::normalize_path_key(&vault_dir);
                    remove_by_vault
                        .entry(key)
                        .or_insert_with(|| (vault_dir, HashSet::new()))
                        .1
                        .insert(id);
                }
                RestoreOutcome::Missing(vault_dir, id) => {
                    let key = Self::normalize_path_key(&vault_dir);
                    remove_by_vault
                        .entry(key)
                        .or_insert_with(|| (vault_dir, HashSet::new()))
                        .1
                        .insert(id);
                }
                RestoreOutcome::Failed => {}
            }
        }

        if !remove_by_vault.is_empty() {
            let _guard = index_lock().lock().unwrap_or_else(|e| e.into_inner());
            for (_, (vault_dir, remove_ids)) in remove_by_vault {
                let sub = Self::read_single_vault_index(&vault_dir);
                let remaining: Vec<QuarantineEntry> = sub
                    .entries
                    .into_iter()
                    .filter(|e| !remove_ids.contains(&e.id))
                    .collect();
                Self::write_single_vault_index(&vault_dir, remaining)?;
            }
        }

        Ok(restored_count)
    }

    fn purge_files_with_context(
        entry_ids: &[String],
        registry_path: &Path,
        appdata_vault: &Path,
        drives: &[DriveSnapshot],
    ) -> io::Result<usize> {
        if entry_ids.is_empty() {
            return Ok(0);
        }
        let target_ids: HashSet<&str> = entry_ids.iter().map(String::as_str).collect();

        let matched: Vec<(PathBuf, QuarantineEntry)> = {
            let _guard = index_lock().lock().unwrap_or_else(|e| e.into_inner());
            let vault_dirs = Self::discover_vault_dirs_locked(registry_path, appdata_vault, drives);
            let mut list = Vec::new();
            for vault_dir in vault_dirs {
                let sub = Self::read_single_vault_index(&vault_dir);
                for entry in sub.entries {
                    if target_ids.contains(entry.id.as_str()) {
                        list.push((vault_dir.clone(), entry));
                    }
                }
            }
            list
        };

        if matched.is_empty() {
            return Ok(0);
        }

        let profiles: Vec<DriveProfile> = drives.iter().map(|d| d.profile.clone()).collect();
        let gate = DriveConcurrencyGate::from_profiles(&profiles);

        enum PurgeOutcome {
            Purged(PathBuf, String),
            Missing(PathBuf, String),
            StillExists,
        }

        let outcomes: Vec<PurgeOutcome> = matched
            .into_par_iter()
            .map(|(vault_dir, entry)| {
                let q_path = Path::new(&entry.quarantine_path);
                if fs::symlink_metadata(q_path).is_err() {
                    return PurgeOutcome::Missing(vault_dir, entry.id);
                }
                if fs_utils::is_reparse_point(q_path) {
                    return PurgeOutcome::StillExists;
                }

                let _permit = gate.acquire(q_path);
                let (ok, _) = fs_utils::delete_path_best_effort(q_path);
                if ok && !q_path.exists() {
                    PurgeOutcome::Purged(vault_dir, entry.id)
                } else {
                    PurgeOutcome::StillExists
                }
            })
            .collect();

        let mut purged_count = 0usize;
        let mut remove_by_vault: HashMap<String, (PathBuf, HashSet<String>)> = HashMap::new();

        for outcome in outcomes {
            match outcome {
                PurgeOutcome::Purged(vault_dir, id) => {
                    purged_count += 1;
                    let key = Self::normalize_path_key(&vault_dir);
                    remove_by_vault
                        .entry(key)
                        .or_insert_with(|| (vault_dir, HashSet::new()))
                        .1
                        .insert(id);
                }
                PurgeOutcome::Missing(vault_dir, id) => {
                    let key = Self::normalize_path_key(&vault_dir);
                    remove_by_vault
                        .entry(key)
                        .or_insert_with(|| (vault_dir, HashSet::new()))
                        .1
                        .insert(id);
                }
                PurgeOutcome::StillExists => {}
            }
        }

        if !remove_by_vault.is_empty() {
            let _guard = index_lock().lock().unwrap_or_else(|e| e.into_inner());
            for (_, (vault_dir, remove_ids)) in remove_by_vault {
                let sub = Self::read_single_vault_index(&vault_dir);
                let remaining: Vec<QuarantineEntry> = sub
                    .entries
                    .into_iter()
                    .filter(|e| !remove_ids.contains(&e.id))
                    .collect();
                Self::write_single_vault_index(&vault_dir, remaining)?;
            }
        }

        Ok(purged_count)
    }

    fn lookup_reason(reason_map: Option<&HashMap<String, String>>, path_str: &str) -> Option<String> {
        let map = reason_map?;
        if let Some(exact) = map.get(path_str) {
            return Some(exact.clone());
        }
        let target_lower = path_str.to_lowercase();
        map.iter()
            .find(|(k, _)| k.to_lowercase() == target_lower)
            .map(|(_, v)| v.clone())
    }

    fn reserve_collision_target(target: &Path, reserved: &Mutex<HashSet<String>>) -> PathBuf {
        let mut guard = reserved.lock().unwrap_or_else(|e| e.into_inner());
        let initial = fs_utils::resolve_collision(target);
        let initial_key = initial.to_string_lossy().to_lowercase();
        if !initial.exists() && guard.insert(initial_key) {
            return initial;
        }

        let stem = target
            .file_stem()
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_default();
        let ext = target
            .extension()
            .map(|e| format!(".{}", e.to_string_lossy()))
            .unwrap_or_default();
        let parent = target.parent().unwrap_or_else(|| Path::new("."));

        let mut counter = 1usize;
        loop {
            let candidate = parent.join(format!("{}_{}{}", stem, counter, ext));
            let key = candidate.to_string_lossy().to_lowercase();
            if !candidate.exists() && guard.insert(key) {
                return candidate;
            }
            counter += 1;
        }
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
}

#[cfg(test)]
mod tests {
    use super::*;
    use sysinfo::DiskKind;

    fn snap(
        mount: &str,
        kind: DiskKind,
        is_removable: bool,
        is_read_only: bool,
        available_bytes: u64,
    ) -> DriveSnapshot {
        DriveSnapshot {
            profile: fs_utils::classify_drive_profile(
                mount.to_string(),
                kind,
                is_removable,
                "NTFS".to_string(),
                is_read_only,
            ),
            available_bytes,
        }
    }

    #[test]
    fn test_delete_directory_best_effort() {
        let base = std::env::temp_dir().join(format!("rapih_del_dir_{}", std::process::id()));
        let sub = base.join("cache_sub");
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&sub).unwrap();
        fs::write(sub.join("a.bin"), vec![1u8; 1024]).unwrap();
        fs::write(base.join("b.bin"), vec![2u8; 2048]).unwrap();

        let missing = base.join("does_not_exist.bin");
        let res = QuarantineManager::delete_files_directly(&[
            base.to_string_lossy().to_string(),
            missing.to_string_lossy().to_string(),
        ]);
        assert_eq!(res.deleted_count, 1);
        assert_eq!(res.skipped_count, 1);
        assert_eq!(res.freed_bytes, 3072);
        assert_eq!(res.errors.len(), 1);
        assert!(!base.exists());
    }

    #[test]
    fn test_vault_discovery_skips_usb_and_recommends_off_drive() {
        let appdata = PathBuf::from(r"C:\Users\Tester\AppData\Local\RapihEuy\Quarantine");

        // Scenario 1: D: is removable USB, E: is fixed internal HDD
        let drives = vec![
            snap(r"C:\", DiskKind::SSD, false, false, 100 * 1024 * 1024 * 1024),
            snap(r"D:\", DiskKind::Unknown(0), true, false, 64 * 1024 * 1024 * 1024),
            snap(r"E:\", DiskKind::HDD, false, false, 500 * 1024 * 1024 * 1024),
        ];

        let vaults = QuarantineManager::list_vaults_with_context(
            &[r"C:\Temp\junk.tmp".to_string()],
            &drives,
            &appdata,
        );

        assert!(!vaults.iter().any(|v| v.mount_point.eq_ignore_ascii_case(r"D:\")));
        let rec = vaults.iter().find(|v| v.recommended).unwrap();
        assert_eq!(rec.mount_point, r"E:\");
        assert!(rec.frees_source_space);
        assert!(!rec.is_removable);

        // Scenario 2: Only C: fixed and D: removable USB -> AppData vault must be recommended
        let usb_only_d = vec![
            snap(r"C:\", DiskKind::SSD, false, false, 100 * 1024 * 1024 * 1024),
            snap(r"D:\", DiskKind::Unknown(0), true, false, 64 * 1024 * 1024 * 1024),
        ];
        let vaults_c_only = QuarantineManager::list_vaults_with_context(
            &[r"C:\Temp\junk.tmp".to_string()],
            &usb_only_d,
            &appdata,
        );
        assert_eq!(vaults_c_only.len(), 1);
        assert_eq!(vaults_c_only[0].id, "vault_appdata");
        assert!(vaults_c_only[0].recommended);

        // Scenario 3: Cleaning removable USB D:\ offers fast local vault on D: without recommending USB
        let vaults_cleaning_usb = QuarantineManager::list_vaults_with_context(
            &[r"D:\Camera\old.tmp".to_string()],
            &usb_only_d,
            &appdata,
        );
        let usb_local = vaults_cleaning_usb
            .iter()
            .find(|v| v.mount_point.eq_ignore_ascii_case(r"D:\"))
            .unwrap();
        assert!(usb_local.is_removable);
        assert!(!usb_local.frees_source_space);
        assert!(!usb_local.recommended);

        let appdata_opt = vaults_cleaning_usb
            .iter()
            .find(|v| v.id == "vault_appdata")
            .unwrap();
        assert!(appdata_opt.frees_source_space);
        assert!(appdata_opt.recommended);
    }

    #[cfg(windows)]
    #[test]
    fn test_reparse_point_skipped_and_cross_vault_restore_purge() {
        use std::process::Command;

        let base = std::env::temp_dir().join(format!("rapih_quar_v2_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let src_dir = base.join("sources");
        let real_target = base.join("real_target");
        let junction = src_dir.join("linked_app");
        let vault_a = base.join("vault_a");
        let vault_b = base.join("vault_b");
        let appdata_fallback = base.join("appdata_vault");
        let registry_path = base.join("vault_registry.json");

        fs::create_dir_all(&src_dir).unwrap();
        fs::create_dir_all(&real_target).unwrap();
        fs::write(real_target.join("keep.txt"), b"must-not-touch").unwrap();

        let mk = Command::new("cmd")
            .args([
                "/C",
                "mklink",
                "/J",
                &junction.to_string_lossy(),
                &real_target.to_string_lossy(),
            ])
            .status()
            .unwrap();
        assert!(mk.success());
        assert!(fs_utils::is_reparse_point(&junction));

        let file_a = src_dir.join("temp_a.log");
        let file_b = src_dir.join("temp_b.log");
        fs::write(&file_a, b"log-a-content").unwrap();
        fs::write(&file_b, b"log-b-content").unwrap();

        let drives = vec![snap(
            r"C:\",
            DiskKind::SSD,
            false,
            false,
            120 * 1024 * 1024 * 1024,
        )];

        let mut reasons = HashMap::new();
        reasons.insert(
            file_a.to_string_lossy().to_string(),
            "Log lama vault A".to_string(),
        );

        let entries_a = QuarantineManager::quarantine_files_with_context(
            &[
                file_a.to_string_lossy().to_string(),
                junction.to_string_lossy().to_string(),
            ],
            Some(&reasons),
            Some(&vault_a.to_string_lossy()),
            &registry_path,
            &appdata_fallback,
            &drives,
        )
        .unwrap();

        assert_eq!(entries_a.len(), 1);
        assert_eq!(entries_a[0].reason, "Log lama vault A");
        assert!(fs_utils::is_reparse_point(&junction));
        assert!(real_target.join("keep.txt").exists());
        assert!(!file_a.exists());

        let entries_b = QuarantineManager::quarantine_files_with_context(
            &[file_b.to_string_lossy().to_string()],
            None,
            Some(&vault_b.to_string_lossy()),
            &registry_path,
            &appdata_fallback,
            &drives,
        )
        .unwrap();
        assert_eq!(entries_b.len(), 1);

        // Cross-vault load_index sees entries from BOTH vault A and vault B
        let loaded = QuarantineManager::load_index_with_context(
            &registry_path,
            &appdata_fallback,
            &drives,
        );
        assert_eq!(loaded.entries.len(), 2);

        // Restore entry A from vault A
        let restored = QuarantineManager::restore_files_with_context(
            &[entries_a[0].id.clone()],
            &registry_path,
            &appdata_fallback,
            &drives,
        )
        .unwrap();
        assert_eq!(restored, 1);
        assert_eq!(fs::read(&file_a).unwrap(), b"log-a-content");

        // Purge entry B from vault B
        let purged = QuarantineManager::purge_files_with_context(
            &[entries_b[0].id.clone()],
            &registry_path,
            &appdata_fallback,
            &drives,
        )
        .unwrap();
        assert_eq!(purged, 1);

        let after = QuarantineManager::load_index_with_context(
            &registry_path,
            &appdata_fallback,
            &drives,
        );
        assert!(after.entries.is_empty());

        // Verify save_index_with_context persists and load_index_with_context reads it back
        let manual_entry = QuarantineEntry {
            id: "quar_manual_1".to_string(),
            original_path: src_dir.join("manual.txt").to_string_lossy().to_string(),
            quarantine_path: vault_a.join("quar_manual_1_manual.txt").to_string_lossy().to_string(),
            filename: "manual.txt".to_string(),
            size_bytes: 42,
            human_size: "42 B".to_string(),
            quarantined_at: "2026-12-28T00:00:00Z".to_string(),
            reason: "Manual test".to_string(),
            hash: None,
        };
        let manual_index = QuarantineIndex {
            entries: vec![manual_entry],
            total_size_bytes: 42,
            human_total_size: "42 B".to_string(),
        };
        QuarantineManager::save_index_with_context(
            &manual_index,
            &registry_path,
            &appdata_fallback,
            &drives,
        )
        .unwrap();
        let reloaded = QuarantineManager::load_index_with_context(
            &registry_path,
            &appdata_fallback,
            &drives,
        );
        assert_eq!(reloaded.entries.len(), 1);
        assert_eq!(reloaded.entries[0].id, "quar_manual_1");

        // Reject read-only vault_root explicitly
        let ro_drives = vec![
            snap(r"C:\", DiskKind::SSD, false, false, 120 * 1024 * 1024 * 1024),
            snap(r"R:\", DiskKind::HDD, false, true, 120 * 1024 * 1024 * 1024),
        ];
        let ro_err = QuarantineManager::resolve_target_vault(
            &[r"C:\Temp\a.tmp".to_string()],
            Some(r"R:\.rapih_quarantine"),
            &ro_drives,
            &appdata_fallback,
        );
        assert!(ro_err.is_err());

        let _ = Command::new("cmd")
            .args(["/C", "rmdir", &junction.to_string_lossy()])
            .status();
        let _ = fs::remove_dir_all(&base);
    }
}
