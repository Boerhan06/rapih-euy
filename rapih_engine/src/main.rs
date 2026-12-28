mod fs_utils;
mod mcp;
mod models;
mod organizer;
mod quarantine;
mod relocator;
mod scanner;

use chrono::Utc;
use models::{
    format_bytes, ApiResponse, CancelScanResponse, DiskStats, OrganizePlanItem, PickFolderResponse,
    ScanJobStatus, ScanResult, StartScanResponse,
};
use organizer::Organizer;
use quarantine::QuarantineManager;
use relocator::{RelocateMoveItem, Relocator};
use scanner::Scanner;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs::{self, File};
use std::io::{self, BufRead, BufReader, Read, Seek, SeekFrom, Write};
use std::net::{TcpListener, TcpStream};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::thread;
use sysinfo::Disks;

const MAX_STORED_FINISHED_JOBS: usize = 8;

static SCAN_JOBS: OnceLock<Mutex<HashMap<String, Arc<ScanJobState>>>> = OnceLock::new();
static SCAN_JOB_SEQ: AtomicU64 = AtomicU64::new(1);
static SCAN_FINISH_SEQ: AtomicU64 = AtomicU64::new(1);

static THUMB_LOCKS: OnceLock<Mutex<HashMap<String, Arc<Mutex<()>>>>> = OnceLock::new();
static THUMB_TMP_SEQ: AtomicU64 = AtomicU64::new(1);

fn scan_jobs() -> &'static Mutex<HashMap<String, Arc<ScanJobState>>> {
    SCAN_JOBS.get_or_init(|| Mutex::new(HashMap::new()))
}

fn thumb_locks() -> &'static Mutex<HashMap<String, Arc<Mutex<()>>>> {
    THUMB_LOCKS.get_or_init(|| Mutex::new(HashMap::new()))
}

struct ScanJobState {
    job_id: String,
    cancel_flag: AtomicBool,
    inner: Mutex<ScanJobSnapshot>,
}

struct ScanJobSnapshot {
    status: String,
    phase: String,
    progress: f64,
    scanned_files: usize,
    candidates_found: usize,
    reclaimable_bytes: u64,
    worker_summary: String,
    current_target: String,
    error: Option<String>,
    result: Option<ScanResult>,
    finished_seq: u64,
}

#[derive(Debug, Deserialize)]
struct JsonRpcRequest {
    pub id: Option<String>,
    pub method: String,
    pub params: Option<serde_json::Value>,
}

#[derive(Debug, Serialize)]
struct JsonRpcResponse<T> {
    pub id: Option<String>,
    pub result: Option<T>,
    pub error: Option<String>,
}

fn main() {
    let args: Vec<String> = std::env::args().collect();

    // Mode 0: MCP JSON-RPC 2.0 stdio server (for Antigravity & MCP-compatible AI agents)
    if args.len() > 1 && args[1] == "--mcp" {
        mcp::run_mcp_stdio_server();
        return;
    }

    // Mode 1: Local HTTP JSON-RPC Server (for Web / Hybrid / Multi-client UI)
    if args.len() > 1 && args[1] == "--serve" {
        let port: u16 = args
            .get(2)
            .and_then(|s| s.parse().ok())
            .unwrap_or(8787);
        run_http_server(port);
        return;
    }

    // Mode 2: CLI invocation (e.g. rapih_engine.exe --cmd disk_info)
    if args.len() > 1 && args[1] == "--cmd" {
        let cmd = args.get(2).map(|s| s.as_str()).unwrap_or("help");
        let payload = args.get(3).map(|s| s.as_str());
        handle_cli_command(cmd, payload);
        return;
    }

    // Mode 3: Interactive JSON-RPC stdio daemon loop for Flutter desktop frontend
    // Also spawn local HTTP media/RPC server on 127.0.0.1:8787 (if port is free)
    // so /thumb & /media previews work seamlessly in standalone desktop builds.
    thread::spawn(|| {
        if let Ok(listener) = TcpListener::bind("127.0.0.1:8787") {
            serve_http_listener(listener);
        }
    });
    run_interactive_stdio();
}

