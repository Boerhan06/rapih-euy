use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, Hash)]
pub enum FileCategory {
    WindowsTemp,
    Duplicate,
    LargeForgotten,
    OldInstaller,
    EmptyFolder,
    AppCache,
    DevCache,
    RuntimeCache,
    Documents,
    Media,
    Archives,
    Installers,
    Developer,
    Miscellaneous,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScannedFile {
    pub id: String,
    pub path: String,
    pub filename: String,
    pub size_bytes: u64,
    pub human_size: String,
    pub category: FileCategory,
    pub reason: String,
    pub last_modified: Option<String>,
    pub hash: Option<String>,
    pub recommended_for_deletion: bool,
    #[serde(default)]
    pub is_dir: bool,
    #[serde(default)]
    pub media_type: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CategorySummary {
    pub category: FileCategory,
    pub label: String,
    pub count: usize,
    pub total_bytes: u64,
    pub human_size: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScanResult {
    pub total_scanned_files: usize,
    pub total_candidates: usize,
    pub total_reclaimable_bytes: u64,
    pub human_reclaimable: String,
    pub items: Vec<ScannedFile>,
    pub scan_duration_ms: u128,
    #[serde(default)]
    pub category_breakdown: Vec<CategorySummary>,
    #[serde(default)]
    pub worker_summary: String,
    #[serde(default)]
    pub scanned_targets: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OrganizePlanItem {
    pub source_path: String,
    pub filename: String,
    pub target_folder_name: String,
    pub target_path: String,
    pub category: String,
    pub size_bytes: u64,
    pub human_size: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OrganizeResult {
    pub total_items: usize,
    pub items: Vec<OrganizePlanItem>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct QuarantineEntry {
    pub id: String,
    pub original_path: String,
    pub quarantine_path: String,
    pub filename: String,
    pub size_bytes: u64,
    pub human_size: String,
    pub quarantined_at: String,
    pub reason: String,
    pub hash: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct QuarantineIndex {
    pub entries: Vec<QuarantineEntry>,
    pub total_size_bytes: u64,
    pub human_total_size: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct DiskStats {
    pub name: String,
    pub mount_point: String,
    pub total_space_bytes: u64,
    pub available_space_bytes: u64,
    pub used_space_bytes: u64,
    pub human_total: String,
    pub human_available: String,
    pub human_used: String,
    pub usage_percentage: f32,
    #[serde(default)]
    pub kind: String,
    #[serde(default)]
    pub is_removable: bool,
    #[serde(default)]
    pub file_system: String,
    #[serde(default)]
    pub is_read_only: bool,
    #[serde(default)]
    pub recommended_workers: usize,
    #[serde(default)]
    pub drive_badge: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StartScanResponse {
    pub job_id: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScanJobStatus {
    pub job_id: String,
    pub status: String,
    pub phase: String,
    pub progress: f64,
    pub scanned_files: usize,
    pub candidates_found: usize,
    pub reclaimable_bytes: u64,
    pub human_reclaimable: String,
    pub worker_summary: String,
    pub current_target: String,
    pub error: Option<String>,
    pub result: Option<ScanResult>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CancelScanResponse {
    pub cancelled: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PickFolderResponse {
    pub path: Option<String>,
    pub cancelled: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct QuarantineVaultOption {
    pub id: String,
    pub label: String,
    pub path: String,
    pub mount_point: String,
    pub available_bytes: u64,
    pub human_available: String,
    pub is_removable: bool,
    pub frees_source_space: bool,
    pub recommended: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DirectDeleteResult {
    pub deleted_count: usize,
    pub skipped_count: usize,
    pub freed_bytes: u64,
    pub human_freed: String,
    pub deleted_paths: Vec<String>,
    #[serde(default)]
    pub errors: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ApiResponse<T> {
    pub success: bool,
    pub message: String,
    pub data: Option<T>,
}

impl<T> ApiResponse<T> {
    pub fn ok(data: T, message: &str) -> Self {
        Self {
            success: true,
            message: message.to_string(),
            data: Some(data),
        }
    }

    pub fn err(message: &str) -> Self {
        Self {
            success: false,
            message: message.to_string(),
            data: None,
        }
    }
}

pub fn format_bytes(bytes: u64) -> String {
    const KB: f64 = 1024.0;
    const MB: f64 = KB * 1024.0;
    const GB: f64 = MB * 1024.0;
    const TB: f64 = GB * 1024.0;

    let b = bytes as f64;
    if b >= TB {
        format!("{:.2} TB", b / TB)
    } else if b >= GB {
        format!("{:.2} GB", b / GB)
    } else if b >= MB {
        format!("{:.2} MB", b / MB)
    } else if b >= KB {
        format!("{:.1} KB", b / KB)
    } else {
        format!("{} B", bytes)
    }
}

pub fn category_display_label(cat: &FileCategory) -> &'static str {
    match cat {
        FileCategory::WindowsTemp => "Temp",
        FileCategory::Duplicate => "Duplikat",
        FileCategory::LargeForgotten => "File Besar",
        FileCategory::OldInstaller => "Installer Lama",
        FileCategory::EmptyFolder => "Folder Kosong",
        FileCategory::AppCache => "Cache App",
        FileCategory::DevCache => "Cache Dev",
        FileCategory::RuntimeCache => "Runtime AI",
        FileCategory::Documents => "Dokumen",
        FileCategory::Media => "Media",
        FileCategory::Archives => "Arsip",
        FileCategory::Installers => "Installer",
        FileCategory::Developer => "Developer",
        FileCategory::Miscellaneous => "Lainnya",
    }
}
