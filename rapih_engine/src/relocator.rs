use crate::fs_utils;
use crate::models::format_bytes;
use chrono::Utc;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use sysinfo::{Disks, System};
use walkdir::WalkDir;

const DEFAULT_DEST_ROOT: &str = r"D:\RapihMoved";
const MIN_LARGE_FILE_BYTES: u64 = 50 * 1024 * 1024; // 50 MB
const MIN_APP_FOLDER_BYTES: u64 = 25 * 1024 * 1024; // 25 MB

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

pub struct Relocator;

impl Relocator {
    pub fn scan_candidates(dest_root_opt: Option<&str>) -> RelocateScanResult {
        let dest_root = Self::normalize_dest_root(dest_root_opt);
        let dest_path = PathBuf::from(&dest_root);
        let (target_available, target_free) = Self::get_drive_free_space(&dest_path);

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
            &mut seen_paths,
            &mut items,
        );

        Self::scan_dev_cache_candidates(
            &dest_path,
            &running_exes,
            &mut seen_paths,
            &mut items,
        );

        Self::scan_large_file_candidates(&dest_path, &mut seen_paths, &mut items);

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
        let mut moved_count = 0usize;
        let mut skipped_count = 0usize;
        let mut freed_bytes = 0u64;
        let mut updated_paths_count = 0usize;
        let mut moved_paths = Vec::new();
        let mut errors = Vec::new();
        let mut history = Self::load_history();

        let running_exes = Self::running_process_paths();

        for item in items {
            let src = Path::new(&item.source_path);
            let dest = Path::new(&item.target_path);

            if !src.exists() {
                skipped_count += 1;
                errors.push(format!("Sumber tidak ditemukan: {}", item.source_path));
                continue;
            }

            if fs_utils::is_reparse_point(src) {
                skipped_count += 1;
                errors.push(format!("Sudah terhubung ke drive lain: {}", item.source_path));
                continue;
            }

            let src_lower = item.source_path.to_lowercase();
            let dest_lower = item.target_path.to_lowercase();
            if dest_lower.starts_with(&src_lower) && dest_lower != src_lower {
                skipped_count += 1;
                errors.push(format!("Folder tujuan tidak boleh berada di dalam sumber: {}", item.target_path));
                continue;
            }

            if item.is_dir && Self::is_path_in_use(&src_lower, &running_exes) {
                skipped_count += 1;
                errors.push(format!("Tutup aplikasi yang sedang berjalan di {}", item.source_path));
                continue;
            }

            let actual_dest = fs_utils::resolve_collision(dest);
            if let Some(parent) = actual_dest.parent() {
                if let Err(e) = fs::create_dir_all(parent) {
                    skipped_count += 1;
                    errors.push(format!("Gagal membuat folder tujuan: {}", e));
                    continue;
                }
            }

            let size = if item.is_dir {
                fs_utils::dir_size_bytes(src)
            } else {
                src.metadata().map(|m| m.len()).unwrap_or(0)
            };

            let (_, free_bytes) = Self::get_drive_free_space(&actual_dest);
            if free_bytes > 0 && size + (64 * 1024 * 1024) > free_bytes {
                skipped_count += 1;
                errors.push(format!("Ruang disk tujuan tidak cukup untuk {}", item.source_path));
                continue;
            }

            if let Err(e) = fs_utils::move_path_safely(src, &actual_dest) {
                skipped_count += 1;
                errors.push(format!("Gagal memindahkan {}: {}", item.source_path, e));
                continue;
            }

            let mut junction_created = false;
            let mut updated_envs = Vec::new();

            if item.is_dir && item.auto_link_path {
                if Self::create_ntfs_junction(src, &actual_dest).is_ok() {
                    junction_created = true;
                }
                updated_envs = Self::sync_windows_env_and_path(
                    &item.source_path,
                    &actual_dest.to_string_lossy(),
                    item.env_var_name.as_deref(),
                );
                if junction_created || !updated_envs.is_empty() {
                    updated_paths_count += 1;
                }
            }

            let name = src
                .file_name()
                .unwrap_or_default()
                .to_string_lossy()
                .to_string();

            history.push(RelocateMovedRecord {
                id: format!(
                    "rel_{}_{}",
                    Utc::now().timestamp_millis(),
                    blake3::hash(item.source_path.as_bytes()).to_hex()
                ),
                name,
                source_path: item.source_path.clone(),
                target_path: actual_dest.to_string_lossy().to_string(),
                is_dir: item.is_dir,
                junction_created,
                updated_env_vars: updated_envs,
                size_bytes: size,
                human_size: format_bytes(size),
                moved_at: Utc::now().to_rfc3339(),
            });

            moved_count += 1;
            freed_bytes += size;
            moved_paths.push(item.source_path.clone());
        }