/// Shared RPC dispatcher used across CLI, stdio JSON-RPC, and local HTTP server.
fn dispatch_rpc(
    method: &str,
    params: Option<serde_json::Value>,
) -> Result<serde_json::Value, String> {
    match method {
        "ping" => Ok(serde_json::Value::String("pong".to_string())),
        "disk_info" => {
            let stats = get_disk_stats();
            serde_json::to_value(stats).map_err(|e| e.to_string())
        }
        "start_scan" => {
            let targets: Option<Vec<PathBuf>> = params
                .as_ref()
                .and_then(|p| p.get("targets"))
                .and_then(|v| serde_json::from_value::<Vec<String>>(v.clone()).ok())
                .map(|v| v.into_iter().map(PathBuf::from).collect());

            let include_duplicates = params
                .as_ref()
                .and_then(|p| p.get("include_duplicates"))
                .and_then(|v| v.as_bool())
                .unwrap_or(true);

            let resp = start_scan_job(targets, include_duplicates);
            serde_json::to_value(resp).map_err(|e| e.to_string())
        }
        "scan_status" => {
            let job_id = params
                .as_ref()
                .and_then(|p| p.get("job_id"))
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .ok_or_else(|| "Missing 'job_id' parameter".to_string())?;

            let status = get_scan_job_status(job_id)?;
            serde_json::to_value(status).map_err(|e| e.to_string())
        }
        "cancel_scan" => {
            let job_id = params
                .as_ref()
                .and_then(|p| p.get("job_id"))
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .ok_or_else(|| "Missing 'job_id' parameter".to_string())?;

            let resp = cancel_scan_job(job_id);
            serde_json::to_value(resp).map_err(|e| e.to_string())
        }
        "scan_recommendations" => {
            let targets: Option<Vec<PathBuf>> = params
                .as_ref()
                .and_then(|p| p.get("targets"))
                .and_then(|v| serde_json::from_value::<Vec<String>>(v.clone()).ok())
                .map(|v| v.into_iter().map(PathBuf::from).collect());

            let include_duplicates = params
                .as_ref()
                .and_then(|p| p.get("include_duplicates"))
                .and_then(|v| v.as_bool())
                .unwrap_or(true);

            let result =
                Scanner::scan_recommendations_with_progress(targets, include_duplicates, None, |_| {});
            serde_json::to_value(result).map_err(|e| e.to_string())
        }
        "pick_folder" => {
            let initial_dir = params
                .as_ref()
                .and_then(|p| p.get("initial_dir"))
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty());

            let resp = pick_folder_dialog(initial_dir)?;
            serde_json::to_value(resp).map_err(|e| e.to_string())
        }
        "list_quarantine_vaults" => {
            let source_paths: Vec<String> = params
                .as_ref()
                .and_then(|p| p.get("source_paths"))
                .and_then(|v| serde_json::from_value::<Vec<String>>(v.clone()).ok())
                .unwrap_or_default();

            let vaults = QuarantineManager::list_vaults(&source_paths);
            serde_json::to_value(vaults).map_err(|e| e.to_string())
        }
        "scan_organizer" => {
            let requested = params
                .as_ref()
                .and_then(|p| p.get("path"))
                .and_then(|v| v.as_str());

            let target_dir = resolve_organizer_dir(requested);
            let result = Organizer::plan_organization(&target_dir);
            serde_json::to_value(result).map_err(|e| e.to_string())
        }
        "execute_organize" => {
            let items = params
                .as_ref()
                .and_then(|p| p.get("items"))
                .and_then(|v| serde_json::from_value::<Vec<OrganizePlanItem>>(v.clone()).ok())
                .ok_or_else(|| "Missing 'items' parameter".to_string())?;

            let count = Organizer::execute_plan(&items).map_err(|e| e.to_string())?;
            serde_json::to_value(count).map_err(|e| e.to_string())
        }
        "quarantine_files" => {
            let files = params
                .as_ref()
                .and_then(|p| p.get("files"))
                .and_then(|v| serde_json::from_value::<Vec<String>>(v.clone()).ok())
                .ok_or_else(|| "Missing 'files' parameter".to_string())?;

            let vault_root = params
                .as_ref()
                .and_then(|p| p.get("vault_root"))
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty());

            let reason_map: Option<HashMap<String, String>> =
                params.as_ref().and_then(|p| p.get("reasons")).and_then(|v| {
                    if let Ok(map) = serde_json::from_value::<HashMap<String, String>>(v.clone()) {
                        Some(map)
                    } else if let Ok(arr) = serde_json::from_value::<Vec<String>>(v.clone()) {
                        let map: HashMap<String, String> = files
                            .iter()
                            .zip(arr.into_iter())
                            .map(|(f, r)| (f.clone(), r))
                            .collect();
                        Some(map)
                    } else {
                        None
                    }
                });

            let entries = QuarantineManager::quarantine_files(
                &files,
                reason_map.as_ref(),
                vault_root,
            )
            .map_err(|e| e.to_string())?;
            serde_json::to_value(entries).map_err(|e| e.to_string())
        }
        "list_quarantine" => {
            let index = QuarantineManager::load_index();
            serde_json::to_value(index).map_err(|e| e.to_string())
        }
        "restore_files" => {
            let ids = params
                .as_ref()
                .and_then(|p| p.get("ids"))
                .and_then(|v| serde_json::from_value::<Vec<String>>(v.clone()).ok())
                .ok_or_else(|| "Missing 'ids' parameter".to_string())?;

            let count = QuarantineManager::restore_files(&ids).map_err(|e| e.to_string())?;
            serde_json::to_value(count).map_err(|e| e.to_string())
        }
        "purge_files" => {
            let ids = params
                .as_ref()
                .and_then(|p| p.get("ids"))
                .and_then(|v| serde_json::from_value::<Vec<String>>(v.clone()).ok())
                .ok_or_else(|| "Missing 'ids' parameter".to_string())?;

            let count = QuarantineManager::purge_files(&ids).map_err(|e| e.to_string())?;
            serde_json::to_value(count).map_err(|e| e.to_string())
        }
        "delete_files" => {
            let files = params
                .as_ref()
                .and_then(|p| p.get("files"))
                .and_then(|v| serde_json::from_value::<Vec<String>>(v.clone()).ok())
                .ok_or_else(|| "Missing 'files' parameter".to_string())?;

            let result = QuarantineManager::delete_files_directly(&files);
            serde_json::to_value(result).map_err(|e| e.to_string())
        }
        "scan_relocate" => {
            let dest_root = params
                .as_ref()
                .and_then(|p| p.get("dest_root"))
                .and_then(|v| v.as_str());

            let result = Relocator::scan_candidates(dest_root);
            serde_json::to_value(result).map_err(|e| e.to_string())
        }
        "execute_relocate" => {
            let items = params
                .as_ref()
                .and_then(|p| p.get("items"))
                .and_then(|v| serde_json::from_value::<Vec<RelocateMoveItem>>(v.clone()).ok())
                .ok_or_else(|| "Missing 'items' parameter".to_string())?;

            let result = Relocator::execute_relocation(&items);
            serde_json::to_value(result).map_err(|e| e.to_string())
        }
        "list_relocated" => {
            let history = Relocator::list_history();
            serde_json::to_value(history).map_err(|e| e.to_string())
        }
        "restore_relocated" => {
            let ids = params
                .as_ref()
                .and_then(|p| p.get("ids"))
                .and_then(|v| serde_json::from_value::<Vec<String>>(v.clone()).ok())
                .ok_or_else(|| "Missing 'ids' parameter".to_string())?;

            let count = Relocator::restore_relocated(&ids)?;
            serde_json::to_value(count).map_err(|e| e.to_string())
        }
        "open_file" => {
            let path = params
                .as_ref()
                .and_then(|p| p.get("path"))
                .and_then(|v| v.as_str())
                .ok_or_else(|| "Missing 'path' parameter".to_string())?;

            open_in_os(path)?;
            serde_json::to_value(true).map_err(|e| e.to_string())
        }
        "mcp_status" => Ok(mcp::get_mcp_status()),
        "install_mcp_antigravity" => mcp::install_antigravity_mcp(),
        "uninstall_mcp_antigravity" => mcp::uninstall_antigravity_mcp(),
        unknown => Err(format!("Unknown method: {}", unknown)),
    }
}

