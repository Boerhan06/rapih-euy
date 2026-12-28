use rayon::prelude::*;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};
use sysinfo::{DiskKind, Disks};
use walkdir::WalkDir;

#[cfg(windows)]
use std::os::windows::fs::MetadataExt;

static ATOMIC_WRITE_SEQ: AtomicU64 = AtomicU64::new(1);
static CACHED_PROFILES: Mutex<Option<(Instant, Vec<DriveProfile>)>> = Mutex::new(None);
const PROFILE_CACHE_TTL: Duration = Duration::from_secs(5);

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DriveProfile {
    pub mount_point: String,
    pub kind: String,               // "SSD" | "HDD" | "Unknown"
    pub is_removable: bool,
    pub file_system: String,
    pub is_read_only: bool,
    pub recommended_workers: usize, // USB removable=1, HDD=2, SSD=clamp(cpus, 4..=8), Unknown=2
    pub drive_badge: String,        // "USB Flash" | "HDD Eksternal" | "SSD Internal" | "HDD Internal" | "Drive"
}

impl DriveProfile {
    pub fn fallback() -> Self {
        Self {
            mount_point: String::new(),
            kind: "Unknown".to_string(),
            is_removable: false,
            file_system: String::new(),
            is_read_only: false,
            recommended_workers: 2,
            drive_badge: "Drive".to_string(),
        }
    }
}

pub fn classify_drive_profile(
    mount_point: String,
    disk_kind: DiskKind,
    is_removable: bool,
    file_system: String,
    is_read_only: bool,
) -> DriveProfile {
    let cpus = std::thread::available_parallelism()
        .map(|n| n.get())
        .unwrap_or(6);

    let kind = match disk_kind {
        DiskKind::SSD => "SSD",
        DiskKind::HDD => "HDD",
        DiskKind::Unknown(_) => "Unknown",
    }
    .to_string();

    let recommended_workers = if is_removable {
        1
    } else {
        match disk_kind {
            DiskKind::SSD => cpus.clamp(4, 8),
            DiskKind::HDD => 2,
            DiskKind::Unknown(_) => 2,
        }
    };

    let drive_badge = if is_removable {
        if disk_kind == DiskKind::HDD {
            "HDD Eksternal"
        } else {
            "USB Flash"
        }
    } else {
        match disk_kind {
            DiskKind::SSD => "SSD Internal",
            DiskKind::HDD => "HDD Internal",
            DiskKind::Unknown(_) => "Drive",
        }
    }
    .to_string();

    DriveProfile {
        mount_point,
        kind,
        is_removable,
        file_system,
        is_read_only,
        recommended_workers,
        drive_badge,
    }
}

pub fn detect_drive_profiles() -> Vec<DriveProfile> {
    let disks = Disks::new_with_refreshed_list();
    let mut profiles = Vec::new();
    for disk in disks.iter() {
        let mount_point = disk.mount_point().to_string_lossy().to_string();
        let file_system = disk.file_system().to_string_lossy().to_string();
        profiles.push(classify_drive_profile(
            mount_point,
            disk.kind(),
            disk.is_removable(),
            file_system,
            disk.is_read_only(),
        ));
    }
    profiles
}

fn detect_drive_profiles_cached() -> Vec<DriveProfile> {
    let mut guard = CACHED_PROFILES.lock().unwrap_or_else(|e| e.into_inner());
    if let Some((captured_at, cached)) = guard.as_ref() {
        if captured_at.elapsed() < PROFILE_CACHE_TTL {
            return cached.clone();
        }
    }
    let fresh = detect_drive_profiles();
    *guard = Some((Instant::now(), fresh.clone()));
    fresh
}

pub fn profile_for_path(path: &Path, profiles: &[DriveProfile]) -> DriveProfile {
    let path_norm = resolve_abs_norm_string(path);
    let mut best_len = 0usize;
    let mut best_profile: Option<&DriveProfile> = None;

    for profile in profiles {
        let mount_norm = normalize_path_str(&profile.mount_point);
        if let Some(match_len) = mount_matches_prefix(&path_norm, &mount_norm) {
            if match_len >= best_len {
                best_len = match_len;
                best_profile = Some(profile);
            }
        }
    }

    best_profile.cloned().unwrap_or_else(DriveProfile::fallback)
}