        let _ = Self::save_history(&history);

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
        let history = Self::load_history();
        let mut remaining = Vec::new();
        let mut restored = 0usize;
        let running_exes = Self::running_process_paths();

        for record in history {
            if ids.contains(&record.id) {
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
                        return Err(format!("Gagal melepas junction: {}", e));
                    }
                } else if src.exists() {
                    remaining.push(record);
                    continue;
                }

                if fs_utils::move_path_safely(target, src).is_ok() {
                    if !record.updated_env_vars.is_empty() {
                        let _ = Self::sync_windows_env_and_path(
                            &record.target_path,
                            &record.source_path,
                            None,
                        );
                    }
                    restored += 1;
                } else {
                    remaining.push(record);
                }
            } else {
                remaining.push(record);
            }
        }

        let _ = Self::save_history(&remaining);
        Ok(restored)
    }

    fn normalize_dest_root(dest_root_opt: Option<&str>) -> String {
        dest_root_opt
            .map(|s| s.trim())
            .filter(|s| !s.is_empty())
            .unwrap_or(DEFAULT_DEST_ROOT)
            .to_string()
    }

    fn get_drive_free_space(dest_path: &Path) -> (bool, u64) {
        let dest_str = dest_path.to_string_lossy().to_lowercase();
        let disks = Disks::new_with_refreshed_list();
        for disk in disks.iter() {
            let mount = disk.mount_point().to_string_lossy().to_lowercase();
            if dest_str.starts_with(&mount) {
                return (true, disk.available_space());
            }
        }
        (false, 0)
    }

    fn scan_app_candidates(
        dest_root: &Path,
        running_exes: &[String],
        current_exe_dir: &str,
        seen: &mut HashSet<String>,
        items: &mut Vec<RelocateCandidate>,
    ) {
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
                    let size = fs_utils::dir_size_bytes(&capcut_apps);
                    if size >= MIN_APP_FOLDER_BYTES {
                        items.push(RelocateCandidate {
                            id: format!("app_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                            name: "CapCut (Apps)".to_string(),
                            source_path: path_str,
                            target_path: dest_root.join("Apps").join("CapCutApps").to_string_lossy().to_string(),
                            is_dir: true,
                            size_bytes: size,
                            human_size: format_bytes(size),
                            category: RelocateCategory::App,
                            automation_label: "Junction".to_string(),
                            env_var_name: None,
                            is_running: Self::is_path_in_use(&lower, running_exes),
                        });
                    }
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

                let size = fs_utils::dir_size_bytes(&path);
                if size < MIN_APP_FOLDER_BYTES {
                    continue;
                }

                let name = entry.file_name().to_string_lossy().to_string();
                let target_path = dest_root.join(group).join(&name);
                let is_running = Self::is_path_in_use(&lower, running_exes);

                items.push(RelocateCandidate {
                    id: format!("app_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                    name,
                    source_path: path_str,
                    target_path: target_path.to_string_lossy().to_string(),
                    is_dir: true,
                    size_bytes: size,
                    human_size: format_bytes(size),
                    category: RelocateCategory::App,
                    automation_label: "Junction + PATH".to_string(),
                    env_var_name: None,
                    is_running,
                });
            }
        }
    }

    fn scan_dev_cache_candidates(
        dest_root: &Path,
        running_exes: &[String],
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

        for (path, display_name, folder_name, env_var) in known_caches {
            if !path.exists() || !path.is_dir() || fs_utils::is_reparse_point(&path) {
                continue;
            }

            let path_str = path.to_string_lossy().to_string();
            let lower = path_str.to_lowercase();
            if !lower.starts_with("c:") || !seen.insert(lower.clone()) {
                continue;
            }

            let size = fs_utils::dir_size_bytes(&path);
            if size < MIN_APP_FOLDER_BYTES {
                continue;
            }

            let target_path = dest_root.join("DevCache").join(folder_name);
            let is_running = Self::is_path_in_use(&lower, running_exes);
            let auto_label = if env_var.is_some() {
                "Junction + Env".to_string()
            } else {
                "Junction".to_string()
            };

            items.push(RelocateCandidate {
                id: format!("dev_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                name: display_name.to_string(),
                source_path: path_str,
                target_path: target_path.to_string_lossy().to_string(),
                is_dir: true,
                size_bytes: size,
                human_size: format_bytes(size),
                category: RelocateCategory::DevCache,
                automation_label: auto_label,
                env_var_name: env_var.map(str::to_string),
                is_running,
            });
        }
    }

    fn scan_large_file_candidates(
        dest_root: &Path,
        seen: &mut HashSet<String>,
        items: &mut Vec<RelocateCandidate>,
    ) {
        let user_profile = match std::env::var("USERPROFILE") {
            Ok(p) => PathBuf::from(p),
            Err(_) => return,
        };

        for folder in ["Downloads", "Videos", "Documents", "Desktop", "Pictures"] {
            let dir = user_profile.join(folder);
            if !dir.exists() || fs_utils::is_reparse_point(&dir) {
                continue;
            }

            let lower_dir = dir.to_string_lossy().to_lowercase();
            if !lower_dir.starts_with("c:") {
                continue;
            }

            for entry in WalkDir::new(&dir)
                .max_depth(3)
                .into_iter()
                .filter_map(Result::ok)
            {
                if !entry.file_type().is_file() {
                    continue;
                }

                let meta = match entry.metadata() {
                    Ok(m) => m,
                    Err(_) => continue,
                };

                let size = meta.len();
                if size < MIN_LARGE_FILE_BYTES {
                    continue;
                }

                let path = entry.path();
                let path_str = path.to_string_lossy().to_string();
                let lower = path_str.to_lowercase();
                if !seen.insert(lower) {
                    continue;
                }

                let filename = entry.file_name().to_string_lossy().to_string();
                let target_path = dest_root.join("Files").join(folder).join(&filename);

                items.push(RelocateCandidate {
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
                Err(String::from_utf8_lossy(&output.stderr).to_string())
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
        #[cfg(windows)]
        {
            let ps_script = r#"
param($oldP, $newP, $knownVar)
$updated = @()
$oldNorm = $oldP.TrimEnd('\')
$newNorm = $newP.TrimEnd('\')

$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if ($userPath) {
    $parts = $userPath -split ';'
    $changed = $false
    $newParts = foreach ($part in $parts) {
        if ($part -and ($part.TrimEnd('\').ToLower() -eq $oldNorm.ToLower() -or $part.ToLower().StartsWith(($oldNorm + '\').ToLower()))) {
            $changed = $true
            $newNorm + $part.Substring($oldNorm.Length)
        } else {
            $part
        }
    }
    if ($changed) {
        [Environment]::SetEnvironmentVariable('Path', ($newParts -join ';'), 'User')
        $updated += 'Path'
    }
}

if ($knownVar) {
    [Environment]::SetEnvironmentVariable($knownVar, $newNorm, 'User')
    $updated += $knownVar
}

$updated -join ','
"#;

            let mut cmd = Command::new("powershell");
            cmd.args([
                "-NoProfile",
                "-NonInteractive",
                "-Command",
                ps_script,
                old_path,
                new_path,
                env_var_name.unwrap_or(""),
            ]);

            if let Ok(output) = cmd.output() {
                if output.status.success() {
                    let stdout = String::from_utf8_lossy(&output.stdout).trim().to_string();
                    if stdout.is_empty() {
                        return Vec::new();
                    }
                    return stdout
                        .split(',')
                        .map(|s| s.trim().to_string())
                        .filter(|s| !s.is_empty())
                        .collect();
                }
            }
            Vec::new()
        }
        #[cfg(not(windows))]
        {
            let _ = (old_path, new_path, env_var_name);
            Vec::new()
        }
    }

    fn get_history_path() -> PathBuf {
        if let Ok(local_app) = std::env::var("LOCALAPPDATA") {
            let dir = PathBuf::from(local_app).join("RapihEuy");
            let _ = fs::create_dir_all(&dir);
            return dir.join("relocation_history.json");
        }
        PathBuf::from(".rapih_relocation_history.json")
    }

    fn load_history() -> Vec<RelocateMovedRecord> {
        let p = Self::get_history_path();
        if !p.exists() {
            return Vec::new();
        }
        fs::read_to_string(&p)
            .ok()
            .and_then(|c| serde_json::from_str(&c).ok())
            .unwrap_or_default()
    }

    fn save_history(records: &[RelocateMovedRecord]) -> Result<(), std::io::Error> {
        let p = Self::get_history_path();
        let json = serde_json::to_string_pretty(records)?;
        fs::write(p, json)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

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
}
