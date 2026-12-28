use crate::fs_utils;
use crate::models::{format_bytes, OrganizePlanItem, OrganizeResult};
use rayon::prelude::*;
use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

pub struct Organizer;

impl Organizer {
    pub fn plan_organization(dir: &Path) -> OrganizeResult {
        let mut items = Vec::new();

        if !dir.exists() || !dir.is_dir() || fs_utils::is_reparse_point(dir) {
            return OrganizeResult {
                total_items: 0,
                items,
            };
        }

        let entries = match fs::read_dir(dir) {
            Ok(e) => e,
            Err(_) => {
                return OrganizeResult {
                    total_items: 0,
                    items,
                }
            }
        };

        for entry in entries.filter_map(Result::ok) {
            let path = entry.path();
            if fs_utils::is_reparse_point(&path) {
                continue;
            }
            if path.is_dir() {
                // Skip subdirectories to avoid reorganizing existing folders
                continue;
            }

            let filename = entry.file_name().to_string_lossy().to_string();
            let ext = path
                .extension()
                .map(|e| e.to_string_lossy().to_lowercase())
                .unwrap_or_default();

            let (target_folder, category_name) = Self::categorize_extension(&ext);
            let target_dir = dir.join(&target_folder);
            let target_path = target_dir.join(&filename);

            let size = entry.metadata().map(|m| m.len()).unwrap_or(0);

            items.push(OrganizePlanItem {
                source_path: path.to_string_lossy().to_string(),
                filename,
                target_folder_name: target_folder,
                target_path: target_path.to_string_lossy().to_string(),
                category: category_name,
                size_bytes: size,
                human_size: format_bytes(size),
            });
        }

        let total_items = items.len();
        OrganizeResult { total_items, items }
    }

    pub fn execute_plan(items: &[OrganizePlanItem]) -> Result<usize, std::io::Error> {
        if items.is_empty() {
            return Ok(0);
        }

        let reserved_targets: Mutex<HashSet<String>> = Mutex::new(HashSet::new());

        let outcomes: Vec<Result<bool, std::io::Error>> = items
            .par_iter()
            .map(|item| {
                let src = Path::new(&item.source_path);
                if !src.exists()
                    || fs_utils::is_reparse_point(src)
                    || src.is_dir()
                    || item.source_path.eq_ignore_ascii_case(&item.target_path)
                {
                    return Ok(false);
                }

                let target_desired = PathBuf::from(&item.target_path);
                let parent_dir = target_desired.parent().unwrap_or_else(|| Path::new("."));
                fs::create_dir_all(parent_dir)?;

                let target = Self::reserve_collision_target(&target_desired, &reserved_targets);
                fs_utils::move_file_safely(src, &target)?;
                Ok(true)
            })
            .collect();

        let mut moved_count = 0usize;
        for outcome in outcomes {
            if outcome? {
                moved_count += 1;
            }
        }

        Ok(moved_count)
    }

