use crate::fs_utils;
use crate::models::{format_bytes, FileCategory, ScanResult, ScannedFile};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant, SystemTime};
use walkdir::WalkDir;

pub struct Scanner;

impl Scanner {
    pub fn scan_recommendations(custom_targets: Option<Vec<PathBuf>>) -> ScanResult {
        let start_time = Instant::now();
        let mut items = Vec::new();
        let mut total_scanned = 0usize;
        let mut seen_paths = HashSet::new();

        if let Some(targets) = custom_targets {
            let valid_targets: Vec<PathBuf> = targets.into_iter().filter(|t| t.exists()).collect();
            for target in &valid_targets {
                Self::scan_directory_candidates(
                    target,
                    false,
                    &mut items,
                    &mut total_scanned,
                    &mut seen_paths,
                );
            }
            for target in &valid_targets {
                let is_temp = target.to_string_lossy().to_lowercase().contains("temp");
                if !is_temp {
                    Self::scan_duplicates_in_path(target, &mut items, &mut seen_paths);
                }
            }
        } else {
            // 1. Windows Temp & Crash Dumps
            for temp_dir in Self::default_temp_dirs() {
                Self::scan_directory_candidates(
                    &temp_dir,
                    true,
                    &mut items,
                    &mut total_scanned,
                    &mut seen_paths,
                );
            }

            // 2. Grouped Dev Package & Build Caches
            Self::scan_dev_caches(&mut items, &mut total_scanned, &mut seen_paths);

            // 3. Grouped Safe App & Browser Caches
            Self::scan_app_and_browser_caches(&mut items, &mut total_scanned, &mut seen_paths);

            // 4. Downloaded AI & Browser Runtimes (unchecked by default with caution note)
            Self::scan_runtime_caches(&mut items, &mut total_scanned, &mut seen_paths);

            // 5. Personal User Folders on C: (Archives .zip/.rar/.7z, Media, Installers, Large Files)
            let user_dirs = Self::default_user_dirs();
            for dir in &user_dirs {
                Self::scan_directory_candidates(
                    dir,
                    false,
                    &mut items,
                    &mut total_scanned,
                    &mut seen_paths,
                );
            }

            // 6. Duplicates across Personal User Folders
            for dir in &user_dirs {
                Self::scan_duplicates_in_path(dir, &mut items, &mut seen_paths);
            }
        }

        // Sort largest reclaimable candidates first
        items.sort_by(|a, b| b.size_bytes.cmp(&a.size_bytes));

        let total_candidates = items.len();
        let total_reclaimable_bytes: u64 = items.iter().map(|f| f.size_bytes).sum();
        let human_reclaimable = format_bytes(total_reclaimable_bytes);

        const MAX_UI_ITEMS: usize = 500;
        if items.len() > MAX_UI_ITEMS {
            items.truncate(MAX_UI_ITEMS);
        }

        let scan_duration_ms = start_time.elapsed().as_millis();

        ScanResult {
            total_scanned_files: total_scanned,
            total_candidates,
            total_reclaimable_bytes,
            human_reclaimable,
            items,
            scan_duration_ms,
        }
    }

