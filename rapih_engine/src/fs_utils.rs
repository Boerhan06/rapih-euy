use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use walkdir::WalkDir;

#[cfg(windows)]
use std::os::windows::fs::MetadataExt;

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

pub fn dir_size_bytes(path: &Path) -> u64 {
    let mut total = 0u64;
    for entry in WalkDir::new(path)
        .follow_links(false)
        .into_iter()
        .filter_map(Result::ok)
    {
        if entry.file_type().is_file() {
            if let Ok(meta) = entry.metadata() {
                total = total.saturating_add(meta.len());
            }
        }
    }
    total
}

pub fn copy_dir_recursive(src: &Path, dest: &Path) -> io::Result<()> {
    fs::create_dir_all(dest)?;
    for entry in fs::read_dir(src)? {
        let entry = entry?;
        let path = entry.path();
        let target = dest.join(entry.file_name());
        if is_reparse_point(&path) {
            continue;
        }
        if path.is_dir() {
            copy_dir_recursive(&path, &target)?;
        } else {
            fs::copy(&path, &target)?;
        }
    }
    Ok(())
}

pub fn move_file_safely(src: &Path, dest: &Path) -> io::Result<()> {
    if fs::rename(src, dest).is_ok() {
        return Ok(());
    }
    let expected_len = src.metadata()?.len();
    fs::copy(src, dest)?;
    let copied_len = dest.metadata()?.len();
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
    if src.is_dir() {
        move_dir_safely(src, dest)
    } else {
        move_file_safely(src, dest)
    }
}

/// Deletes a file or directory. For directories, deletes as many unlocked files as possible
/// and returns (true if completely removed or any files freed, bytes freed).
pub fn delete_path_best_effort(target: &Path) -> (bool, u64) {
    if !target.exists() {
        return (false, 0);
    }
    if !target.is_dir() {
        let size = target.metadata().map(|m| m.len()).unwrap_or(0);
        return if fs::remove_file(target).is_ok() {
            (true, size)
        } else {
            (false, 0)
        };
    }

    if is_reparse_point(target) {
        return (false, 0);
    }

    let mut freed = 0u64;
    let mut any_deleted = false;

    if let Ok(entries) = fs::read_dir(target) {
        for entry in entries.filter_map(Result::ok) {
            let p = entry.path();
            if p.is_dir() {
                let (sub_ok, sub_freed) = delete_path_best_effort(&p);
                freed = freed.saturating_add(sub_freed);
                if sub_ok {
                    any_deleted = true;
                }
            } else {
                let fsize = p.metadata().map(|m| m.len()).unwrap_or(0);
                if fs::remove_file(&p).is_ok() {
                    freed = freed.saturating_add(fsize);
                    any_deleted = true;
                }
            }
        }
    }

    if fs::remove_dir(target).is_ok() {
        any_deleted = true;
    }

    (any_deleted, freed)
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