fn start_scan_job(targets: Option<Vec<PathBuf>>, include_duplicates: bool) -> StartScanResponse {
    let seq = SCAN_JOB_SEQ.fetch_add(1, Ordering::Relaxed);
    let job_id = format!("scan_{}_{}", Utc::now().timestamp_millis(), seq);

    let state = Arc::new(ScanJobState {
        job_id: job_id.clone(),
        cancel_flag: AtomicBool::new(false),
        inner: Mutex::new(ScanJobSnapshot {
            status: "running".to_string(),
            phase: "Menyiapkan pemindaian".to_string(),
            progress: 0.0,
            scanned_files: 0,
            candidates_found: 0,
            reclaimable_bytes: 0,
            worker_summary: String::new(),
            current_target: String::new(),
            error: None,
            result: None,
            finished_seq: 0,
        }),
    });

    {
        let mut map = scan_jobs().lock().unwrap_or_else(|e| e.into_inner());
        map.insert(job_id.clone(), Arc::clone(&state));
        evict_finished_jobs_locked(&mut map);
    }

    let bg_state = Arc::clone(&state);
    thread::spawn(move || {
        let progress_state = Arc::clone(&bg_state);
        let outcome = catch_unwind(AssertUnwindSafe(|| {
            Scanner::scan_recommendations_with_progress(
                targets,
                include_duplicates,
                Some(&bg_state.cancel_flag),
                move |upd| {
                    let mut snap = progress_state
                        .inner
                        .lock()
                        .unwrap_or_else(|e| e.into_inner());
                    if snap.status != "running" || progress_state.cancel_flag.load(Ordering::Relaxed)
                    {
                        return;
                    }
                    snap.phase = upd.phase;
                    snap.progress = upd.progress.clamp(0.0, 1.0);
                    snap.scanned_files = upd.scanned_files;
                    snap.candidates_found = upd.candidates_found;
                    snap.reclaimable_bytes = upd.reclaimable_bytes;
                    snap.worker_summary = upd.worker_summary;
                    snap.current_target = upd.current_target;
                },
            )
        }));

        let finished_seq = SCAN_FINISH_SEQ.fetch_add(1, Ordering::Relaxed);
        {
            let mut snap = bg_state.inner.lock().unwrap_or_else(|e| e.into_inner());
            match outcome {
                Ok(res) => {
                    if bg_state.cancel_flag.load(Ordering::Relaxed) {
                        snap.status = "cancelled".to_string();
                        snap.phase = "Dibatalkan".to_string();
                        snap.progress = 1.0;
                        snap.scanned_files = res.total_scanned_files;
                        snap.worker_summary = res.worker_summary;
                        snap.current_target.clear();
                        snap.result = None;
                    } else {
                        snap.status = "completed".to_string();
                        snap.phase = "Selesai".to_string();
                        snap.progress = 1.0;
                        snap.scanned_files = res.total_scanned_files;
                        snap.candidates_found = res.total_candidates;
                        snap.reclaimable_bytes = res.total_reclaimable_bytes;
                        snap.worker_summary = res.worker_summary.clone();
                        snap.current_target.clear();
                        snap.result = Some(res);
                    }
                }
                Err(_) => {
                    snap.status = "failed".to_string();
                    snap.phase = "Gagal".to_string();
                    snap.error = Some("Pemindaian terhenti karena kesalahan internal".to_string());
                    snap.current_target.clear();
                }
            }
            if snap.finished_seq == 0 {
                snap.finished_seq = finished_seq;
            }
        }

        let mut map = scan_jobs().lock().unwrap_or_else(|e| e.into_inner());
        evict_finished_jobs_locked(&mut map);
    });

    StartScanResponse { job_id }
}

fn get_scan_job_status(job_id: &str) -> Result<ScanJobStatus, String> {
    let job = {
        let map = scan_jobs().lock().unwrap_or_else(|e| e.into_inner());
        map.get(job_id).cloned()
    }
    .ok_or_else(|| format!("Job pemindaian tidak ditemukan: {}", job_id))?;

    let snap = job.inner.lock().unwrap_or_else(|e| e.into_inner());
    Ok(ScanJobStatus {
        job_id: job.job_id.clone(),
        status: snap.status.clone(),
        phase: snap.phase.clone(),
        progress: snap.progress,
        scanned_files: snap.scanned_files,
        candidates_found: snap.candidates_found,
        reclaimable_bytes: snap.reclaimable_bytes,
        human_reclaimable: format_bytes(snap.reclaimable_bytes),
        worker_summary: snap.worker_summary.clone(),
        current_target: snap.current_target.clone(),
        error: snap.error.clone(),
        result: snap.result.clone(),
    })
}

fn cancel_scan_job(job_id: &str) -> CancelScanResponse {
    let job = {
        let map = scan_jobs().lock().unwrap_or_else(|e| e.into_inner());
        map.get(job_id).cloned()
    };

    let Some(job) = job else {
        return CancelScanResponse { cancelled: false };
    };

    job.cancel_flag.store(true, Ordering::Relaxed);
    let mut snap = job.inner.lock().unwrap_or_else(|e| e.into_inner());
    if snap.status == "running" {
        snap.status = "cancelled".to_string();
        snap.phase = "Membatalkan pemindaian...".to_string();
        if snap.finished_seq == 0 {
            snap.finished_seq = SCAN_FINISH_SEQ.fetch_add(1, Ordering::Relaxed);
        }
        return CancelScanResponse { cancelled: true };
    }

    CancelScanResponse {
        cancelled: snap.status == "cancelled",
    }
}