fn normalize_path_str(raw: &str) -> String {
    raw.trim()
        .trim_start_matches(r"\\?\")
        .replace('/', "\\")
        .to_lowercase()
}

fn resolve_abs_norm_string(path: &Path) -> String {
    let raw = path.to_string_lossy();
    let mut norm = normalize_path_str(&raw);
    if norm.len() == 2 && norm.as_bytes()[1] == b':' {
        norm.push('\\');
    }
    #[cfg(windows)]
    {
        let is_drive_abs = norm.len() >= 3
            && norm.as_bytes()[0].is_ascii_alphabetic()
            && norm.as_bytes()[1] == b':'
            && norm.as_bytes()[2] == b'\\';
        let is_unc = norm.starts_with(r"\\");
        if !is_drive_abs && !is_unc {
            if let Ok(cwd) = std::env::current_dir() {
                return normalize_path_str(&cwd.join(path).to_string_lossy());
            }
        }
    }
    norm
}

fn mount_matches_prefix(path_norm: &str, mount_norm: &str) -> Option<usize> {
    if mount_norm.is_empty() {
        return None;
    }
    #[cfg(not(windows))]
    if mount_norm == "/" && path_norm.starts_with('/') {
        return Some(1);
    }
    let mount_trim = mount_norm.trim_end_matches('\\');
    if mount_trim.is_empty() {
        return None;
    }
    let path_trim = path_norm.trim_end_matches('\\');
    if path_trim == mount_trim {
        return Some(mount_trim.len());
    }
    let with_slash = format!("{}\\", mount_trim);
    if path_norm.starts_with(&with_slash) {
        return Some(mount_trim.len());
    }
    None
}

#[derive(Debug)]
struct Semaphore {
    state: Mutex<(usize, usize)>,
    cvar: Condvar,
}

impl Semaphore {
    fn new(max_concurrent: usize) -> Self {
        Self {
            state: Mutex::new((0, max_concurrent.max(1))),
            cvar: Condvar::new(),
        }
    }

    fn acquire(&self) {
        let mut guard = self.state.lock().unwrap_or_else(|e| e.into_inner());
        while guard.0 >= guard.1 {
            guard = self.cvar.wait(guard).unwrap_or_else(|e| e.into_inner());
        }
        guard.0 += 1;
    }

    fn release(&self) {
        let mut guard = self.state.lock().unwrap_or_else(|e| e.into_inner());
        guard.0 = guard.0.saturating_sub(1);
        self.cvar.notify_one();
    }

    fn max_concurrent(&self) -> usize {
        self.state.lock().unwrap_or_else(|e| e.into_inner()).1
    }
}

pub struct DrivePermit {
    sem: Arc<Semaphore>,
}

impl Drop for DrivePermit {
    fn drop(&mut self) {
        self.sem.release();
    }
}

/// Per-drive concurrency limiter so SSDs run 4..=8 workers while HDD/USB stay throttled to 1..=2.
/// Invariant: callers MUST NOT invoke `rayon` or `acquire` re-entrantly while holding a `DrivePermit`.
pub struct DriveConcurrencyGate {
    profiles: Vec<DriveProfile>,
    entries: Vec<(String, Arc<Semaphore>)>,
    fallback: Arc<Semaphore>,
}

impl DriveConcurrencyGate {
    pub fn new(profiles: Vec<DriveProfile>) -> Self {
        let mut entries: Vec<(String, Arc<Semaphore>)> = profiles
            .iter()
            .map(|p| {
                let norm = normalize_path_str(&p.mount_point);
                (norm, Arc::new(Semaphore::new(p.recommended_workers)))
            })
            .collect();
        // Longest mount prefix checked first
        entries.sort_by(|a, b| b.0.len().cmp(&a.0.len()));

        Self {
            profiles,
            entries,
            fallback: Arc::new(Semaphore::new(2)),
        }
    }

    pub fn from_profiles(profiles: &[DriveProfile]) -> Self {
        Self::new(profiles.to_vec())
    }

    #[allow(dead_code)]
    pub fn detect() -> Self {
        Self::new(detect_drive_profiles())
    }

    #[allow(dead_code)]
    pub fn profiles(&self) -> &[DriveProfile] {
        &self.profiles
    }

    fn semaphore_for(&self, path: &Path) -> Arc<Semaphore> {
        let path_norm = resolve_abs_norm_string(path);
        let mut best_len = 0usize;
        let mut best: Option<&Arc<Semaphore>> = None;

        for (mount_norm, sem) in &self.entries {
            if let Some(match_len) = mount_matches_prefix(&path_norm, mount_norm) {
                if match_len >= best_len {
                    best_len = match_len;
                    best = Some(sem);
                }
            }
        }

        best.cloned().unwrap_or_else(|| Arc::clone(&self.fallback))
    }

    pub fn acquire(&self, path: &Path) -> DrivePermit {
        let sem = self.semaphore_for(path);
        sem.acquire();
        DrivePermit { sem }
    }

    pub fn max_workers_for(&self, path: &Path) -> usize {
        self.semaphore_for(path).max_concurrent()
    }
}

pub fn is_reparse_point(path: &Path) -> bool {
    #[cfg(windows)]
    {
        if let Ok(meta) = fs::symlink_metadata(path) {
            const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x0400;
            return (meta.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT) != 0;
        }
        false
    }
    #[cfg(not(windows))]
    {
        fs::symlink_metadata(path)
            .map(|m| m.file_type().is_symlink())
            .unwrap_or(false)
    }
}

fn dir_size_bytes_seq(path: &Path) -> u64 {
    let meta = match fs::symlink_metadata(path) {
        Ok(m) => m,
        Err(_) => return 0,
    };
    if is_reparse_point(path) {
        return 0;
    }
    if meta.is_file() {
        return meta.len();
    }

    let mut total = 0u64;
    for entry in WalkDir::new(path)
        .follow_links(false)
        .into_iter()
        .filter_entry(|e| !is_reparse_point(e.path()))
        .filter_map(Result::ok)
    {
        if entry.file_type().is_file() {
            if let Ok(m) = entry.metadata() {
                total = total.saturating_add(m.len());
            }
        }
    }
    total
}

fn collect_parallel_work_units(dir: &Path) -> (u64, Vec<PathBuf>) {
    let mut direct_bytes = 0u64;
    let mut current_dirs = vec![dir.to_path_buf()];

    for depth in 0..2 {
        let mut next_dirs = Vec::new();
        for d in &current_dirs {
            if is_reparse_point(d) {
                continue;
            }
            if let Ok(entries) = fs::read_dir(d) {
                for entry in entries.filter_map(Result::ok) {
                    let p = entry.path();
                    if is_reparse_point(&p) {
                        continue;
                    }
                    let Ok(ft) = entry.file_type() else {
                        continue;
                    };
                    if ft.is_file() {
                        if let Ok(m) = entry.metadata() {
                            direct_bytes = direct_bytes.saturating_add(m.len());
                        }
                    } else if ft.is_dir() {
                        next_dirs.push(p);
                    }
                }
            }
        }

        if next_dirs.len() >= 2 || depth == 1 || next_dirs.is_empty() {
            return (direct_bytes, next_dirs);
        }
        current_dirs = next_dirs;
    }

    (direct_bytes, Vec::new())
}

pub fn dir_size_bytes_with_gate(path: &Path, gate: &DriveConcurrencyGate) -> u64 {
    let meta = match fs::symlink_metadata(path) {
        Ok(m) => m,
        Err(_) => return 0,
    };
    if is_reparse_point(path) {
        return 0;
    }
    if meta.is_file() {
        return meta.len();
    }

    let workers = gate.max_workers_for(path);
    if workers <= 1 {
        let _permit = gate.acquire(path);
        return dir_size_bytes_seq(path);
    }

    let (direct_bytes, work_subdirs) = {
        let _permit = gate.acquire(path);
        collect_parallel_work_units(path)
    };
    if work_subdirs.is_empty() {
        return direct_bytes;
    }

    let sub_total: u64 = work_subdirs
        .par_iter()
        .map(|sub| {
            let _permit = gate.acquire(sub);
            dir_size_bytes_seq(sub)
        })
        .sum();

    direct_bytes.saturating_add(sub_total)
}

pub fn dir_size_bytes_with_workers(path: &Path, workers: usize) -> u64 {
    let meta = match fs::symlink_metadata(path) {
        Ok(m) => m,
        Err(_) => return 0,
    };
    if is_reparse_point(path) {
        return 0;
    }
    if meta.is_file() {
        return meta.len();
    }
    if workers <= 1 {
        return dir_size_bytes_seq(path);
    }

    let (direct_bytes, work_subdirs) = collect_parallel_work_units(path);
    if work_subdirs.is_empty() {
        return direct_bytes;
    }
    if work_subdirs.len() == 1 {
        return direct_bytes.saturating_add(dir_size_bytes_seq(&work_subdirs[0]));
    }

    let sem = Semaphore::new(workers);
    let sub_total: u64 = work_subdirs
        .par_iter()
        .map(|sub| {
            sem.acquire();
            let sz = dir_size_bytes_seq(sub);
            sem.release();
            sz
        })
        .sum();

    direct_bytes.saturating_add(sub_total)
}

pub fn dir_size_bytes(path: &Path) -> u64 {
    if is_reparse_point(path) {
        return 0;
    }
    let profiles = detect_drive_profiles_cached();
    let profile = profile_for_path(path, &profiles);
    dir_size_bytes_with_workers(path, profile.recommended_workers)
}

pub fn copy_dir_recursive(src: &Path, dest: &Path) -> io::Result<()> {
    if is_reparse_point(src) {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "Sumber adalah reparse point / junction dan tidak dapat disalin secara rekursif",
        ));
    }
    fs::create_dir_all(dest)?;
    for entry in fs::read_dir(src)? {
        let entry = entry?;
        let path = entry.path();
        let target = dest.join(entry.file_name());
        if is_reparse_point(&path) {
            continue;
        }
        let ft = entry.file_type()?;
        if ft.is_dir() {
            copy_dir_recursive(&path, &target)?;
        } else if ft.is_file() {
            fs::copy(&path, &target)?;
        }
    }
    Ok(())
}

