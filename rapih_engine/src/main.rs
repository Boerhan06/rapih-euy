mod fs_utils;
mod models;
mod organizer;
mod quarantine;
mod relocator;
mod scanner;

use models::{format_bytes, ApiResponse, DiskStats, OrganizePlanItem};
use organizer::Organizer;
use quarantine::QuarantineManager;
use relocator::{RelocateMoveItem, Relocator};
use scanner::Scanner;
use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::io::{self, BufRead, BufReader, Read, Seek, SeekFrom, Write};
use std::net::{TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::thread;
use sysinfo::Disks;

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
fn dispatch_rpc(method: &str, params: Option<serde_json::Value>) -> Result<serde_json::Value, String> {
    match method {
        "ping" => Ok(serde_json::Value::String("pong".to_string())),
        "disk_info" => {
            let stats = get_disk_stats();
            serde_json::to_value(stats).map_err(|e| e.to_string())
        }
        "scan_recommendations" => {
            let targets: Option<Vec<PathBuf>> = params
                .and_then(|p| p.get("targets").cloned())
                .and_then(|v| serde_json::from_value::<Vec<String>>(v).ok())
                .map(|v| v.into_iter().map(PathBuf::from).collect());

            let result = Scanner::scan_recommendations(targets);
            serde_json::to_value(result).map_err(|e| e.to_string())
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
                .and_then(|p| p.get("items").cloned())
                .and_then(|v| serde_json::from_value::<Vec<OrganizePlanItem>>(v).ok())
                .ok_or_else(|| "Missing 'items' parameter".to_string())?;

            let count = Organizer::execute_plan(&items).map_err(|e| e.to_string())?;
            serde_json::to_value(count).map_err(|e| e.to_string())
        }
        "quarantine_files" => {
            let files = params
                .and_then(|p| p.get("files").cloned())
                .and_then(|v| serde_json::from_value::<Vec<String>>(v).ok())
                .ok_or_else(|| "Missing 'files' parameter".to_string())?;

            let entries = QuarantineManager::quarantine_files(&files, None).map_err(|e| e.to_string())?;
            serde_json::to_value(entries).map_err(|e| e.to_string())
        }
        "list_quarantine" => {
            let index = QuarantineManager::load_index();
            serde_json::to_value(index).map_err(|e| e.to_string())
        }
        "restore_files" => {
            let ids = params
                .and_then(|p| p.get("ids").cloned())
                .and_then(|v| serde_json::from_value::<Vec<String>>(v).ok())
                .ok_or_else(|| "Missing 'ids' parameter".to_string())?;

            let count = QuarantineManager::restore_files(&ids).map_err(|e| e.to_string())?;
            serde_json::to_value(count).map_err(|e| e.to_string())
        }
        "purge_files" => {
            let ids = params
                .and_then(|p| p.get("ids").cloned())
                .and_then(|v| serde_json::from_value::<Vec<String>>(v).ok())
                .ok_or_else(|| "Missing 'ids' parameter".to_string())?;

            let count = QuarantineManager::purge_files(&ids).map_err(|e| e.to_string())?;
            serde_json::to_value(count).map_err(|e| e.to_string())
        }
        "delete_files" => {
            let files = params
                .and_then(|p| p.get("files").cloned())
                .and_then(|v| serde_json::from_value::<Vec<String>>(v).ok())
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
                .and_then(|p| p.get("items").cloned())
                .and_then(|v| serde_json::from_value::<Vec<RelocateMoveItem>>(v).ok())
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
                .and_then(|p| p.get("ids").cloned())
                .and_then(|v| serde_json::from_value::<Vec<String>>(v).ok())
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
        unknown => Err(format!("Unknown method: {}", unknown)),
    }
}

fn resolve_organizer_dir(requested: Option<&str>) -> PathBuf {
    match requested.map(|s| s.trim()).filter(|s| !s.is_empty()) {
        Some("downloads") | None => dirs_sys::download_dir().unwrap_or_else(|| PathBuf::from(".")),
        Some("desktop") => dirs_sys::user_subdir("Desktop").unwrap_or_else(|| PathBuf::from(".")),
        Some("documents") => dirs_sys::user_subdir("Documents").unwrap_or_else(|| PathBuf::from(".")),
        Some(custom) => PathBuf::from(custom),
    }
}

fn handle_cli_command(cmd: &str, payload: Option<&str>) {
    let params = match (cmd, payload) {
        ("scan_recommendations", Some(p)) => Some(
            serde_json::from_str::<serde_json::Value>(p)
                .map(|v| if v.is_array() { serde_json::json!({ "targets": v }) } else { v })
                .unwrap_or_else(|_| serde_json::json!({ "targets": [p] })),
        ),
        ("scan_organizer", Some(p)) => Some(
            serde_json::from_str::<serde_json::Value>(p)
                .unwrap_or_else(|_| serde_json::json!({ "path": p })),
        ),
        ("execute_organize" | "execute_relocate", Some(p)) => serde_json::from_str::<serde_json::Value>(p)
            .ok()
            .map(|v| if v.is_array() { serde_json::json!({ "items": v }) } else { v }),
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
        ("restore_files" | "purge_files" | "restore_relocated", Some(p)) => serde_json::from_str::<serde_json::Value>(p)
            .ok()
            .map(|v| if v.is_array() { serde_json::json!({ "ids": v }) } else { v }),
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

    // Videos: generate and cache 320px JPEG thumbnail using ffmpeg
    if matches!(ext.as_str(), "mp4" | "mov" | "mkv" | "avi" | "webm" | "m4v") {
        let thumb_dir = std::env::temp_dir().join("rapih_thumbs");
        let _ = fs::create_dir_all(&thumb_dir);
        let hash = blake3::hash(target_path.as_bytes()).to_hex();
        let thumb_file = thumb_dir.join(format!("{}.jpg", hash));

        if !thumb_file.exists() {
            let thumb_str = thumb_file.to_string_lossy().to_string();
            let ok_1s = Command::new("ffmpeg")
                .args([
                    "-y",
                    "-ss",
                    "00:00:01",
                    "-i",
                    target_path,
                    "-frames:v",
                    "1",
                    "-vf",
                    "scale=320:-1",
                    "-q:v",
                    "5",
                    &thumb_str,
                ])
                .output()
                .map(|o| o.status.success())
                .unwrap_or(false);

            if !ok_1s || !thumb_file.exists() {
                let _ = Command::new("ffmpeg")
                    .args([
                        "-y",
                        "-ss",
                        "00:00:00",
                        "-i",
                        target_path,
                        "-frames:v",
                        "1",
                        "-vf",
                        "scale=320:-1",
                        "-q:v",
                        "5",
                        &thumb_str,
                    ])
                    .output();
            }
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

fn get_disk_stats() -> Vec<DiskStats> {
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

        stats.push(DiskStats {
            name: disk.name().to_string_lossy().to_string(),
            mount_point: disk.mount_point().to_string_lossy().to_string(),
            total_space_bytes: total,
            available_space_bytes: available,
            used_space_bytes: used,
            human_total: format_bytes(total),
            human_available: format_bytes(available),
            human_used: format_bytes(used),
            usage_percentage: usage_pct,
        });
    }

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