fn evict_finished_jobs_locked(map: &mut HashMap<String, Arc<ScanJobState>>) {
    if map.len() <= MAX_STORED_FINISHED_JOBS {
        return;
    }

    let mut finished: Vec<(u64, String)> = map
        .iter()
        .filter_map(|(id, state)| {
            let snap = state.inner.lock().unwrap_or_else(|e| e.into_inner());
            if snap.status != "running" {
                Some((snap.finished_seq, id.clone()))
            } else {
                None
            }
        })
        .collect();

    finished.sort_by_key(|(seq, _)| *seq);

    for (_, id) in finished {
        if map.len() <= MAX_STORED_FINISHED_JOBS {
            break;
        }
        map.remove(&id);
    }
}

fn pick_folder_dialog(initial_dir: Option<&str>) -> Result<PickFolderResponse, String> {
    #[cfg(windows)]
    {
        let ps_script = r#"
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()
$owner = New-Object System.Windows.Forms.Form
$owner.TopMost = $true
$owner.ShowInTaskbar = $false
$owner.WindowState = 'Minimized'
$dlg = New-Object System.Windows.Forms.FolderBrowserDialog
$dlg.Description = 'Pilih folder untuk Rapih Euy'
$dlg.ShowNewFolderButton = $true
if ($env:RAPIH_INITIAL_DIR -and (Test-Path -LiteralPath $env:RAPIH_INITIAL_DIR)) {
    $dlg.SelectedPath = $env:RAPIH_INITIAL_DIR
}
$result = $dlg.ShowDialog($owner)
$owner.Dispose()
if ($result -eq [System.Windows.Forms.DialogResult]::OK -and $dlg.SelectedPath) {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    Write-Output $dlg.SelectedPath
}
"#;

        let mut cmd = Command::new("powershell");
        cmd.args([
            "-NoProfile",
            "-NonInteractive",
            "-STA",
            "-Command",
            ps_script,
        ]);
        if let Some(dir) = initial_dir {
            cmd.env("RAPIH_INITIAL_DIR", dir);
        }

        let output = cmd
            .output()
            .map_err(|e| format!("Gagal membuka dialog folder: {}", e))?;

        if !output.status.success() {
            let err = String::from_utf8_lossy(&output.stderr).trim().to_string();
            return Err(if err.is_empty() {
                "Dialog pemilihan folder gagal dijalankan".to_string()
            } else {
                err
            });
        }

        let selected = String::from_utf8_lossy(&output.stdout).trim().to_string();
        if selected.is_empty() {
            Ok(PickFolderResponse {
                path: None,
                cancelled: true,
            })
        } else {
            Ok(PickFolderResponse {
                path: Some(selected),
                cancelled: false,
            })
        }
    }
    #[cfg(not(windows))]
    {
        let _ = initial_dir;
        Ok(PickFolderResponse {
            path: None,
            cancelled: true,
        })
    }
}

pub(crate) fn resolve_organizer_dir(requested: Option<&str>) -> PathBuf {
    match requested.map(|s| s.trim()).filter(|s| !s.is_empty()) {
        Some("downloads") | None => dirs_sys::download_dir().unwrap_or_else(|| PathBuf::from(".")),
        Some("desktop") => dirs_sys::user_subdir("Desktop").unwrap_or_else(|| PathBuf::from(".")),
        Some("documents") => dirs_sys::user_subdir("Documents").unwrap_or_else(|| PathBuf::from(".")),
        Some(custom) => PathBuf::from(custom),
    }
}

fn handle_cli_command(cmd: &str, payload: Option<&str>) {
    let params = match (cmd, payload) {
        ("scan_recommendations" | "start_scan", Some(p)) => Some(
            serde_json::from_str::<serde_json::Value>(p)
                .map(|v| {
                    if v.is_array() {
                        serde_json::json!({ "targets": v })
                    } else if v.is_string() {
                        serde_json::json!({ "targets": [v] })
                    } else {
                        v
                    }
                })
                .unwrap_or_else(|_| serde_json::json!({ "targets": [p] })),
        ),
        ("scan_status" | "cancel_scan", Some(p)) => Some(
            serde_json::from_str::<serde_json::Value>(p)
                .unwrap_or_else(|_| serde_json::json!({ "job_id": p })),
        ),
        ("list_quarantine_vaults", Some(p)) => Some(
            serde_json::from_str::<serde_json::Value>(p)
                .map(|v| {
                    if v.is_array() {
                        serde_json::json!({ "source_paths": v })
                    } else if v.is_string() {
                        serde_json::json!({ "source_paths": [v] })
                    } else {
                        v
                    }
                })
                .unwrap_or_else(|_| serde_json::json!({ "source_paths": [p] })),
        ),
        ("pick_folder", Some(p)) => Some(
            serde_json::from_str::<serde_json::Value>(p)
                .unwrap_or_else(|_| serde_json::json!({ "initial_dir": p })),
        ),
        ("scan_organizer", Some(p)) => Some(
            serde_json::from_str::<serde_json::Value>(p)
                .unwrap_or_else(|_| serde_json::json!({ "path": p })),
        ),
        ("execute_organize" | "execute_relocate", Some(p)) => {
            serde_json::from_str::<serde_json::Value>(p)
                .ok()
                .map(|v| {
                    if v.is_array() {
                        serde_json::json!({ "items": v })
                    } else {
                        v
                    }
                })
        }
        ("scan_relocate", Some(p)) => Some(
            serde_json::from_str::<serde_json::Value>(p)
                .unwrap_or_else(|_| serde_json::json!({ "dest_root": p })),
        ),
        ("quarantine_files" | "delete_files", Some(p)) => Some(
            serde_json::from_str::<serde_json::Value>(p)
                .map(|v| {
                    if v.is_array() {
                        serde_json::json!({ "files": v })
                    } else if v.is_string() {
                        serde_json::json!({ "files": [v] })
                    } else {
                        v
                    }
                })
                .unwrap_or_else(|_| serde_json::json!({ "files": [p] })),
        ),
        ("restore_files" | "purge_files" | "restore_relocated", Some(p)) => {
            serde_json::from_str::<serde_json::Value>(p)
                .ok()
                .map(|v| {
                    if v.is_array() {
                        serde_json::json!({ "ids": v })
                    } else {
                        v
                    }
                })
        }
        (_, Some(p)) => serde_json::from_str::<serde_json::Value>(p).ok(),
        (_, None) => None,
    };

    match dispatch_rpc(cmd, params) {
        Ok(data) => println!(
            "{}",
            serde_json::to_string(&ApiResponse::ok(data, "OK")).unwrap()
        ),
        Err(msg) => println!(
            "{}",
            serde_json::to_string(&ApiResponse::<()>::err(&msg)).unwrap()
        ),
    }
}