pub fn move_file_safely(src: &Path, dest: &Path) -> io::Result<()> {
    if is_reparse_point(src) {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "Sumber adalah reparse point dan tidak dapat dipindahkan sebagai file biasa",
        ));
    }
    if fs::rename(src, dest).is_ok() {
        return Ok(());
    }
    let expected_len = fs::symlink_metadata(src)?.len();
    fs::copy(src, dest)?;
    let copied_len = fs::symlink_metadata(dest)?.len();
    if copied_len != expected_len {
        let _ = fs::remove_file(dest);
        return Err(io::Error::new(
            io::ErrorKind::Other,
            "Ukuran hasil salinan tidak cocok",
        ));
    }
    if let Err(e) = fs::remove_file(src) {
        let _ = fs::remove_file(dest);
        return Err(e);
    }
    Ok(())
}

pub fn move_dir_safely(src: &Path, dest: &Path) -> io::Result<()> {
    if is_reparse_point(src) {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "Sumber adalah reparse point / junction",
        ));
    }
    if fs::rename(src, dest).is_ok() {
        return Ok(());
    }
    // Same-volume atomic rename verifies no open file handles lock `src` before copying.
    let name = src.file_name().unwrap_or_default().to_string_lossy();
    let probe = resolve_collision(&src.with_file_name(format!("{}.rapih_moving", name)));
    fs::rename(src, &probe)?;
    if let Err(e) = copy_dir_recursive(&probe, dest) {
        let _ = fs::remove_dir_all(dest);
        let _ = fs::rename(&probe, src);
        return Err(e);
    }
    if let Err(e) = fs::remove_dir_all(&probe) {
        let _ = fs::remove_dir_all(dest);
        let _ = fs::rename(&probe, src);
        return Err(e);
    }
    Ok(())
}