    fn default_temp_dirs() -> Vec<PathBuf> {
        let mut dirs = Vec::new();
        if let Ok(temp) = std::env::var("TEMP") {
            let p = PathBuf::from(temp);
            if p.exists() {
                dirs.push(p);
            }
        }
        let win_temp = PathBuf::from(r"C:\Windows\Temp");
        if win_temp.exists() {
            dirs.push(win_temp);
        }
        if let Ok(local_app) = std::env::var("LOCALAPPDATA") {
            let dumps = PathBuf::from(local_app).join("CrashDumps");
            if dumps.exists() {
                dirs.push(dumps);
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

    fn push_grouped_cache(
        path: &Path,
        label: &str,
        category: FileCategory,
        reason: &str,
        recommended: bool,
        min_bytes: u64,
        items: &mut Vec<ScannedFile>,
        total_scanned: &mut usize,
        seen_paths: &mut HashSet<String>,
    ) {
        if !path.exists() || !path.is_dir() || fs_utils::is_reparse_point(path) {
            return;
        }
        let path_str = path.to_string_lossy().to_string();
        let lower = path_str.to_lowercase();
        if !seen_paths.insert(lower) {
            return;
        }

        let size = fs_utils::dir_size_bytes(path);
        *total_scanned += 1;
        if size < min_bytes {
            return;
        }

        items.push(ScannedFile {
            id: format!("cache_{}", blake3::hash(path_str.as_bytes()).to_hex()),
            path: path_str,
            filename: label.to_string(),
            size_bytes: size,
            human_size: format_bytes(size),
            category,
            reason: reason.to_string(),
            last_modified: None,
            hash: None,
            recommended_for_deletion: recommended,
            is_dir: true,
            media_type: None,
        });
    }

    fn scan_dev_caches(
        items: &mut Vec<ScannedFile>,
        total_scanned: &mut usize,
        seen_paths: &mut HashSet<String>,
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

        const MIN_CACHE: u64 = 20 * 1024 * 1024; // 20 MB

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
            Self::push_grouped_cache(
                &path,
                label,
                FileCategory::DevCache,
                reason,
                true,
                MIN_CACHE,
                items,
                total_scanned,
                seen_paths,
            );
        }
    }

    fn scan_app_and_browser_caches(
        items: &mut Vec<ScannedFile>,
        total_scanned: &mut usize,
        seen_paths: &mut HashSet<String>,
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

        const MIN_CACHE: u64 = 20 * 1024 * 1024; // 20 MB

        // CapCut safe caches only (NEVER touch CapCut Projects or Apps!)
        let capcut_ud = local_app.join("CapCut").join("User Data");
        for (sub, label) in [
            ("Cache", "Cache CapCut"),
            ("SmartProxy", "Proxy Render CapCut"),
            ("log", "Log CapCut"),
        ] {
            Self::push_grouped_cache(
                &capcut_ud.join(sub),
                label,
                FileCategory::AppCache,
                "Cache render & sementara CapCut",
                true,
                MIN_CACHE,
                items,
                total_scanned,
                seen_paths,
            );
        }

        // Chromium-based browsers safe cache subfolders
        let browser_user_data = [
            (local_app.join("Google").join("Chrome").join("User Data"), "Chrome"),
            (local_app.join("Microsoft").join("Edge").join("User Data"), "Edge"),
            (roaming_app.join("Opera Software").join("Opera Stable"), "Opera"),
        ];

        for (base, browser_name) in browser_user_data {
            if !base.exists() {
                continue;
            }
            let mut profile_dirs = vec![base.clone()];
            if let Ok(entries) = fs::read_dir(&base) {
                for entry in entries.filter_map(Result::ok) {
                    let p = entry.path();
                    if p.is_dir() {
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
                    Self::push_grouped_cache(
                        &sub,
                        &format!("{} {} ({})", label_prefix, browser_name, prof_name),
                        FileCategory::AppCache,
                        "Cache web browser",
                        true,
                        MIN_CACHE,
                        items,
                        total_scanned,
                        seen_paths,
                    );
                }
            }
        }

        // Discord & Spotify caches
        for (path, label, reason) in [
            (roaming_app.join("discord").join("Cache"), "Cache Discord", "Cache media Discord"),
            (roaming_app.join("discord").join("Code Cache"), "Code Cache Discord", "Cache kode Discord"),
            (local_app.join("Spotify").join("Data"), "Cache Spotify", "Cache audio offline Spotify"),
            (local_app.join("Spotify").join("Storage"), "Storage Spotify", "Cache media Spotify"),
        ] {
            Self::push_grouped_cache(
                &path,
                label,
                FileCategory::AppCache,
                reason,
                true,
                MIN_CACHE,
                items,
                total_scanned,
                seen_paths,
            );
        }

        // JetBrains IDE caches
        let jb = local_app.join("JetBrains");
        if jb.exists() {
            if let Ok(entries) = fs::read_dir(&jb) {
                for entry in entries.filter_map(Result::ok) {
                    let caches = entry.path().join("caches");
                    let name = entry.file_name().to_string_lossy().to_string();
                    Self::push_grouped_cache(
                        &caches,
                        &format!("Cache {}", name),
                        FileCategory::AppCache,
                        "Cache indeks IDE JetBrains",
                        true,
                        MIN_CACHE,
                        items,
                        total_scanned,
                        seen_paths,
                    );
                }
            }
        }
    }

    fn scan_runtime_caches(
        items: &mut Vec<ScannedFile>,
        total_scanned: &mut usize,
        seen_paths: &mut HashSet<String>,
    ) {
        let user_profile = match std::env::var("USERPROFILE") {
            Ok(p) => PathBuf::from(p),
            Err(_) => return,
        };
        let local_app = std::env::var("LOCALAPPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|_| user_profile.join("AppData").join("Local"));

        const MIN_RUNTIME: u64 = 50 * 1024 * 1024; // 50 MB

        let runtimes = [
            (user_profile.join(".cache").join("whisper"), "Model Whisper AI", "Perlu unduh ulang jika dipakai"),
            (user_profile.join(".cache").join("codex-runtimes"), "Codex Runtimes", "Runtime tool · unduh ulang jika perlu"),
            (user_profile.join(".cache").join("huggingface"), "Cache HuggingFace", "Model AI · unduh ulang jika perlu"),
            (local_app.join("ms-playwright"), "Browser Playwright", "Browser uji otomatis · bisa diinstal ulang"),
        ];

        for (path, label, reason) in runtimes {
            Self::push_grouped_cache(
                &path,
                label,
                FileCategory::RuntimeCache,
                reason,
                false, // unchecked by default so user confirms explicitly
                MIN_RUNTIME,
                items,
                total_scanned,
                seen_paths,
            );
        }
    }

    fn scan_directory_candidates(
        dir: &Path,
        is_temp_dir: bool,
        items: &mut Vec<ScannedFile>,
        total_scanned: &mut usize,
        seen_paths: &mut HashSet<String>,
    ) {
        for entry in WalkDir::new(dir)
            .max_depth(4)
            .follow_links(false)
            .into_iter()
            .filter_map(Result::ok)
        {
            let path = entry.path();
            if fs_utils::is_reparse_point(path) {
                continue;
            }
            *total_scanned += 1;

            if entry.file_type().is_dir() {
                if let Ok(mut read_dir) = fs::read_dir(path) {
                    if read_dir.next().is_none() && path != dir {
                        let path_str = path.to_string_lossy().to_string();
                        if seen_paths.insert(path_str.to_lowercase()) {
                            items.push(ScannedFile {
                                id: format!("empty_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                                path: path_str,
                                filename: path.file_name().unwrap_or_default().to_string_lossy().to_string(),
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
                        }
                    }
                }
                continue;
            }

            if !entry.file_type().is_file() {
                continue;
            }

            let metadata = match entry.metadata() {
                Ok(m) => m,
                Err(_) => continue,
            };

            let size = metadata.len();
            let filename = entry.file_name().to_string_lossy().to_string();
            let path_str = path.to_string_lossy().to_string();
            let ext = path
                .extension()
                .map(|e| e.to_string_lossy().to_lowercase())
                .unwrap_or_default();

            let last_mod_system = metadata.modified().unwrap_or(SystemTime::UNIX_EPOCH);
            let age_duration = SystemTime::now()
                .duration_since(last_mod_system)
                .unwrap_or(Duration::ZERO);
            let age_days = age_duration.as_secs() / 86400;

            let last_modified_str = chrono::DateTime::<chrono::Utc>::from(last_mod_system)
                .format("%Y-%m-%d %H:%M")
                .to_string();

            // Candidate A: Windows Temp & Crash Dumps
            if is_temp_dir {
                if age_days >= 1 || matches!(ext.as_str(), "tmp" | "log" | "bak" | "dmp") {
                    if seen_paths.insert(path_str.to_lowercase()) {
                        items.push(ScannedFile {
                            id: format!("temp_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                            path: path_str,
                            filename,
                            size_bytes: size,
                            human_size: format_bytes(size),
                            category: FileCategory::WindowsTemp,
                            reason: format!("Usia {} hari", age_days),
                            last_modified: Some(last_modified_str),
                            hash: None,
                            recommended_for_deletion: true,
                            is_dir: false,
                            media_type: None,
                        });
                    }
                    continue;
                }
            }

            // Candidate B: Archives (.zip, .rar, .7z, .tar, .gz, .xz) >= 10 MB
            const ARCHIVE_MIN: u64 = 10 * 1024 * 1024;
            if matches!(ext.as_str(), "zip" | "rar" | "7z" | "tar" | "gz" | "xz" | "tgz")
                && size >= ARCHIVE_MIN
            {
                if seen_paths.insert(path_str.to_lowercase()) {
                    items.push(ScannedFile {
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
                continue;
            }

            // Candidate C: Media (Video >= 5 MB or Image >= 1 MB) with preview tag
            const VIDEO_MIN: u64 = 5 * 1024 * 1024;
            const IMAGE_MIN: u64 = 1024 * 1024;
            let is_video = matches!(ext.as_str(), "mp4" | "mov" | "mkv" | "avi" | "webm" | "m4v");
            let is_image = matches!(ext.as_str(), "jpg" | "jpeg" | "png" | "webp" | "gif" | "bmp");
            if (is_video && size >= VIDEO_MIN) || (is_image && size >= IMAGE_MIN) {
                if seen_paths.insert(path_str.to_lowercase()) {
                    items.push(ScannedFile {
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
                continue;
            }

            // Candidate D: Old Installers / Disk Images (>= 7 days or .iso)
            let is_installer = matches!(ext.as_str(), "exe" | "msi" | "iso" | "dmg" | "crdownload");
            if is_installer && (age_days >= 7 || ext == "iso") {
                if seen_paths.insert(path_str.to_lowercase()) {
                    items.push(ScannedFile {
                        id: format!("installer_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                        path: path_str,
                        filename,
                        size_bytes: size,
                        human_size: format_bytes(size),
                        category: FileCategory::OldInstaller,
                        reason: format!("Diunduh {} hari lalu", age_days),
                        last_modified: Some(last_modified_str),
                        hash: None,
                        recommended_for_deletion: age_days >= 14,
                        is_dir: false,
                        media_type: None,
                    });
                }
                continue;
            }

            // Candidate E: Other Large Files (>= 25 MB)
            const LARGE_FILE_THRESHOLD: u64 = 25 * 1024 * 1024;
            if size >= LARGE_FILE_THRESHOLD {
                if seen_paths.insert(path_str.to_lowercase()) {
                    items.push(ScannedFile {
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
            }
        }
    }

    fn scan_duplicates_in_path(
        dir: &Path,
        items: &mut Vec<ScannedFile>,
        seen_paths: &mut HashSet<String>,
    ) {
        let mut size_map: HashMap<u64, Vec<PathBuf>> = HashMap::new();

        for entry in WalkDir::new(dir)
            .max_depth(3)
            .follow_links(false)
            .into_iter()
            .filter_map(Result::ok)
        {
            if entry.file_type().is_file() && !fs_utils::is_reparse_point(entry.path()) {
                if let Ok(meta) = entry.metadata() {
                    let len = meta.len();
                    if len > 4096 {
                        size_map.entry(len).or_default().push(entry.into_path());
                    }
                }
            }
        }

        for (size, paths) in size_map {
            if paths.len() < 2 {
                continue;
            }

            let mut quick_map: HashMap<String, Vec<PathBuf>> = HashMap::new();
            for path in paths {
                if let Ok(qhash) = Self::compute_quick_hash(&path, size) {
                    quick_map.entry(qhash).or_default().push(path);
                }
            }

            for (_qhash, quick_matches) in quick_map {
                if quick_matches.len() < 2 {
                    continue;
                }

                let mut hash_map: HashMap<String, Vec<PathBuf>> = HashMap::new();
                for path in quick_matches {
                    if let Ok(hash) = Self::compute_file_hash(&path) {
                        hash_map.entry(hash).or_default().push(path);
                    }
                }

                for (hash, dupes) in hash_map {
                    if dupes.len() >= 2 {
                        let orig_name = dupes[0]
                            .file_name()
                            .unwrap_or_default()
                            .to_string_lossy()
                            .to_string();

                        for (index, dupe_path) in dupes.iter().enumerate().skip(1) {
                            let path_str = dupe_path.to_string_lossy().to_string();
                            let lower = path_str.to_lowercase();
                            if !seen_paths.insert(lower) {
                                continue;
                            }

                            let filename = dupe_path
                                .file_name()
                                .unwrap_or_default()
                                .to_string_lossy()
                                .to_string();

                            let ext = dupe_path
                                .extension()
                                .map(|e| e.to_string_lossy().to_lowercase())
                                .unwrap_or_default();
                            let media_type = if matches!(ext.as_str(), "mp4" | "mov" | "mkv" | "avi" | "webm" | "m4v") {
                                Some("video".to_string())
                            } else if matches!(ext.as_str(), "jpg" | "jpeg" | "png" | "webp" | "gif" | "bmp") {
                                Some("image".to_string())
                            } else {
                                None
                            };

                            items.push(ScannedFile {
                                id: format!("dup_{}", blake3::hash(path_str.as_bytes()).to_hex()),
                                path: path_str,
                                filename,
                                size_bytes: size,
                                human_size: format_bytes(size),
                                category: FileCategory::Duplicate,
                                reason: format!("Sama dengan {}", orig_name),
                                last_modified: None,
                                hash: Some(hash.clone()),
                                recommended_for_deletion: index > 0,
                                is_dir: false,
                                media_type,
                            });
                        }
                    }
                }
            }
        }
    }

    fn compute_quick_hash(path: &Path, size: u64) -> Result<String, std::io::Error> {
        const CHUNK: usize = 65536;
        let mut file = fs::File::open(path)?;
        let mut hasher = blake3::Hasher::new();
        let mut buffer = vec![0u8; CHUNK];

        let head_read = file.read(&mut buffer)?;
        hasher.update(&buffer[..head_read]);

        if size > (CHUNK as u64) * 2 {
            file.seek(SeekFrom::End(-(CHUNK as i64)))?;
            let tail_read = file.read(&mut buffer)?;
            hasher.update(&buffer[..tail_read]);
        }

        Ok(hasher.finalize().to_hex().to_string())
    }

    pub fn compute_file_hash(path: &Path) -> Result<String, std::io::Error> {
        let mut file = fs::File::open(path)?;
        let mut hasher = blake3::Hasher::new();
        let mut buffer = [0u8; 65536];

        loop {
            let bytes_read = file.read(&mut buffer)?;
            if bytes_read == 0 {
                break;
            }
            hasher.update(&buffer[..bytes_read]);
        }

        Ok(hasher.finalize().to_hex().to_string())
    }
}
