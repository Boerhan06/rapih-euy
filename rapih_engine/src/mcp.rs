use crate::fs_utils;
use crate::models::OrganizePlanItem;
use crate::organizer::Organizer;
use crate::quarantine::QuarantineManager;
use crate::relocator::{RelocateMoveItem, Relocator};
use crate::scanner::Scanner;
use serde_json::{json, Map, Value};
use std::fs;
use std::io::{self, BufRead, Write};
use std::path::{Path, PathBuf};

const SERVER_NAME: &str = "rapih-euy";
const SERVER_VERSION: &str = "0.1.0";
const DEFAULT_PROTOCOL_VERSION: &str = "2024-11-05";
const DEFAULT_SCAN_LIMIT: usize = 50;
const MAX_SCAN_LIMIT: usize = 200;

struct McpToolDef {
    name: &'static str,
    description: &'static str,
    read_only: bool,
    destructive: bool,
    input_schema: Value,
}

fn mcp_tool_definitions() -> Vec<McpToolDef> {
    vec![
        McpToolDef {
            name: "disk_info",
            description: "List all mounted SSD, HDD, and USB Flash drives with free/used space, filesystem, and adaptive concurrency workers.",
            read_only: true,
            destructive: false,
            input_schema: json!({
                "type": "object",
                "properties": {},
                "additionalProperties": false
            }),
        },
        McpToolDef {
            name: "scan_storage",
            description: "Scan selected drive(s) or folder(s) for cleanable junk, caches, large files, archives, old installers, empty folders, and duplicates.",
            read_only: true,
            destructive: false,
            input_schema: json!({
                "type": "object",
                "properties": {
                    "targets": {
                        "type": "array",
                        "items": { "type": "string" },
                        "description": "Optional drive roots or folder paths to scan. Defaults to user directories when omitted."
                    },
                    "include_duplicates": {
                        "type": "boolean",
                        "default": true,
                        "description": "Whether to compute content hashes to detect duplicate files."
                    },
                    "limit": {
                        "type": "integer",
                        "minimum": 1,
                        "maximum": MAX_SCAN_LIMIT,
                        "default": DEFAULT_SCAN_LIMIT,
                        "description": "Maximum number of item entries returned in the items array (summary totals remain complete)."
                    }
                },
                "additionalProperties": false
            }),
        },
        McpToolDef {
            name: "scan_organizer",
            description: "Preview auto-organization plan for 'downloads', 'desktop', 'documents', or a custom folder path.",
            read_only: true,
            destructive: false,
            input_schema: json!({
                "type": "object",
                "properties": {
                    "path": {
                        "type": "string",
                        "description": "Folder preset ('downloads', 'desktop', 'documents') or custom folder path. Defaults to 'downloads'."
                    }
                },
                "additionalProperties": false
            }),
        },
        McpToolDef {
            name: "scan_relocate",
            description: "Scan heavy C: apps, dev caches, and large files eligible for relocation to a fixed internal non-C NTFS drive.",
            read_only: true,
            destructive: false,
            input_schema: json!({
                "type": "object",
                "properties": {
                    "dest_root": {
                        "type": "string",
                        "description": "Optional destination root folder on a fixed internal non-C NTFS drive (e.g. D:\\RapihMoved)."
                    }
                },
                "additionalProperties": false
            }),
        },
        McpToolDef {
            name: "list_quarantine",
            description: "List all files currently stored in Rapih Euy quarantine vaults.",
            read_only: true,
            destructive: false,
            input_schema: json!({
                "type": "object",
                "properties": {},
                "additionalProperties": false
            }),
        },
        McpToolDef {
            name: "list_quarantine_vaults",
            description: "List available quarantine vault locations and whether each frees source disk space.",
            read_only: true,
            destructive: false,
            input_schema: json!({
                "type": "object",
                "properties": {
                    "source_paths": {
                        "type": "array",
                        "items": { "type": "string" },
                        "description": "Optional source file paths used to compute whether each vault frees source drive space."
                    }
                },
                "additionalProperties": false
            }),
        },
        McpToolDef {
            name: "list_relocated",
            description: "List previously relocated folders/apps (with NTFS junctions) that can be restored.",
            read_only: true,
            destructive: false,
            input_schema: json!({
                "type": "object",
                "properties": {},
                "additionalProperties": false
            }),
        },
        McpToolDef {
            name: "quarantine_files",
            description: "Move specified files/folders safely into a Rapih Euy quarantine vault.",
            read_only: false,
            destructive: false,
            input_schema: json!({
                "type": "object",
                "properties": {
                    "files": {
                        "type": "array",
                        "items": { "type": "string" },
                        "minItems": 1,
                        "description": "Absolute paths of files or folders to move into quarantine."
                    },
                    "vault_root": {
                        "type": "string",
                        "description": "Optional quarantine vault directory path."
                    }
                },
                "required": ["files"],
                "additionalProperties": false
            }),
        },
        McpToolDef {
            name: "restore_quarantine",
            description: "Restore quarantined entries back to their original paths.",
            read_only: false,
            destructive: false,
            input_schema: json!({
                "type": "object",
                "properties": {
                    "ids": {
                        "type": "array",
                        "items": { "type": "string" },
                        "minItems": 1,
                        "description": "Quarantine entry IDs to restore."
                    }
                },
                "required": ["ids"],
                "additionalProperties": false
            }),
        },
        McpToolDef {
            name: "delete_files_permanently",
            description: "Permanently delete files/folders (irreversible). Requires confirm: true.",
            read_only: false,
            destructive: true,
            input_schema: json!({
                "type": "object",
                "properties": {
                    "files": {
                        "type": "array",
                        "items": { "type": "string" },
                        "minItems": 1,
                        "description": "Absolute paths of files or folders to delete permanently."
                    },
                    "confirm": {
                        "type": "boolean",
                        "description": "Must be explicitly set to true to confirm irreversible deletion."
                    }
                },
                "required": ["files", "confirm"],
                "additionalProperties": false
            }),
        },
        McpToolDef {
            name: "purge_quarantine",
            description: "Permanently purge items from quarantine (irreversible). Requires confirm: true.",
            read_only: false,
            destructive: true,
            input_schema: json!({
                "type": "object",
                "properties": {
                    "ids": {
                        "type": "array",
                        "items": { "type": "string" },
                        "minItems": 1,
                        "description": "Quarantine entry IDs to permanently purge."
                    },
                    "confirm": {
                        "type": "boolean",
                        "description": "Must be explicitly set to true to confirm irreversible purge."
                    }
                },
                "required": ["ids", "confirm"],
                "additionalProperties": false
            }),
        },
        McpToolDef {
            name: "execute_organize",
            description: "Execute a file organization plan returned by scan_organizer.",
            read_only: false,
            destructive: false,
            input_schema: json!({
                "type": "object",
                "properties": {
                    "items": {
                        "type": "array",
                        "items": {
                            "type": "object",
                            "properties": {
                                "source_path": { "type": "string" },
                                "filename": { "type": "string" },
                                "target_folder_name": { "type": "string" },
                                "target_path": { "type": "string" },
                                "category": { "type": "string" },
                                "size_bytes": { "type": "integer" },
                                "human_size": { "type": "string" }
                            },
                            "required": ["source_path", "filename", "target_folder_name", "target_path", "category", "size_bytes", "human_size"]
                        },
                        "description": "OrganizePlanItem entries to execute."
                    }
                },
                "required": ["items"],
                "additionalProperties": false
            }),
        },
        McpToolDef {
            name: "execute_relocate",
            description: "Relocate C: folders/files to a fixed internal non-C NTFS drive with optional NTFS junction & PATH sync.",
            read_only: false,
            destructive: false,
            input_schema: json!({
                "type": "object",
                "properties": {
                    "items": {
                        "type": "array",
                        "items": {
                            "type": "object",
                            "properties": {
                                "source_path": { "type": "string" },
                                "target_path": { "type": "string" },
                                "is_dir": { "type": "boolean" },
                                "auto_link_path": { "type": "boolean" },
                                "env_var_name": { "type": ["string", "null"] }
                            },
                            "required": ["source_path", "target_path", "is_dir", "auto_link_path"]
                        },
                        "description": "RelocateMoveItem entries to execute."
                    }
                },
                "required": ["items"],
                "additionalProperties": false
            }),
        },
        McpToolDef {
            name: "restore_relocated",
            description: "Restore relocated folders/files back to their original location.",
            read_only: false,
            destructive: false,
            input_schema: json!({
                "type": "object",
                "properties": {
                    "ids": {
                        "type": "array",
                        "items": { "type": "string" },
                        "minItems": 1,
                        "description": "Relocated record IDs to restore."
                    }
                },
                "required": ["ids"],
                "additionalProperties": false
            }),
        },
    ]
}