pub fn move_path_safely(src: &Path, dest: &Path) -> io::Result<()> {
    if is_reparse_point(src) {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "Sumber adalah reparse point / junction",
        ));
    }
    if src.is_dir() {
        move_dir_safely(src, dest)
    } else {
        move_file_safely(src, dest)
    }
}

/// Deletes a file or directory. For directories, deletes unlocked files in parallel
/// and returns (true if completely removed or any files freed, bytes freed).
/// Never deletes or traverses into reparse points / NTFS junctions.
pub fn delete_path_best_effort(target: &Path) -> (bool, u64) {
    use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

    let meta = match fs::symlink_metadata(target) {
        Ok(m) => m,
        Err(_) => return (false, 0),
    };
    if is_reparse_point(target) {
        return (false, 0);
    }
    if !meta.is_dir() {
        let size = meta.len();
        return if fs::remove_file(target).is_ok() {
            (true, size)
        } else {
            (false, 0)
        };
    }

    // Collect all non-reparse files and subdirectories once, then delete files in parallel.
    let mut files: Vec<(PathBuf, u64)> = Vec::new();
    let mut dirs: Vec<(usize, PathBuf)> = Vec::new();

    for entry in WalkDir::new(target)
        .follow_links(false)
        .into_iter()
        .filter_entry(|e| !is_reparse_point(e.path()))
        .filter_map(Result::ok)
    {
        let p = entry.path();
        if p == target {
            continue;
        }
        let Ok(child_meta) = fs::symlink_metadata(p) else {
            continue;
        };
        if is_reparse_point(p) {
            continue;
        }
        if child_meta.is_dir() {
            dirs.push((entry.depth(), p.to_path_buf()));
        } else {
            files.push((p.to_path_buf(), child_meta.len()));
        }
    }

    let freed = AtomicU64::new(0);
    let any_deleted = AtomicBool::new(false);

    if files.len() >= 16 {
        files.par_iter().for_each(|(p, fsize)| {
            if fs::remove_file(p).is_ok() {
                freed.fetch_add(*fsize, Ordering::Relaxed);
                any_deleted.store(true, Ordering::Relaxed);
            }
        });
    } else {
        for (p, fsize) in &files {
            if fs::remove_file(p).is_ok() {
                freed.fetch_add(*fsize, Ordering::Relaxed);
                any_deleted.store(true, Ordering::Relaxed);
            }
        }
    }

    // Remove subdirectories deepest-first
    dirs.sort_unstable_by(|a, b| b.0.cmp(&a.0));
    for (_, dir_path) in dirs {
        if fs::remove_dir(&dir_path).is_ok() {
            any_deleted.store(true, Ordering::Relaxed);
        }
    }

    if fs::remove_dir(target).is_ok() {
        any_deleted.store(true, Ordering::Relaxed);
    }

    (
        any_deleted.load(Ordering::Relaxed),
        freed.load(Ordering::Relaxed),
    )
}