    fn reserve_collision_target(target: &Path, reserved: &Mutex<HashSet<String>>) -> PathBuf {
        let mut guard = reserved.lock().unwrap_or_else(|e| e.into_inner());
        let initial_key = target.to_string_lossy().to_lowercase();
        if !target.exists() && guard.insert(initial_key) {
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

    fn categorize_extension(ext: &str) -> (String, String) {
        match ext {
            // Documents
            "pdf" | "doc" | "docx" | "xls" | "xlsx" | "ppt" | "pptx" | "txt" | "md" | "rtf"
            | "odt" | "csv" | "epub" => ("Documents".to_string(), "Dokumen".to_string()),

            // Images
            "jpg" | "jpeg" | "png" | "gif" | "svg" | "webp" | "bmp" | "ico" | "psd" | "ai"
            | "raw" | "tiff" => ("Images".to_string(), "Gambar".to_string()),

            // Videos
            "mp4" | "mkv" | "avi" | "mov" | "wmv" | "flv" | "webm" | "m4v" => {
                ("Videos".to_string(), "Video".to_string())
            }

            // Audio
            "mp3" | "wav" | "flac" | "aac" | "ogg" | "m4a" | "wma" => {
                ("Audio".to_string(), "Audio / Musik".to_string())
            }

            // Archives
            "zip" | "rar" | "7z" | "tar" | "gz" | "bz2" | "xz" | "tgz" => {
                ("Archives".to_string(), "Arsip & Zip".to_string())
            }

            // Installers / Executables
            "exe" | "msi" | "apk" | "iso" | "dmg" | "deb" | "rpm" => {
                ("Setups".to_string(), "Installer & Setup".to_string())
            }

            // Developer / Code
            "rs" | "dart" | "py" | "js" | "ts" | "jsx" | "tsx" | "html" | "css" | "json"
            | "yaml" | "yml" | "sql" | "cpp" | "c" | "h" | "java" | "go" | "sh" | "bat"
            | "ps1" => ("DevProjects".to_string(), "Kode & Data".to_string()),

            // Others
            _ => ("Others".to_string(), "Lainnya".to_string()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parallel_execute_plan_collision_safe() {
        let base = std::env::temp_dir().join(format!("rapih_org_coll_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(base.join("a")).unwrap();
        fs::create_dir_all(base.join("b")).unwrap();
        fs::create_dir_all(base.join("dest").join("Documents")).unwrap();

        // Pre-existing file at destination + 2 concurrent items targeting the same destination path
        let target_doc = base.join("dest").join("Documents").join("report.pdf");
        fs::write(&target_doc, b"existing").unwrap();

        let src_a = base.join("a").join("report.pdf");
        let src_b = base.join("b").join("report.pdf");
        fs::write(&src_a, b"content-a").unwrap();
        fs::write(&src_b, b"content-b").unwrap();

        let items = vec![
            OrganizePlanItem {
                source_path: src_a.to_string_lossy().to_string(),
                filename: "report.pdf".to_string(),
                target_folder_name: "Documents".to_string(),
                target_path: target_doc.to_string_lossy().to_string(),
                category: "Dokumen".to_string(),
                size_bytes: 9,
                human_size: "9 B".to_string(),
            },
            OrganizePlanItem {
                source_path: src_b.to_string_lossy().to_string(),
                filename: "report.pdf".to_string(),
                target_folder_name: "Documents".to_string(),
                target_path: target_doc.to_string_lossy().to_string(),
                category: "Dokumen".to_string(),
                size_bytes: 9,
                human_size: "9 B".to_string(),
            },
        ];

        let moved = Organizer::execute_plan(&items).unwrap();
        assert_eq!(moved, 2);
        assert!(target_doc.exists());
        assert!(base.join("dest").join("Documents").join("report_1.pdf").exists());
        assert!(base.join("dest").join("Documents").join("report_2.pdf").exists());

        let _ = fs::remove_dir_all(&base);
    }

    #[cfg(windows)]
    #[test]
    fn test_plan_organization_skips_reparse_points() {
        use std::process::Command;

        let base = std::env::temp_dir().join(format!("rapih_org_rep_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&base).unwrap();

        let real_file = base.join("real.txt");
        let link_file = base.join("sym.txt");
        fs::write(&real_file, b"hello").unwrap();

        // Try creating a symlink; skip test gracefully if developer mode/privilege disallows file symlinks
        let mk = Command::new("cmd")
            .args([
                "/C",
                "mklink",
                &link_file.to_string_lossy(),
                &real_file.to_string_lossy(),
            ])
            .output();
        if let Ok(out) = mk {
            if out.status.success() {
                let plan = Organizer::plan_organization(&base);
                assert_eq!(plan.total_items, 1);
                assert_eq!(plan.items[0].filename, "real.txt");
            }
        }

        let _ = fs::remove_dir_all(&base);
    }
}