fn jsonrpc_result(id: Value, result: Value) -> Value {
    json!({
        "jsonrpc": "2.0",
        "id": id,
        "result": result,
    })
}

fn jsonrpc_error(id: Value, code: i64, message: impl Into<String>) -> Value {
    json!({
        "jsonrpc": "2.0",
        "id": id,
        "error": {
            "code": code,
            "message": message.into(),
        }
    })
}

/// Runs the MCP JSON-RPC 2.0 stdio server loop until stdin closes.
pub fn run_mcp_stdio_server() {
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

        let req: Value = match serde_json::from_str(trimmed) {
            Ok(v) => v,
            Err(e) => {
                let err_resp = jsonrpc_error(Value::Null, -32700, format!("Parse error: {}", e));
                let _ = writeln!(stdout, "{}", err_resp);
                let _ = stdout.flush();
                continue;
            }
        };

        if let Some(resp) = handle_mcp_request(&req) {
            let _ = writeln!(stdout, "{}", resp);
            let _ = stdout.flush();
        }
    }
}

/// Dispatches a single MCP JSON-RPC 2.0 request object.
/// Returns `None` for notifications (requests without `"id"` or notification methods).
pub fn handle_mcp_request(req: &Value) -> Option<Value> {
    let method = req.get("method").and_then(|v| v.as_str());
    if matches!(
        method,
        Some("notifications/initialized") | Some("notifications/cancelled")
    ) {
        return None;
    }

    let id = req.get("id")?.clone();
    let Some(method) = method else {
        return Some(jsonrpc_error(id, -32600, "Invalid Request: missing method"));
    };
    let params = req.get("params");

    match method {
        "initialize" => {
            let protocol_version = params
                .and_then(|p| p.get("protocolVersion"))
                .and_then(|v| v.as_str())
                .filter(|s| !s.trim().is_empty())
                .unwrap_or(DEFAULT_PROTOCOL_VERSION);

            Some(jsonrpc_result(
                id,
                json!({
                    "protocolVersion": protocol_version,
                    "capabilities": {
                        "tools": {
                            "listChanged": false
                        }
                    },
                    "serverInfo": {
                        "name": SERVER_NAME,
                        "version": SERVER_VERSION
                    }
                }),
            ))
        }
        "ping" => Some(jsonrpc_result(id, json!({}))),
        "tools/list" => {
            let tools: Vec<Value> = mcp_tool_definitions()
                .into_iter()
                .map(|t| {
                    json!({
                        "name": t.name,
                        "description": t.description,
                        "inputSchema": t.input_schema,
                        "annotations": {
                            "readOnlyHint": t.read_only,
                            "destructiveHint": t.destructive
                        }
                    })
                })
                .collect();

            Some(jsonrpc_result(id, json!({ "tools": tools })))
        }
        "tools/call" => {
            let Some(name) = params
                .and_then(|p| p.get("name"))
                .and_then(|v| v.as_str())
                .filter(|s| !s.trim().is_empty())
            else {
                return Some(jsonrpc_error(id, -32602, "Invalid params: missing tool name"));
            };

            let arguments = params.and_then(|p| p.get("arguments"));
            let (text, is_error) = match execute_mcp_tool(name, arguments) {
                Ok(val) => (
                    serde_json::to_string(&val).unwrap_or_else(|_| "{}".to_string()),
                    false,
                ),
                Err(err) => (json!({ "error": err }).to_string(), true),
            };

            Some(jsonrpc_result(
                id,
                json!({
                    "content": [{
                        "type": "text",
                        "text": text
                    }],
                    "isError": is_error
                }),
            ))
        }
        other => Some(jsonrpc_error(
            id,
            -32601,
            format!("Method not found: {}", other),
        )),
    }
}