pub fn resolve_collision(target: &Path) -> PathBuf {
    if !target.exists() {
        return target.to_path_buf();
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

    let mut counter = 1;
    loop {
        let candidate = parent.join(format!("{}_{}{}", stem, counter, ext));
        if !candidate.exists() {
            return candidate;
        }
        counter += 1;
    }
}

pub fn write_file_atomic(path: &Path, bytes: &[u8]) -> io::Result<()> {
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    fs::create_dir_all(parent)?;

    let file_name = path
        .file_name()
        .map(|s| s.to_string_lossy().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "file".to_string());
    let seq = ATOMIC_WRITE_SEQ.fetch_add(1, Ordering::Relaxed);
    let tmp_path = parent.join(format!(".{}.{}.{}.tmp", file_name, std::process::id(), seq));

    let write_res = (|| -> io::Result<()> {
        let mut f = fs::File::create(&tmp_path)?;
        f.write_all(bytes)?;
        f.sync_all()?;
        Ok(())
    })();

    if let Err(e) = write_res {
        let _ = fs::remove_file(&tmp_path);
        return Err(e);
    }

    if let Err(e) = fs::rename(&tmp_path, path) {
        let _ = fs::remove_file(&tmp_path);
        return Err(e);
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::AtomicUsize;

    fn mock_profile(mount: &str, kind: &str, is_removable: bool, workers: usize) -> DriveProfile {
        DriveProfile {
            mount_point: mount.to_string(),
            kind: kind.to_string(),
            is_removable,
            file_system: "NTFS".to_string(),
            is_read_only: false,
            recommended_workers: workers,
            drive_badge: "Drive".to_string(),
        }
    }

    #[test]
    fn test_profile_for_path_longest_prefix() {
        let profiles = vec![
            mock_profile(r"C:\", "SSD", false, 6),
            mock_profile(r"D:\", "HDD", false, 2),
            mock_profile(r"D:\mnt\ext\", "SSD", true, 1),
        ];

        let p1 = profile_for_path(Path::new(r"c:\users\tester\file.txt"), &profiles);
        assert_eq!(p1.mount_point, r"C:\");
        assert_eq!(p1.recommended_workers, 6);

        let p2 = profile_for_path(Path::new(r"D:\mnt\ext\photos\a.jpg"), &profiles);
        assert_eq!(p2.mount_point, r"D:\mnt\ext\");
        assert_eq!(p2.recommended_workers, 1);

        let p3 = profile_for_path(Path::new(r"D:\mnt\ext2\file.bin"), &profiles);
        assert_eq!(p3.mount_point, r"D:\");
        assert_eq!(p3.recommended_workers, 2);
    }

    #[test]
    fn test_drive_concurrency_gate_respects_worker_bounds() {
        let profiles = vec![
            mock_profile(r"Z:\", "Unknown", true, 1),
            mock_profile(r"Y:\", "HDD", false, 2),
        ];
        let gate = Arc::new(DriveConcurrencyGate::new(profiles));

        let active_z = Arc::new(AtomicUsize::new(0));
        let peak_z = Arc::new(AtomicUsize::new(0));
        (0..6).into_par_iter().for_each(|i| {
            let path = PathBuf::from(format!(r"Z:\folder\item_{}", i));
            let _permit = gate.acquire(&path);
            let cur = active_z.fetch_add(1, Ordering::SeqCst) + 1;
            peak_z.fetch_max(cur, Ordering::SeqCst);
            std::thread::sleep(Duration::from_millis(12));
            active_z.fetch_sub(1, Ordering::SeqCst);
        });
        assert_eq!(peak_z.load(Ordering::SeqCst), 1);

        let active_y = Arc::new(AtomicUsize::new(0));
        let peak_y = Arc::new(AtomicUsize::new(0));
        (0..8).into_par_iter().for_each(|i| {
            let path = PathBuf::from(format!(r"Y:\data\item_{}", i));
            let _permit = gate.acquire(&path);
            let cur = active_y.fetch_add(1, Ordering::SeqCst) + 1;
            peak_y.fetch_max(cur, Ordering::SeqCst);
            std::thread::sleep(Duration::from_millis(12));
            active_y.fetch_sub(1, Ordering::SeqCst);
        });
        assert!(peak_y.load(Ordering::SeqCst) <= 2);
    }

    #[test]
    fn test_write_file_atomic() {
        let base = std::env::temp_dir().join(format!("rapih_atomic_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        let target = base.join("nested").join("state.json");

        write_file_atomic(&target, br#"{"v":1}"#).unwrap();
        assert_eq!(fs::read_to_string(&target).unwrap(), r#"{"v":1}"#);

        write_file_atomic(&target, br#"{"v":2}"#).unwrap();
        assert_eq!(fs::read_to_string(&target).unwrap(), r#"{"v":2}"#);

        let leftover_tmp = fs::read_dir(target.parent().unwrap())
            .unwrap()
            .filter_map(Result::ok)
            .any(|e| e.file_name().to_string_lossy().ends_with(".tmp"));
        assert!(!leftover_tmp);

        let _ = fs::remove_dir_all(&base);
    }

    #[cfg(windows)]
    #[test]
    fn test_reparse_point_guards_on_dir_size_and_delete() {
        use std::process::Command;

        let base = std::env::temp_dir().join(format!("rapih_reparse_test_{}", std::process::id()));
        let real_dir = base.join("real_target");
        let scan_dir = base.join("scan_root");
        let junction = scan_dir.join("junction_link");

        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&real_dir).unwrap();
        fs::create_dir_all(&scan_dir).unwrap();
        fs::write(real_dir.join("secret.bin"), vec![7u8; 4096]).unwrap();
        fs::write(scan_dir.join("local.bin"), vec![3u8; 512]).unwrap();

        let status = Command::new("cmd")
            .args([
                "/C",
                "mklink",
                "/J",
                &junction.to_string_lossy(),
                &real_dir.to_string_lossy(),
            ])
            .status()
            .unwrap();
        assert!(status.success());
        assert!(is_reparse_point(&junction));

        // Reparse point itself must measure as 0, and scan_dir must not include secret.bin
        assert_eq!(dir_size_bytes(&junction), 0);
        assert_eq!(dir_size_bytes(&scan_dir), 512);

        // Best-effort delete must refuse the junction directly and preserve real_dir
        assert_eq!(delete_path_best_effort(&junction), (false, 0));
        assert!(real_dir.join("secret.bin").exists());

        // Deleting scan_dir must delete local.bin (512 bytes) and leave real_dir/secret.bin intact
        let (deleted_any, freed) = delete_path_best_effort(&scan_dir);
        assert!(deleted_any);
        assert_eq!(freed, 512);
        assert!(real_dir.join("secret.bin").exists());

        let _ = Command::new("cmd")
            .args(["/C", "rmdir", &junction.to_string_lossy()])
            .status();
        let _ = fs::remove_dir_all(&base);
    }
}