fn run_interactive_stdio() {
    let stdin = io::stdin();
    let mut stdout = io::stdout();

    for line in stdin.lock().lines() {
        let line = match line {
            Ok(l) => l,
            Err(_) => break,
        };

        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }

        let req: JsonRpcRequest = match serde_json::from_str(trimmed) {
            Ok(r) => r,
            Err(e) => {
                send_response::<()>(&mut stdout, None, Err(format!("Parse error: {}", e)));
                continue;
            }
        };

        let req_id = req.id.clone();
        let res = dispatch_rpc(&req.method, req.params);
        send_response(&mut stdout, req_id, res);
    }
}

fn run_http_server(port: u16) {
    let addr = format!("127.0.0.1:{}", port);
    let listener = match TcpListener::bind(&addr) {
        Ok(l) => l,
        Err(e) => {
            eprintln!("Failed to bind {}: {}", addr, e);
            std::process::exit(1);
        }
    };

    println!("rapih_engine HTTP server listening on http://{}", addr);
    serve_http_listener(listener);
}

fn serve_http_listener(listener: TcpListener) {
    for stream in listener.incoming() {
        if let Ok(stream) = stream {
            thread::spawn(|| handle_http_connection(stream));
        }
    }
}

fn handle_http_connection(mut stream: TcpStream) {
    let mut reader = BufReader::new(match stream.try_clone() {
        Ok(s) => s,
        Err(_) => return,
    });

    let mut request_line = String::new();
    if reader.read_line(&mut request_line).unwrap_or(0) == 0 {
        return;
    }

    let parts: Vec<&str> = request_line.split_whitespace().collect();
    if parts.len() < 2 {
        return;
    }
    let http_method = parts[0];
    let http_path = parts[1];

    let mut content_length: usize = 0;
    let mut range_header: Option<String> = None;
    loop {
        let mut header_line = String::new();
        if reader.read_line(&mut header_line).unwrap_or(0) == 0 {
            break;
        }
        let trimmed = header_line.trim();
        if trimmed.is_empty() {
            break;
        }
        if let Some((name, value)) = trimmed.split_once(':') {
            if name.eq_ignore_ascii_case("content-length") {
                content_length = value.trim().parse().unwrap_or(0);
            } else if name.eq_ignore_ascii_case("range") {
                range_header = Some(value.trim().to_string());
            }
        }
    }

    if http_method == "OPTIONS" {
        write_http_response(&mut stream, "204 No Content", "");
        return;
    }

    if http_method == "GET" && http_path == "/health" {
        write_http_response(&mut stream, "200 OK", r#"{"status":"ok","engine":"rapih_engine"}"#);
        return;
    }

    if http_method == "GET" && http_path.starts_with("/thumb") {
        if let Some(target_path) = extract_query_param(http_path, "path") {
            serve_thumbnail(&mut stream, &target_path);
        } else {
            write_http_response(&mut stream, "400 Bad Request", r#"{"error":"Missing path"}"#);
        }
        return;
    }

    if http_method == "GET" && http_path.starts_with("/media") {
        if let Some(target_path) = extract_query_param(http_path, "path") {
            serve_media(&mut stream, &target_path, range_header.as_deref());
        } else {
            write_http_response(&mut stream, "400 Bad Request", r#"{"error":"Missing path"}"#);
        }
        return;
    }

    if http_method == "POST" && http_path == "/rpc" {
        let mut body = vec![0u8; content_length];
        if content_length > 0 && reader.read_exact(&mut body).is_err() {
            write_http_response(&mut stream, "400 Bad Request", r#"{"error":"Failed to read body"}"#);
            return;
        }

        let req: JsonRpcRequest = match serde_json::from_slice(&body) {
            Ok(r) => r,
            Err(e) => {
                let err_json = serde_json::to_string(&JsonRpcResponse::<()> {
                    id: None,
                    result: None,
                    error: Some(format!("Parse error: {}", e)),
                })
                .unwrap();
                write_http_response(&mut stream, "400 Bad Request", &err_json);
                return;
            }
        };

        let req_id = req.id.clone();
        let resp = match dispatch_rpc(&req.method, req.params) {
            Ok(data) => JsonRpcResponse {
                id: req_id,
                result: Some(data),
                error: None,
            },
            Err(err) => JsonRpcResponse {
                id: req_id,
                result: None,
                error: Some(err),
            },
        };

        let json = serde_json::to_string(&resp).unwrap();
        write_http_response(&mut stream, "200 OK", &json);
        return;
    }

    write_http_response(&mut stream, "404 Not Found", r#"{"error":"Not found"}"#);
}

fn write_http_response(stream: &mut TcpStream, status: &str, body: &str) {
    let response = format!(
        "HTTP/1.1 {}\r\nContent-Type: application/json; charset=utf-8\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: POST, GET, OPTIONS\r\nAccess-Control-Allow-Headers: Content-Type, Range\r\nAccess-Control-Expose-Headers: Content-Range, Content-Length, Accept-Ranges\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
        status,
        body.len(),
        body
    );
    let _ = stream.write_all(response.as_bytes());
    let _ = stream.flush();
}

fn open_in_os(path: &str) -> Result<(), String> {
    let p = Path::new(path);
    if !p.exists() {
        return Err("File tidak ditemukan".to_string());
    }
    #[cfg(windows)]
    {
        Command::new("cmd")
            .args(["/C", "start", "", path])
            .spawn()
            .map_err(|e| e.to_string())?;
    }
    Ok(())
}

fn extract_query_param(http_path: &str, key: &str) -> Option<String> {
    let (_, query) = http_path.split_once('?')?;
    for pair in query.split('&') {
        if let Some((k, v)) = pair.split_once('=') {
            if k == key {
                return Some(url_decode(v));
            }
        }
    }
    None
}

fn url_decode(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex_str) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(val) = u8::from_str_radix(hex_str, 16) {
                    out.push(val);
                    i += 3;
                    continue;
                }
            }
        } else if bytes[i] == b'+' {
            out.push(b' ');
            i += 1;
            continue;
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).to_string()
}

fn mime_for_ext(ext: &str) -> &'static str {
    match ext {
        "jpg" | "jpeg" => "image/jpeg",
        "png" => "image/png",
        "webp" => "image/webp",
        "gif" => "image/gif",
        "bmp" => "image/bmp",
        "mp4" | "m4v" => "video/mp4",
        "mov" => "video/quicktime",
        "webm" => "video/webm",
        "mkv" => "video/x-matroska",
        "avi" => "video/x-msvideo",
        _ => "application/octet-stream",
    }
}

fn get_thumb_cache_dir() -> PathBuf {
    if let Ok(local_app) = std::env::var("LOCALAPPDATA") {
        let trimmed = local_app.trim();
        if !trimmed.is_empty() {
            return PathBuf::from(trimmed).join("RapihEuy").join("thumbs");
        }
    }
    std::env::temp_dir().join("RapihEuy").join("thumbs")
}

fn lock_for_thumb_key(key: &str) -> Arc<Mutex<()>> {
    let mut map = thumb_locks().lock().unwrap_or_else(|e| e.into_inner());
    if map.len() > 512 {
        map.retain(|_, lock| Arc::strong_count(lock) > 1);
    }
    Arc::clone(
        map.entry(key.to_string())
            .or_insert_with(|| Arc::new(Mutex::new(()))),
    )
}

fn generate_video_thumb_atomic(target_path: &str, thumb_dir: &Path, thumb_file: &Path, hash_key: &str) {
    let key_lock = lock_for_thumb_key(hash_key);
    let _guard = key_lock.lock().unwrap_or_else(|e| e.into_inner());

    if thumb_file.exists() {
        return;
    }
    if fs::create_dir_all(thumb_dir).is_err() {
        return;
    }

    let seq = THUMB_TMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let tmp_thumb = thumb_dir.join(format!(
        ".{}.{}.{}.tmp.jpg",
        hash_key,
        std::process::id(),
        seq
    ));
    let tmp_str = tmp_thumb.to_string_lossy().to_string();

    let run_ffmpeg = |seek: &str| -> bool {
        Command::new("ffmpeg")
            .args([
                "-y",
                "-ss",
                seek,
                "-i",
                target_path,
                "-frames:v",
                "1",
                "-vf",
                "scale=320:-1",
                "-f",
                "image2",
                "-q:v",
                "5",
                &tmp_str,
            ])
            .output()
            .map(|o| o.status.success())
            .unwrap_or(false)
    };

    let ok_1s = run_ffmpeg("00:00:01");
    let valid_1s = ok_1s
        && fs::metadata(&tmp_thumb)
            .map(|m| m.len() > 0)
            .unwrap_or(false);

    if !valid_1s {
        let _ = fs::remove_file(&tmp_thumb);
        let ok_0s = run_ffmpeg("00:00:00");
        let valid_0s = ok_0s
            && fs::metadata(&tmp_thumb)
                .map(|m| m.len() > 0)
                .unwrap_or(false);
        if !valid_0s {
            let _ = fs::remove_file(&tmp_thumb);
            return;
        }
    }

    if fs::rename(&tmp_thumb, thumb_file).is_err() {
        let _ = fs::remove_file(&tmp_thumb);
    }
}

fn serve_thumbnail(stream: &mut TcpStream, target_path: &str) {
    let path = Path::new(target_path);
    if !path.exists() || !path.is_file() {
        write_http_response(stream, "404 Not Found", r#"{"error":"File not found"}"#);
        return;
    }

    let ext = path
        .extension()
        .map(|e| e.to_string_lossy().to_lowercase())
        .unwrap_or_default();

    // Images: serve bytes directly
    if matches!(ext.as_str(), "jpg" | "jpeg" | "png" | "webp" | "gif" | "bmp") {
        if let Ok(bytes) = fs::read(path) {
            write_binary_response(stream, "200 OK", mime_for_ext(&ext), &bytes, None);
            return;
        }
    }

    // Videos: generate and cache 320px JPEG thumbnail atomically using ffmpeg
    if matches!(ext.as_str(), "mp4" | "mov" | "mkv" | "avi" | "webm" | "m4v") {
        let thumb_dir = get_thumb_cache_dir();
        let hash = blake3::hash(target_path.as_bytes()).to_hex().to_string();
        let thumb_file = thumb_dir.join(format!("{}.jpg", hash));

        if !thumb_file.exists() {
            generate_video_thumb_atomic(target_path, &thumb_dir, &thumb_file, &hash);
        }

        if let Ok(bytes) = fs::read(&thumb_file) {
            write_binary_response(stream, "200 OK", "image/jpeg", &bytes, None);
            return;
        }
    }

    write_http_response(stream, "404 Not Found", r#"{"error":"Thumbnail unavailable"}"#);
}

fn serve_media(stream: &mut TcpStream, target_path: &str, range_header: Option<&str>) {
    let path = Path::new(target_path);
    if !path.exists() || !path.is_file() {
        write_http_response(stream, "404 Not Found", r#"{"error":"File not found"}"#);
        return;
    }

    let ext = path
        .extension()
        .map(|e| e.to_string_lossy().to_lowercase())
        .unwrap_or_default();
    let mime = mime_for_ext(&ext);

    let mut file = match File::open(path) {
        Ok(f) => f,
        Err(_) => {
            write_http_response(stream, "500 Internal Server Error", r#"{"error":"Open failed"}"#);
            return;
        }
    };

    let total_len = match file.metadata() {
        Ok(m) => m.len(),
        Err(_) => return,
    };

    if total_len == 0 {
        write_binary_response(stream, "200 OK", mime, &[], None);
        return;
    }

    const MAX_CHUNK: u64 = 4 * 1024 * 1024; // 4 MB chunks for video Range streaming

    if let Some(range) = range_header {
        if let Some(spec) = range.strip_prefix("bytes=") {
            let (start_s, end_s) = spec.split_once('-').unwrap_or((spec, ""));
            let start = start_s.trim().parse::<u64>().unwrap_or(0);
            if start < total_len {
                let requested_end = end_s
                    .trim()
                    .parse::<u64>()
                    .unwrap_or_else(|_| (start + MAX_CHUNK - 1).min(total_len - 1));
                let end = requested_end.min(total_len - 1).min(start + MAX_CHUNK - 1);
                let len = (end - start + 1) as usize;

                if file.seek(SeekFrom::Start(start)).is_ok() {
                    let mut buf = vec![0u8; len];
                    if file.read_exact(&mut buf).is_ok() {
                        let content_range = format!("bytes {}-{}/{}", start, end, total_len);
                        write_binary_response(
                            stream,
                            "206 Partial Content",
                            mime,
                            &buf,
                            Some(&content_range),
                        );
                        return;
                    }
                }
            }
        }
    }

    // Non-range request: cap single-shot read at 16 MB or stream directly
    if total_len <= 16 * 1024 * 1024 {
        let mut buf = Vec::with_capacity(total_len as usize);
        if file.read_to_end(&mut buf).is_ok() {
            write_binary_response(stream, "200 OK", mime, &buf, None);
        }
    } else {
        let end = (MAX_CHUNK - 1).min(total_len - 1);
        let mut buf = vec![0u8; (end + 1) as usize];
        if file.read_exact(&mut buf).is_ok() {
            let content_range = format!("bytes 0-{}/{}", end, total_len);
            write_binary_response(
                stream,
                "206 Partial Content",
                mime,
                &buf,
                Some(&content_range),
            );
        }
    }
}

fn write_binary_response(
    stream: &mut TcpStream,
    status: &str,
    content_type: &str,
    bytes: &[u8],
    content_range: Option<&str>,
) {
    let range_hdr = content_range
        .map(|r| format!("Content-Range: {}\r\n", r))
        .unwrap_or_default();

    let headers = format!(
        "HTTP/1.1 {}\r\nContent-Type: {}\r\nAccept-Ranges: bytes\r\n{}Access-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: POST, GET, OPTIONS\r\nAccess-Control-Allow-Headers: Content-Type, Range\r\nAccess-Control-Expose-Headers: Content-Range, Content-Length, Accept-Ranges\r\nCache-Control: max-age=3600\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        status,
        content_type,
        range_hdr,
        bytes.len()
    );
    let _ = stream.write_all(headers.as_bytes());
    let _ = stream.write_all(bytes);
    let _ = stream.flush();
}

fn send_response<T: Serialize>(
    stdout: &mut io::Stdout,
    id: Option<String>,
    res: Result<T, String>,
) {
    let resp = match res {
        Ok(data) => JsonRpcResponse {
            id,
            result: Some(data),
            error: None,
        },
        Err(err) => JsonRpcResponse {
            id,
            result: None,
            error: Some(err),
        },
    };
    let _ = writeln!(stdout, "{}", serde_json::to_string(&resp).unwrap());
    let _ = stdout.flush();
}

pub(crate) fn get_disk_stats() -> Vec<DiskStats> {
    let disks = Disks::new_with_refreshed_list();
    let mut stats = Vec::new();

    for disk in disks.iter() {
        let total = disk.total_space();
        let available = disk.available_space();
        let used = total.saturating_sub(available);
        let usage_pct = if total > 0 {
            (used as f32 / total as f32) * 100.0
        } else {
            0.0
        };
        let mount_point = disk.mount_point().to_string_lossy().to_string();
        let file_system = disk.file_system().to_string_lossy().to_string();
        let profile = fs_utils::classify_drive_profile(
            mount_point.clone(),
            disk.kind(),
            disk.is_removable(),
            file_system,
            disk.is_read_only(),
        );

        stats.push(DiskStats {
            name: disk.name().to_string_lossy().to_string(),
            mount_point,
            total_space_bytes: total,
            available_space_bytes: available,
            used_space_bytes: used,
            human_total: format_bytes(total),
            human_available: format_bytes(available),
            human_used: format_bytes(used),
            usage_percentage: usage_pct,
            kind: profile.kind,
            is_removable: profile.is_removable,
            file_system: profile.file_system,
            is_read_only: profile.is_read_only,
            recommended_workers: profile.recommended_workers,
            drive_badge: profile.drive_badge,
        });
    }

    let os_drive = std::env::var("SystemDrive")
        .unwrap_or_else(|_| "C:".to_string())
        .trim()
        .trim_end_matches(['\\', '/'])
        .to_lowercase();

    stats.sort_by(|a, b| {
        let rank = |d: &DiskStats| -> u8 {
            let m = d
                .mount_point
                .trim()
                .trim_end_matches(['\\', '/'])
                .to_lowercase();
            if m == os_drive {
                0
            } else if !d.is_removable && d.kind == "SSD" {
                1
            } else if !d.is_removable {
                2
            } else {
                3
            }
        };
        rank(a)
            .cmp(&rank(b))
            .then_with(|| a.mount_point.to_lowercase().cmp(&b.mount_point.to_lowercase()))
    });

    stats
}

mod dirs_sys {
    use std::path::PathBuf;

    pub fn download_dir() -> Option<PathBuf> {
        user_subdir("Downloads")
    }

    pub fn user_subdir(folder: &str) -> Option<PathBuf> {
        if let Ok(user_profile) = std::env::var("USERPROFILE") {
            let p = PathBuf::from(user_profile).join(folder);
            if p.exists() {
                return Some(p);
            }
        }
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{Duration, Instant};

    #[test]
    fn test_disk_stats_populates_drive_profiles() {
        let stats = get_disk_stats();
        assert!(!stats.is_empty());
        for d in &stats {
            assert!(!d.mount_point.is_empty());
            assert!(d.recommended_workers >= 1);
            assert!(!d.kind.is_empty());
            assert!(!d.drive_badge.is_empty());
        }
    }

    #[test]
    fn test_async_scan_lifecycle_complete_cancel_and_eviction() {
        let base = std::env::temp_dir().join(format!("rapih_main_scan_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&base).unwrap();
        fs::write(base.join("junk.tmp"), vec![1u8; 1024]).unwrap();

        // 1. Start async scan via RPC dispatch
        let start_val = dispatch_rpc(
            "start_scan",
            Some(serde_json::json!({
                "targets": [base.to_string_lossy().to_string()],
                "include_duplicates": false,
            })),
        )
        .unwrap();
        let start_resp: StartScanResponse = serde_json::from_value(start_val).unwrap();
        assert!(!start_resp.job_id.is_empty());

        // Poll until completed
        let deadline = Instant::now() + Duration::from_secs(10);
        let final_status: ScanJobStatus = loop {
            let val = dispatch_rpc(
                "scan_status",
                Some(serde_json::json!({ "job_id": start_resp.job_id })),
            )
            .unwrap();
            let st: ScanJobStatus = serde_json::from_value(val).unwrap();
            if st.status != "running" {
                break st;
            }
            assert!(Instant::now() < deadline, "async scan timed out");
            thread::sleep(Duration::from_millis(20));
        };

        assert_eq!(final_status.status, "completed");
        assert_eq!(final_status.progress, 1.0);
        let result = final_status.result.unwrap();
        assert!(result.items.iter().any(|i| i.filename == "junk.tmp"));

        // 2. Cancel lifecycle: create a larger tree so cancel runs while active, and verify unknown job returns cancelled=false
        let unknown_cancel: CancelScanResponse = serde_json::from_value(
            dispatch_rpc(
                "cancel_scan",
                Some(serde_json::json!({ "job_id": "non_existent_job" })),
            )
            .unwrap(),
        )
        .unwrap();
        assert!(!unknown_cancel.cancelled);

        let cancel_tree = base.join("cancel_tree");
        for i in 0..25 {
            let sub = cancel_tree.join(format!("dir_{}", i));
            fs::create_dir_all(&sub).unwrap();
            for j in 0..10 {
                fs::write(sub.join(format!("f_{}.tmp", j)), vec![7u8; 4096]).unwrap();
            }
        }
        let start_cancel_val = dispatch_rpc(
            "start_scan",
            Some(serde_json::json!({
                "targets": [cancel_tree.to_string_lossy().to_string()],
                "include_duplicates": true,
            })),
        )
        .unwrap();
        let cancel_job: StartScanResponse = serde_json::from_value(start_cancel_val).unwrap();
        let cancel_resp: CancelScanResponse = serde_json::from_value(
            dispatch_rpc(
                "cancel_scan",
                Some(serde_json::json!({ "job_id": cancel_job.job_id })),
            )
            .unwrap(),
        )
        .unwrap();
        // Wait for background thread to wind down
        let deadline_c = Instant::now() + Duration::from_secs(10);
        let cancel_status: ScanJobStatus = loop {
            let st: ScanJobStatus = serde_json::from_value(
                dispatch_rpc(
                    "scan_status",
                    Some(serde_json::json!({ "job_id": cancel_job.job_id })),
                )
                .unwrap(),
            )
            .unwrap();
            if st.status != "running" {
                break st;
            }
            assert!(Instant::now() < deadline_c);
            thread::sleep(Duration::from_millis(15));
        };
        if cancel_resp.cancelled {
            assert_eq!(cancel_status.status, "cancelled");
        } else {
            assert_eq!(cancel_status.status, "completed");
        }

        // 3. Eviction when >8 finished jobs accumulate
        for _ in 0..10 {
            let s: StartScanResponse = serde_json::from_value(
                dispatch_rpc(
                    "start_scan",
                    Some(serde_json::json!({
                        "targets": [base.to_string_lossy().to_string()],
                        "include_duplicates": false,
                    })),
                )
                .unwrap(),
            )
            .unwrap();
            let dl = Instant::now() + Duration::from_secs(10);
            loop {
                let st: ScanJobStatus = serde_json::from_value(
                    dispatch_rpc(
                        "scan_status",
                        Some(serde_json::json!({ "job_id": s.job_id })),
                    )
                    .unwrap(),
                )
                .unwrap();
                if st.status != "running" {
                    break;
                }
                assert!(Instant::now() < dl);
                thread::sleep(Duration::from_millis(15));
            }
        }

        let stored_count = scan_jobs().lock().unwrap().len();
        assert!(stored_count <= MAX_STORED_FINISHED_JOBS);

        // 4. Verify thumb cache directory lives under LOCALAPPDATA\RapihEuy\thumbs when LOCALAPPDATA is set
        if let Ok(local_app) = std::env::var("LOCALAPPDATA") {
            let expected = PathBuf::from(local_app).join("RapihEuy").join("thumbs");
            assert_eq!(get_thumb_cache_dir(), expected);
        }

        // 5. Verify list_quarantine_vaults RPC returns at least one recommended non-removable vault
        let vaults_val = dispatch_rpc(
            "list_quarantine_vaults",
            Some(serde_json::json!({ "source_paths": [r"C:\Temp\sample.tmp"] })),
        )
        .unwrap();
        let vaults: Vec<models::QuarantineVaultOption> =
            serde_json::from_value(vaults_val).unwrap();
        assert!(!vaults.is_empty());
        assert!(vaults.iter().any(|v| v.recommended && !v.is_removable));

        let _ = fs::remove_dir_all(&base);
    }
}