fn require_string_list(args: Option<&Value>, field: &str) -> Result<Vec<String>, String> {
    let list = args
        .and_then(|a| a.get(field))
        .and_then(|v| serde_json::from_value::<Vec<String>>(v.clone()).ok())
        .ok_or_else(|| format!("Missing or invalid '{}' array parameter", field))?;

    if list.is_empty() {
        return Err(format!("'{}' must contain at least one item", field));
    }
    Ok(list)
}

fn require_confirm(args: Option<&Value>, action: &str) -> Result<(), String> {
    let confirmed = args
        .and_then(|a| a.get("confirm"))
        .and_then(|v| v.as_bool())
        .unwrap_or(false);

    if !confirmed {
        return Err(format!(
            "Destructive action '{}' requires explicit confirmation: pass \"confirm\": true.",
            action
        ));
    }
    Ok(())
}

fn execute_mcp_tool(name: &str, args: Option<&Value>) -> Result<Value, String> {
    match name {
        "disk_info" => {
            let stats = crate::get_disk_stats();
            serde_json::to_value(stats).map_err(|e| e.to_string())
        }
        "scan_storage" => {
            let targets: Option<Vec<PathBuf>> = args
                .and_then(|a| a.get("targets"))
                .and_then(|v| serde_json::from_value::<Vec<String>>(v.clone()).ok())
                .filter(|v| !v.is_empty())
                .map(|v| v.into_iter().map(PathBuf::from).collect());

            let include_duplicates = args
                .and_then(|a| a.get("include_duplicates"))
                .and_then(|v| v.as_bool())
                .unwrap_or(true);

            let limit = args
                .and_then(|a| a.get("limit"))
                .and_then(|v| v.as_u64())
                .map(|n| (n as usize).clamp(1, MAX_SCAN_LIMIT))
                .unwrap_or(DEFAULT_SCAN_LIMIT);

            let mut result = Scanner::scan_recommendations_with_progress(
                targets,
                include_duplicates,
                None,
                |_| {},
            );
            result.items.truncate(limit);
            serde_json::to_value(result).map_err(|e| e.to_string())
        }
        "scan_organizer" => {
            let requested = args.and_then(|a| a.get("path")).and_then(|v| v.as_str());
            let target_dir = crate::resolve_organizer_dir(requested);
            let result = Organizer::plan_organization(&target_dir);
            serde_json::to_value(result).map_err(|e| e.to_string())
        }
        "scan_relocate" => {
            let dest_root = args
                .and_then(|a| a.get("dest_root"))
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty());
            let result = Relocator::scan_candidates(dest_root);
            serde_json::to_value(result).map_err(|e| e.to_string())
        }
        "list_quarantine" => {
            let index = QuarantineManager::load_index();
            serde_json::to_value(index).map_err(|e| e.to_string())
        }
        "list_quarantine_vaults" => {
            let source_paths: Vec<String> = args
                .and_then(|a| a.get("source_paths"))
                .and_then(|v| serde_json::from_value::<Vec<String>>(v.clone()).ok())
                .unwrap_or_default();
            let vaults = QuarantineManager::list_vaults(&source_paths);
            serde_json::to_value(vaults).map_err(|e| e.to_string())
        }
        "list_relocated" => {
            let history = Relocator::list_history();
            serde_json::to_value(history).map_err(|e| e.to_string())
        }
        "quarantine_files" => {
            let files = require_string_list(args, "files")?;
            let vault_root = args
                .and_then(|a| a.get("vault_root"))
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty());
            let entries = QuarantineManager::quarantine_files(&files, None, vault_root)
                .map_err(|e| e.to_string())?;
            serde_json::to_value(entries).map_err(|e| e.to_string())
        }
        "restore_quarantine" => {
            let ids = require_string_list(args, "ids")?;
            let restored_count =
                QuarantineManager::restore_files(&ids).map_err(|e| e.to_string())?;
            Ok(json!({ "restored_count": restored_count }))
        }
        "delete_files_permanently" => {
            require_confirm(args, "delete_files_permanently")?;
            let files = require_string_list(args, "files")?;
            let result = QuarantineManager::delete_files_directly(&files);
            serde_json::to_value(result).map_err(|e| e.to_string())
        }
        "purge_quarantine" => {
            require_confirm(args, "purge_quarantine")?;
            let ids = require_string_list(args, "ids")?;
            let purged_count = QuarantineManager::purge_files(&ids).map_err(|e| e.to_string())?;
            Ok(json!({ "purged_count": purged_count }))
        }
        "execute_organize" => {
            let items = args
                .and_then(|a| a.get("items"))
                .and_then(|v| serde_json::from_value::<Vec<OrganizePlanItem>>(v.clone()).ok())
                .ok_or_else(|| "Missing or invalid 'items' parameter".to_string())?;
            let moved_count = Organizer::execute_plan(&items).map_err(|e| e.to_string())?;
            Ok(json!({ "moved_count": moved_count }))
        }
        "execute_relocate" => {
            let items = args
                .and_then(|a| a.get("items"))
                .and_then(|v| serde_json::from_value::<Vec<RelocateMoveItem>>(v.clone()).ok())
                .ok_or_else(|| "Missing or invalid 'items' parameter".to_string())?;
            let result = Relocator::execute_relocation(&items);
            serde_json::to_value(result).map_err(|e| e.to_string())
        }
        "restore_relocated" => {
            let ids = require_string_list(args, "ids")?;
            let restored_count = Relocator::restore_relocated(&ids)?;
            Ok(json!({ "restored_count": restored_count }))
        }
        unknown => Err(format!("Unknown MCP tool: {}", unknown)),
    }
}

fn clean_path_string(path: &Path) -> String {
    let raw = path.to_string_lossy().to_string();
    raw.strip_prefix(r"\\?\")
        .map(str::to_string)
        .unwrap_or(raw)
}

fn normalize_exe_for_compare(raw: &str) -> String {
    let trimmed = raw
        .trim()
        .trim_start_matches(r"\\?\")
        .replace('/', "\\");
    #[cfg(windows)]
    {
        trimmed.to_lowercase()
    }
    #[cfg(not(windows))]
    {
        trimmed
    }
}

fn current_exe_path() -> PathBuf {
    std::env::current_exe().unwrap_or_else(|_| PathBuf::from("rapih_engine.exe"))
}

fn antigravity_config_path() -> Result<PathBuf, String> {
    let home = std::env::var("USERPROFILE")
        .or_else(|_| std::env::var("HOME"))
        .map_err(|_| "Could not resolve USERPROFILE / HOME directory".to_string())?;
    Ok(PathBuf::from(home)
        .join(".gemini")
        .join("config")
        .join("mcp_config.json"))
}

fn build_config_snippet(exe_str: &str) -> String {
    let snippet = json!({
        "mcpServers": {
            SERVER_NAME: {
                "command": exe_str,
                "args": ["--mcp"]
            }
        }
    });
    serde_json::to_string_pretty(&snippet).unwrap_or_else(|_| snippet.to_string())
}

fn get_mcp_status_for_path(config_path: &Path, exe_path: &Path) -> Value {
    let exe_str = clean_path_string(exe_path);
    let config_str = clean_path_string(config_path);

    let (installed_in_antigravity, path_matches_current) = fs::read_to_string(config_path)
        .ok()
        .and_then(|raw| serde_json::from_str::<Value>(&raw).ok())
        .and_then(|root| root.get("mcpServers")?.get(SERVER_NAME).cloned())
        .map(|entry| {
            let cmd_matches = entry
                .get("command")
                .and_then(|v| v.as_str())
                .map(|cmd| normalize_exe_for_compare(cmd) == normalize_exe_for_compare(&exe_str))
                .unwrap_or(false);
            let args_match = entry
                .get("args")
                .and_then(|v| v.as_array())
                .map(|arr| {
                    arr.len() == 1 && arr[0].as_str().map(|s| s == "--mcp").unwrap_or(false)
                })
                .unwrap_or(false);
            (true, cmd_matches && args_match)
        })
        .unwrap_or((false, false));

    let tools: Vec<Value> = mcp_tool_definitions()
        .into_iter()
        .map(|t| {
            json!({
                "name": t.name,
                "description": t.description,
                "read_only": t.read_only,
                "destructive": t.destructive
            })
        })
        .collect();

    json!({
        "server_name": SERVER_NAME,
        "executable_path": exe_str,
        "args": ["--mcp"],
        "config_path": config_str,
        "installed_in_antigravity": installed_in_antigravity,
        "path_matches_current": path_matches_current,
        "config_snippet": build_config_snippet(&exe_str),
        "tools": tools
    })
}

/// Returns current MCP server metadata, Antigravity installation status, snippet, and tool catalog.
pub fn get_mcp_status() -> Value {
    let exe_path = current_exe_path();
    let config_path = antigravity_config_path()
        .unwrap_or_else(|_| PathBuf::from(".gemini").join("config").join("mcp_config.json"));
    get_mcp_status_for_path(&config_path, &exe_path)
}

fn read_or_init_config_object(config_path: &Path) -> Result<Map<String, Value>, String> {
    if !config_path.exists() {
        return Ok(Map::new());
    }
    let raw = fs::read_to_string(config_path)
        .map_err(|e| format!("Failed to read {}: {}", config_path.display(), e))?;
    if raw.trim().is_empty() {
        return Ok(Map::new());
    }
    let parsed: Value = serde_json::from_str(&raw)
        .map_err(|e| format!("Invalid JSON in {}: {}", config_path.display(), e))?;
    parsed
        .as_object()
        .cloned()
        .ok_or_else(|| format!("Expected JSON object in {}", config_path.display()))
}

fn write_config_object_atomic(config_path: &Path, root: &Map<String, Value>) -> Result<(), String> {
    let mut pretty = serde_json::to_string_pretty(&Value::Object(root.clone()))
        .map_err(|e| format!("Failed to serialize config: {}", e))?;
    pretty.push('\n');
    fs_utils::write_file_atomic(config_path, pretty.as_bytes())
        .map_err(|e| format!("Failed to write {}: {}", config_path.display(), e))
}

/// Installs or updates the `rapih-euy` MCP server entry in the specified config file,
/// preserving all existing keys and other `mcpServers` entries.
pub(crate) fn install_mcp_to_path(config_path: &Path, exe_path: &Path) -> Result<Value, String> {
    let mut root = read_or_init_config_object(config_path)?;
    let exe_str = clean_path_string(exe_path);

    let servers_val = root
        .entry("mcpServers".to_string())
        .or_insert_with(|| Value::Object(Map::new()));
    let servers = servers_val.as_object_mut().ok_or_else(|| {
        format!(
            "'mcpServers' in {} must be a JSON object",
            config_path.display()
        )
    })?;

    servers.insert(
        SERVER_NAME.to_string(),
        json!({
            "command": exe_str,
            "args": ["--mcp"]
        }),
    );

    write_config_object_atomic(config_path, &root)?;
    Ok(get_mcp_status_for_path(config_path, exe_path))
}

/// Removes the `rapih-euy` MCP server entry from the specified config file,
/// preserving all existing keys and other `mcpServers` entries.
pub(crate) fn uninstall_mcp_from_path(config_path: &Path) -> Result<Value, String> {
    let exe_path = current_exe_path();
    if config_path.exists() {
        let mut root = read_or_init_config_object(config_path)?;
        if let Some(servers_val) = root.get_mut("mcpServers") {
            let servers = servers_val.as_object_mut().ok_or_else(|| {
                format!(
                    "'mcpServers' in {} must be a JSON object",
                    config_path.display()
                )
            })?;
            if servers.remove(SERVER_NAME).is_some() {
                write_config_object_atomic(config_path, &root)?;
            }
        }
    }
    Ok(get_mcp_status_for_path(config_path, &exe_path))
}

/// Installs `rapih-euy` into Antigravity's global `%USERPROFILE%\.gemini\config\mcp_config.json`.
pub fn install_antigravity_mcp() -> Result<Value, String> {
    let config_path = antigravity_config_path()?;
    let exe_path = current_exe_path();
    install_mcp_to_path(&config_path, &exe_path)
}

/// Removes `rapih-euy` from Antigravity's global `%USERPROFILE%\.gemini\config\mcp_config.json`.
pub fn uninstall_antigravity_mcp() -> Result<Value, String> {
    let config_path = antigravity_config_path()?;
    uninstall_mcp_from_path(&config_path)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_mcp_initialize_and_tools_list() {
        let init_req = json!({
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": {
                "protocolVersion": "2025-03-26",
                "clientInfo": { "name": "test-client", "version": "1.0" }
            }
        });
        let init_resp = handle_mcp_request(&init_req).expect("initialize must return response");
        assert_eq!(init_resp["jsonrpc"], "2.0");
        assert_eq!(init_resp["id"], 1);
        assert_eq!(init_resp["result"]["protocolVersion"], "2025-03-26");
        assert_eq!(init_resp["result"]["serverInfo"]["name"], "rapih-euy");
        assert_eq!(init_resp["result"]["serverInfo"]["version"], "0.1.0");
        assert_eq!(init_resp["result"]["capabilities"]["tools"]["listChanged"], false);

        // Default protocolVersion when omitted
        let init_default = handle_mcp_request(&json!({
            "jsonrpc": "2.0",
            "id": "init-2",
            "method": "initialize"
        }))
        .unwrap();
        assert_eq!(init_default["result"]["protocolVersion"], "2024-11-05");

        // Notifications return None
        assert!(handle_mcp_request(&json!({
            "jsonrpc": "2.0",
            "method": "notifications/initialized"
        }))
        .is_none());
        assert!(handle_mcp_request(&json!({
            "jsonrpc": "2.0",
            "method": "notifications/cancelled"
        }))
        .is_none());

        // Ping returns {}
        let ping_resp = handle_mcp_request(&json!({
            "jsonrpc": "2.0",
            "id": 2,
            "method": "ping"
        }))
        .unwrap();
        assert_eq!(ping_resp["result"], json!({}));

        // tools/list returns all 14 tools with annotations and inputSchema
        let list_resp = handle_mcp_request(&json!({
            "jsonrpc": "2.0",
            "id": 3,
            "method": "tools/list"
        }))
        .unwrap();
        let tools = list_resp["result"]["tools"].as_array().unwrap();
        assert_eq!(tools.len(), 14);
        for tool in tools {
            assert!(tool["name"].as_str().is_some());
            assert!(tool["description"].as_str().is_some());
            assert!(tool["inputSchema"].is_object());
            assert!(tool["annotations"]["readOnlyHint"].is_boolean());
            assert!(tool["annotations"]["destructiveHint"].is_boolean());
        }
    }

    #[test]
    fn test_mcp_tool_call_disk_info_and_vaults() {
        let disk_resp = handle_mcp_request(&json!({
            "jsonrpc": "2.0",
            "id": 10,
            "method": "tools/call",
            "params": {
                "name": "disk_info",
                "arguments": {}
            }
        }))
        .unwrap();
        assert_eq!(disk_resp["result"]["isError"], false);
        let disk_text = disk_resp["result"]["content"][0]["text"].as_str().unwrap();
        let disks: Value = serde_json::from_str(disk_text).unwrap();
        assert!(disks.is_array());
        assert!(!disks.as_array().unwrap().is_empty());

        let vaults_resp = handle_mcp_request(&json!({
            "jsonrpc": "2.0",
            "id": 11,
            "method": "tools/call",
            "params": {
                "name": "list_quarantine_vaults",
                "arguments": {
                    "source_paths": ["C:\\Users\\Public\\dummy.tmp"]
                }
            }
        }))
        .unwrap();
        assert_eq!(vaults_resp["result"]["isError"], false);
        let vaults_text = vaults_resp["result"]["content"][0]["text"].as_str().unwrap();
        let vaults: Value = serde_json::from_str(vaults_text).unwrap();
        assert!(vaults.is_array());
    }

    #[test]
    fn test_mcp_destructive_tools_require_confirm() {
        let base = std::env::temp_dir().join(format!("rapih_mcp_confirm_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&base).unwrap();
        let sentinel = base.join("keep_me.txt");
        fs::write(&sentinel, b"important").unwrap();

        // Missing confirm
        let del_missing = handle_mcp_request(&json!({
            "jsonrpc": "2.0",
            "id": 20,
            "method": "tools/call",
            "params": {
                "name": "delete_files_permanently",
                "arguments": {
                    "files": [sentinel.to_string_lossy().to_string()]
                }
            }
        }))
        .unwrap();
        assert_eq!(del_missing["result"]["isError"], true);
        assert!(sentinel.exists(), "file must not be deleted without confirm");

        // confirm: false
        let del_false = handle_mcp_request(&json!({
            "jsonrpc": "2.0",
            "id": 21,
            "method": "tools/call",
            "params": {
                "name": "delete_files_permanently",
                "arguments": {
                    "files": [sentinel.to_string_lossy().to_string()],
                    "confirm": false
                }
            }
        }))
        .unwrap();
        assert_eq!(del_false["result"]["isError"], true);
        assert!(sentinel.exists(), "file must not be deleted with confirm: false");

        // purge_quarantine without confirm
        let purge_missing = handle_mcp_request(&json!({
            "jsonrpc": "2.0",
            "id": 22,
            "method": "tools/call",
            "params": {
                "name": "purge_quarantine",
                "arguments": {
                    "ids": ["fake-id-1"]
                }
            }
        }))
        .unwrap();
        assert_eq!(purge_missing["result"]["isError"], true);

        // purge_quarantine with confirm: false
        let purge_false = handle_mcp_request(&json!({
            "jsonrpc": "2.0",
            "id": 23,
            "method": "tools/call",
            "params": {
                "name": "purge_quarantine",
                "arguments": {
                    "ids": ["fake-id-1"],
                    "confirm": false
                }
            }
        }))
        .unwrap();
        assert_eq!(purge_false["result"]["isError"], true);

        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn test_mcp_config_install_preserves_existing_servers_and_uninstall() {
        let base = std::env::temp_dir().join(format!("rapih_mcp_cfg_{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&base).unwrap();

        let config_path = base.join("mcp_config.json");
        let fake_exe = base.join("rapih_engine.exe");

        // Seed existing config with another server and an extra top-level key
        let initial = json!({
            "extraSetting": true,
            "mcpServers": {
                "other-server": {
                    "command": "node",
                    "args": ["server.js"]
                }
            }
        });
        fs::write(&config_path, serde_json::to_string_pretty(&initial).unwrap()).unwrap();

        // Install
        let installed_status = install_mcp_to_path(&config_path, &fake_exe).unwrap();
        assert_eq!(installed_status["server_name"], "rapih-euy");
        assert_eq!(installed_status["installed_in_antigravity"], true);
        assert_eq!(installed_status["path_matches_current"], true);
        assert_eq!(installed_status["tools"].as_array().unwrap().len(), 14);

        let on_disk: Value =
            serde_json::from_str(&fs::read_to_string(&config_path).unwrap()).unwrap();
        assert_eq!(on_disk["extraSetting"], true);
        assert_eq!(on_disk["mcpServers"]["other-server"]["command"], "node");
        assert_eq!(
            on_disk["mcpServers"]["rapih-euy"]["command"],
            clean_path_string(&fake_exe)
        );
        assert_eq!(on_disk["mcpServers"]["rapih-euy"]["args"], json!(["--mcp"]));

        // Uninstall
        let uninstalled_status = uninstall_mcp_from_path(&config_path).unwrap();
        assert_eq!(uninstalled_status["installed_in_antigravity"], false);
        assert_eq!(uninstalled_status["path_matches_current"], false);

        let after_uninstall: Value =
            serde_json::from_str(&fs::read_to_string(&config_path).unwrap()).unwrap();
        assert_eq!(after_uninstall["extraSetting"], true);
        assert_eq!(
            after_uninstall["mcpServers"]["other-server"]["command"],
            "node"
        );
        assert!(after_uninstall["mcpServers"].get("rapih-euy").is_none());

        let _ = fs::remove_dir_all(&base);
    }
}
