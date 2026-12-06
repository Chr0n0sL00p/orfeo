#![cfg_attr(target_os = "windows", windows_subsystem = "windows")]

mod security;

use axum::{
    extract::{Path, Query, State},
    http::StatusCode,
    response::{Html, IntoResponse, Json, Response},
    routing::{delete, get, post},
    Router,
};
use reqwest::Client;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::HashMap;
use std::fs;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
#[cfg(unix)]
use tokio::net::UnixStream;

const UI_HTML: &str = include_str!("ui.html");
#[cfg(windows)]
const MPV_SOCK: &str = r"\\.\pipe\aegis_pro_mpv";
#[cfg(not(windows))]
const MPV_SOCK: &str = "/tmp/aegis_pro_mpv.sock";

fn config_dir() -> PathBuf {
    let home = std::env::var("USERPROFILE")
        .or_else(|_| std::env::var("HOME"))
        .unwrap_or_else(|_| ".".to_string());
    PathBuf::from(home).join(".config").join("aegis-pro")
}

fn license_file_path() -> PathBuf {
    config_dir().join("license.key")
}

fn history_file_path() -> PathBuf {
    config_dir().join("history.json")
}

fn save_license(key: &str) {
    let p = license_file_path();
    if let Some(parent) = p.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if fs::write(&p, key.trim()).is_ok() {
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = fs::set_permissions(&p, fs::Permissions::from_mode(0o600));
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct HistoryItem {
    id: String,
    kind: String,
    title: String,
    poster: String,
    target_id: String,
    season: Option<u32>,
    episode: Option<u32>,
    position_sec: f64,
    duration_sec: f64,
    updated_at: u64,
}

fn load_history() -> Vec<HistoryItem> {
    if let Ok(raw) = fs::read_to_string(history_file_path()) {
        if let Ok(mut list) = serde_json::from_str::<Vec<HistoryItem>>(&raw) {
            list.sort_by(|a, b| b.updated_at.cmp(&a.updated_at));
            return list;
        }
    }
    Vec::new()
}

fn save_history(list: &[HistoryItem]) {
    let p = history_file_path();
    if let Some(parent) = p.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if let Ok(raw) = serde_json::to_string_pretty(list) {
        let _ = fs::write(&p, raw);
    }
}

fn upsert_history(item: HistoryItem) {
    let mut list = load_history();
    list.retain(|x| x.id != item.id);
    list.insert(0, item);
    list.truncate(24);
    save_history(&list);
}

fn update_history_progress(id: &str, pos: f64, dur: f64) {
    let mut list = load_history();
    if let Some(it) = list.iter_mut().find(|x| x.id == id) {
        it.position_sec = pos;
        if dur > 10.0 {
            it.duration_sec = dur;
        }
        it.updated_at = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        save_history(&list);
    }
}

#[derive(Clone)]
struct ClientState {
    gateway_url: String,
    rqbit_url: String,
    hwid: String,
    token: Arc<Mutex<Option<String>>>,
    providers: Arc<Mutex<Vec<String>>>,
    http: Client,
}

#[derive(Deserialize)]
struct LocalLoginReq {
    license_key: String,
}

#[derive(Deserialize)]
struct WatchReq {
    id: String,
    kind: String,
    title: String,
    poster: Option<String>,
    target_id: String,
    season: Option<u32>,
    episode: Option<u32>,
    resume_sec: Option<f64>,
}

fn urlencoding_simple(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else if b == b' ' {
            out.push_str("%20");
        } else {
            out.push_str(&format!("%{:02X}", b));
        }
    }
    out
}

fn parse_seeders(title: &str) -> i64 {
    if let Some(idx) = title.find('👤') {
        let rest = &title[idx + '👤'.len_utf8()..];
        let num_str: String = rest
            .trim_start()
            .chars()
            .take_while(|c| c.is_ascii_digit())
            .collect();
        return num_str.parse::<i64>().unwrap_or(0);
    }
    0
}

fn parse_size_gb(title: &str) -> Option<f64> {
    if let Some(idx) = title.find('💾') {
        let rest = title[idx + '💾'.len_utf8()..].trim_start();
        let num_str: String = rest.chars().take_while(|c| c.is_ascii_digit() || *c == '.').collect();
        let val: f64 = num_str.parse().ok()?;
        let after = rest[num_str.len()..].trim_start().to_uppercase();
        if after.starts_with("GB") {
            return Some(val);
        } else if after.starts_with("MB") {
            return Some(val / 1024.0);
        }
    }
    None
}

fn stream_score(title: &str) -> i64 {
    let seeders = parse_seeders(title);
    let low = title.to_lowercase();
    let quality_bonus = if low.contains("cam") || low.contains("ts ") || low.contains("telesync") || low.contains("hdcam") {
        -800
    } else if low.contains("1080p") {
        350
    } else if low.contains("720p") {
        220
    } else if low.contains("2160p") || low.contains("4k") {
        -150
    } else {
        0
    };
    let size_bonus = match parse_size_gb(title) {
        Some(gb) if gb <= 5.5 => 250,
        Some(gb) if gb <= 10.0 => 80,
        Some(gb) if gb > 14.0 => -450,
        _ => 0,
    };
    seeders + quality_bonus + size_bonus
}

async fn verify_account_live(st: &ClientState) -> Result<String, (StatusCode, Json<Value>)> {
    let tok = match st.token.lock().unwrap().clone() {
        Some(t) => t,
        None => return Err((StatusCode::UNAUTHORIZED, Json(json!({"ok": false, "error": "Sesión no iniciada"})))),
    };
    let url = format!("{}/api/v1/auth/verify", st.gateway_url);
    match st.http.get(&url).bearer_auth(&tok).timeout(std::time::Duration::from_secs(6)).send().await {
        Ok(resp) if resp.status().is_success() => {
            if let Ok(v) = resp.json::<Value>().await {
                if let Some(arr) = v["providers"].as_array() {
                    let provs: Vec<String> = arr.iter().filter_map(|x| x.as_str().map(|s| s.to_string())).collect();
                    if !provs.is_empty() {
                        *st.providers.lock().unwrap() = provs;
                    }
                }
            }
            Ok(tok)
        }
        Ok(resp) => {
            let err_v = resp.json::<Value>().await.unwrap_or_else(|_| json!({"ok": false, "error": "Cuenta no válida o expirada"}));
            *st.token.lock().unwrap() = None;
            Err((StatusCode::FORBIDDEN, Json(err_v)))
        }
        Err(e) => Err((StatusCode::BAD_GATEWAY, Json(json!({"ok": false, "error": format!("No se pudo verificar tu cuenta con Odiseo: {}", e)})))),
    }
}

async fn handle_session(State(st): State<Arc<ClientState>>) -> Response {
    if st.token.lock().unwrap().is_some() {
        return Json(json!({"authenticated": true})).into_response();
    }
    if let Ok(saved_key) = fs::read_to_string(license_file_path()) {
        let key = saved_key.trim().to_string();
        if !key.is_empty() {
            let url = format!("{}/api/v1/auth/login", st.gateway_url);
            if let Ok(resp) = st
                .http
                .post(&url)
                .json(&json!({"license_key": key, "hwid": st.hwid}))
                .send()
                .await
            {
                if let Ok(v) = resp.json::<Value>().await {
                    if let Some(tok) = v["token"].as_str() {
                        *st.token.lock().unwrap() = Some(tok.to_string());
                        if let Some(arr) = v["providers"].as_array() {
                            let provs: Vec<String> = arr.iter().filter_map(|x| x.as_str().map(|s| s.to_string())).collect();
                            if !provs.is_empty() {
                                *st.providers.lock().unwrap() = provs;
                            }
                        }
                        return Json(json!({"authenticated": true})).into_response();
                    }
                }
            }
        }
    }
    Json(json!({"authenticated": false})).into_response()
}

async fn handle_local_login(
    State(st): State<Arc<ClientState>>,
    Json(req): Json<LocalLoginReq>,
) -> Response {
    let url = format!("{}/api/v1/auth/login", st.gateway_url);
    let res = st
        .http
        .post(&url)
        .json(&json!({
            "license_key": req.license_key,
            "hwid": st.hwid
        }))
        .send()
        .await;

    match res {
        Ok(resp) => {
            if let Ok(v) = resp.json::<Value>().await {
                if v["ok"].as_bool().unwrap_or(false) {
                    if let Some(tok) = v["token"].as_str() {
                        *st.token.lock().unwrap() = Some(tok.to_string());
                        if let Some(arr) = v["providers"].as_array() {
                            let provs: Vec<String> = arr.iter().filter_map(|x| x.as_str().map(|s| s.to_string())).collect();
                            if !provs.is_empty() {
                                *st.providers.lock().unwrap() = provs;
                            }
                        }
                        save_license(&req.license_key);
                        return Json(json!({"ok": true})).into_response();
                    }
                }
                return (StatusCode::FORBIDDEN, Json(v)).into_response();
            }
            (StatusCode::BAD_GATEWAY, Json(json!({"ok": false, "error": "Respuesta inválida del verificador"}))).into_response()
        }
        Err(e) => (StatusCode::BAD_GATEWAY, Json(json!({"ok": false, "error": format!("Sin conexión con Odiseo: {}", e)}))).into_response(),
    }
}

async fn handle_local_catalog(
    State(st): State<Arc<ClientState>>,
    Path(kind): Path<String>,
    Query(q): Query<HashMap<String, String>>,
) -> Response {
    if st.token.lock().unwrap().is_none() {
        return (StatusCode::UNAUTHORIZED, Json(json!({"ok": false, "error": "No autenticado"}))).into_response();
    }
    let kind_clean = if kind == "series" { "series" } else { "movie" };
    let url = if let Some(s) = q.get("search").filter(|x| !x.trim().is_empty()) {
        format!("https://v3-cinemeta.strem.io/catalog/{}/top/search={}.json", kind_clean, urlencoding_simple(s.trim()))
    } else {
        format!("https://v3-cinemeta.strem.io/catalog/{}/top.json", kind_clean)
    };
    match st.http.get(&url).send().await {
        Ok(r) if r.status().is_success() => match r.json::<Value>().await {
            Ok(v) => Json(json!({"ok": true, "metas": v["metas"]})).into_response(),
            Err(e) => (StatusCode::BAD_GATEWAY, Json(json!({"ok": false, "error": e.to_string()}))).into_response(),
        },
        _ => (StatusCode::BAD_GATEWAY, Json(json!({"ok": false, "error": "Error consultando catálogo"}))).into_response(),
    }
}

async fn handle_local_meta(
    State(st): State<Arc<ClientState>>,
    Path((kind, id)): Path<(String, String)>,
) -> Response {
    if st.token.lock().unwrap().is_none() {
        return (StatusCode::UNAUTHORIZED, Json(json!({"ok": false, "error": "No autenticado"}))).into_response();
    }
    let kind_clean = if kind == "series" { "series" } else { "movie" };
    let url = format!("https://v3-cinemeta.strem.io/meta/{}/{}.json", kind_clean, id);
    match st.http.get(&url).send().await {
        Ok(r) if r.status().is_success() => match r.json::<Value>().await {
            Ok(v) => Json(json!({"ok": true, "meta": v["meta"]})).into_response(),
            Err(e) => (StatusCode::BAD_GATEWAY, Json(json!({"ok": false, "error": e.to_string()}))).into_response(),
        },
        _ => (StatusCode::BAD_GATEWAY, Json(json!({"ok": false, "error": "Error consultando metadatos"}))).into_response(),
    }
}

async fn sync_history_item_remote(st: &ClientState, item: &HistoryItem) {
    let tok = match st.token.lock().unwrap().clone() {
        Some(t) => t,
        None => return,
    };
    let url = format!("{}/api/v1/history", st.gateway_url);
    let _ = st
        .http
        .post(&url)
        .bearer_auth(tok)
        .timeout(std::time::Duration::from_secs(5))
        .json(item)
        .send()
        .await;
}

async fn handle_get_history(State(st): State<Arc<ClientState>>) -> Response {
    let tok_opt = st.token.lock().unwrap().clone();
    if let Some(tok) = tok_opt {
        let url = format!("{}/api/v1/history", st.gateway_url);
        if let Ok(resp) = st
            .http
            .get(&url)
            .bearer_auth(tok)
            .timeout(std::time::Duration::from_secs(5))
            .send()
            .await
        {
            if resp.status().is_success() {
                if let Ok(v) = resp.json::<Value>().await {
                    if let Ok(remote_items) = serde_json::from_value::<Vec<HistoryItem>>(v["items"].clone()) {
                        save_history(&remote_items);
                        return Json(json!({"ok": true, "items": remote_items})).into_response();
                    }
                }
            }
        }
    }
    Json(json!({"ok": true, "items": load_history()})).into_response()
}

async fn handle_delete_history(State(st): State<Arc<ClientState>>, Path(id): Path<String>) -> Response {
    let mut list = load_history();
    list.retain(|x| x.id != id);
    save_history(&list);
    let tok_opt = st.token.lock().unwrap().clone();
    if let Some(tok) = tok_opt {
        let url = format!("{}/api/v1/history/{}", st.gateway_url, urlencoding_simple(&id));
        let _ = st
            .http
            .delete(&url)
            .bearer_auth(tok)
            .timeout(std::time::Duration::from_secs(5))
            .send()
            .await;
    }
    Json(json!({"ok": true})).into_response()
}

async fn query_mpv_ipc(query: &[u8]) -> Option<(String, String)> {
    #[cfg(unix)]
    {
        let mut stream = UnixStream::connect(MPV_SOCK).await.ok()?;
        stream.write_all(query).await.ok()?;
        let mut reader = BufReader::new(stream);
        let mut l1 = String::new();
        let mut l2 = String::new();
        let _ = tokio::time::timeout(std::time::Duration::from_secs(2), reader.read_line(&mut l1)).await;
        let _ = tokio::time::timeout(std::time::Duration::from_secs(2), reader.read_line(&mut l2)).await;
        Some((l1, l2))
    }
    #[cfg(windows)]
    {
        use tokio::net::windows::named_pipe::ClientOptions;
        let mut stream = ClientOptions::new().open(MPV_SOCK).ok()?;
        stream.write_all(query).await.ok()?;
        let mut reader = BufReader::new(stream);
        let mut l1 = String::new();
        let mut l2 = String::new();
        let _ = tokio::time::timeout(std::time::Duration::from_secs(2), reader.read_line(&mut l1)).await;
        let _ = tokio::time::timeout(std::time::Duration::from_secs(2), reader.read_line(&mut l2)).await;
        Some((l1, l2))
    }
}

fn spawn_mpv_progress_tracker(st: Arc<ClientState>, history_id: String) {
    tokio::spawn(async move {
        tokio::time::sleep(std::time::Duration::from_secs(3)).await;
        let query = b"{\"command\":[\"get_property\",\"time-pos\"]}\n{\"command\":[\"get_property\",\"duration\"]}\n";
        for _ in 0..7200 {
            let Some((l1, l2)) = query_mpv_ipc(query).await else {
                break;
            };

            let pos = serde_json::from_str::<Value>(&l1).ok().and_then(|v| v["data"].as_f64());
            let dur = serde_json::from_str::<Value>(&l2).ok().and_then(|v| v["data"].as_f64()).unwrap_or(0.0);
            if let Some(p) = pos {
                if p > 5.0 {
                    update_history_progress(&history_id, p, dur);
                    if let Some(updated) = load_history().into_iter().find(|x| x.id == history_id) {
                        sync_history_item_remote(&st, &updated).await;
                    }
                }
            }
            tokio::time::sleep(std::time::Duration::from_secs(6)).await;
        }
    });
}

/// 1-Click "Ver": verifica cuenta en Odiseo, busca fuentes directo desde el cliente,
/// aplica filtrado Zero-Trust y failover automático (1ª -> 2ª -> 3ª...) hasta abrir mpv.
async fn handle_local_watch(
    State(st): State<Arc<ClientState>>,
    Json(req): Json<WatchReq>,
) -> Response {
    if let Err(err) = verify_account_live(&st).await {
        return err.into_response();
    }

    let kind_clean = if req.kind == "series" { "series" } else { "movie" };
    let providers = st.providers.lock().unwrap().clone();
    let active_providers = if providers.is_empty() {
        vec![
            "https://torrentio.strem.fun".to_string(),
            "https://mediafusion.elfhosted.com".to_string(),
        ]
    } else {
        providers
    };

    let is_dangerous = |name: &str| {
        let low = name.to_lowercase();
        [".exe", ".bat", ".scr", ".msi", ".cmd", ".ps1", ".vbs", ".lnk", ".dll", ".apk"]
            .iter()
            .any(|ext| low.ends_with(ext) || low.contains(ext))
    };
    let is_video = |name: &str| {
        let low = name.to_lowercase();
        [".mkv", ".mp4", ".avi", ".webm", ".mov", ".m4v"].iter().any(|ext| low.ends_with(ext))
    };

    // 1. Recolectar candidatos directo desde los proveedores (0 carga en Odiseo)
    let mut candidates: Vec<(i64, Value)> = Vec::new();
    for base in &active_providers {
        let url = format!("{}/stream/{}/{}.json", base.trim_end_matches('/'), kind_clean, req.target_id);
        if let Ok(resp) = st.http.get(&url).timeout(std::time::Duration::from_secs(10)).send().await {
            if resp.status().is_success() {
                if let Ok(v) = resp.json::<Value>().await {
                    if let Some(arr) = v["streams"].as_array() {
                        for item in arr {
                            let title = item["title"].as_str().unwrap_or("");
                            if is_dangerous(title) {
                                continue;
                            }
                            candidates.push((stream_score(title), item.clone()));
                        }
                    }
                }
            }
        }
    }

    if candidates.is_empty() {
        return (StatusCode::NOT_FOUND, Json(json!({"ok": false, "error": "No se encontraron fuentes disponibles para este título."}))).into_response();
    }

    candidates.sort_by(|a, b| b.0.cmp(&a.0));

    let trackers = [
        "udp%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce",
        "udp%3A%2F%2Fopen.stealth.si%3A80%2Fannounce",
        "udp%3A%2F%2Ftracker.torrent.eu.org%3A451%2Fannounce",
        "udp%3A%2F%2Fexodus.desync.com%3A6969%2Fannounce",
        "udp%3A%2F%2Ftracker.openbittorrent.com%3A6969%2Fannounce",
    ];
    let tr_qs: String = trackers.iter().map(|t| format!("&tr={}", t)).collect();

    // 1.5 Limpiar torrents anteriores en rqbit para dedicar 100% del ancho de banda al video actual
    if let Ok(resp) = st
        .http
        .get(format!("{}/torrents", st.rqbit_url))
        .timeout(std::time::Duration::from_secs(3))
        .send()
        .await
    {
        if let Ok(v) = resp.json::<Value>().await {
            if let Some(arr) = v["torrents"].as_array() {
                for t in arr {
                    if let Some(tid) = t["id"].as_u64() {
                        let _ = st
                            .http
                            .post(format!("{}/torrents/{}/forget", st.rqbit_url, tid))
                            .timeout(std::time::Duration::from_secs(3))
                            .send()
                            .await;
                    }
                }
            }
        }
    }

    // 2. Failover automático: probar 1ª opción -> 2ª -> 3ª... hasta 6 intentos
    let mut chosen_play_url: Option<String> = None;
    let mut attempt_num = 0usize;

    for (_, cand) in candidates.into_iter().take(6) {
        attempt_num += 1;
        if let Some(direct_url) = cand["url"].as_str().filter(|s| s.starts_with("http://") || s.starts_with("https://")) {
            chosen_play_url = Some(direct_url.to_string());
            break;
        }

        let Some(ih) = cand["infoHash"].as_str().filter(|s| s.chars().all(|c| c.is_ascii_hexdigit()) && s.len() >= 32) else {
            continue;
        };
        let magnet = format!("magnet:?xt=urn:btih:{}{}", ih, tr_qs);

        // Zero-Trust Fase 1: list_only en memoria sin tocar disco
        let list_url = format!("{}/torrents?list_only=true", st.rqbit_url);
        let Ok(list_resp) = st
            .http
            .post(&list_url)
            .timeout(std::time::Duration::from_secs(14))
            .body(magnet.clone())
            .send()
            .await
        else {
            continue;
        };
        if !list_resp.status().is_success() {
            continue;
        }
        let Ok(meta_json) = list_resp.json::<Value>().await else {
            continue;
        };
        let Some(files) = meta_json["details"]["files"].as_array() else {
            continue;
        };

        // Si contiene cualquier ejecutable sospechoso, descartar y pasar a la siguiente opción
        if files.iter().any(|f| f["name"].as_str().map(is_dangerous).unwrap_or(false)) {
            continue;
        }

        let mut chosen_idx: usize = cand["fileIdx"].as_u64().unwrap_or(0) as usize;
        let req_valid = files
            .get(chosen_idx)
            .and_then(|f| f["name"].as_str())
            .map(is_video)
            .unwrap_or(false);

        if !req_valid {
            if let Some((idx, _)) = files
                .iter()
                .enumerate()
                .filter(|(_, f)| f["name"].as_str().map(is_video).unwrap_or(false))
                .max_by_key(|(_, f)| f["length"].as_u64().unwrap_or(0))
            {
                chosen_idx = idx;
            } else {
                continue;
            }
        }

        // Zero-Trust Fase 2: only_files exclusivo para el video
        let add_url = format!("{}/torrents?overwrite=true&only_files={}", st.rqbit_url, chosen_idx);
        let Ok(add_resp) = st
            .http
            .post(&add_url)
            .timeout(std::time::Duration::from_secs(18))
            .body(magnet)
            .send()
            .await
        else {
            continue;
        };
        if !add_resp.status().is_success() {
            continue;
        }
        if let Ok(added) = add_resp.json::<Value>().await {
            if let Some(tid) = added["id"].as_u64() {
                chosen_play_url = Some(format!("{}/torrents/{}/stream/{}", st.rqbit_url, tid, chosen_idx));
                break;
            }
        }
    }

    let Some(play_url) = chosen_play_url else {
        return (
            StatusCode::BAD_GATEWAY,
            Json(json!({"ok": false, "error": "No se pudo conectar con ninguna de las mejores fuentes disponibles. Intenta de nuevo en unos segundos."})),
        )
            .into_response();
    };

    // 3. Guardar en "Seguir viendo" y abrir mpv con IPC + reanudación
    let now_ts = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let resume_pos = req.resume_sec.unwrap_or(0.0);

    let item = HistoryItem {
        id: req.id.clone(),
        kind: kind_clean.to_string(),
        title: req.title.clone(),
        poster: req.poster.unwrap_or_default(),
        target_id: req.target_id.clone(),
        season: req.season,
        episode: req.episode,
        position_sec: resume_pos,
        duration_sec: 0.0,
        updated_at: now_ts,
    };
    upsert_history(item.clone());
    sync_history_item_remote(&st, &item).await;

    #[cfg(unix)]
    let _ = fs::remove_file(MPV_SOCK);

    let exe_dir = std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|d| d.to_path_buf()))
        .unwrap_or_else(|| PathBuf::from("."));
    let mut args = vec![
        "--hwdec=auto-safe".to_string(),
        "--cache=yes".to_string(),
        "--cache-secs=10".to_string(),
        "--demuxer-max-bytes=80MiB".to_string(),
        "--force-window=immediate".to_string(),
        format!("--input-ipc-server={}", MPV_SOCK),
        format!("--force-media-title={}", req.title),
    ];
    let mpv_cfg = exe_dir.join("mpv-config");
    if mpv_cfg.is_dir() {
        args.push(format!("--config-dir={}", mpv_cfg.display()));
    }
    if resume_pos > 10.0 {
        args.push(format!("--start={:.0}", resume_pos));
    }
    args.push(play_url.clone());

    #[cfg(windows)]
    let mpv_bin = {
        let local = exe_dir.join("mpv.exe");
        if local.exists() {
            local
        } else {
            PathBuf::from("mpv.exe")
        }
    };
    #[cfg(not(windows))]
    let mpv_bin = PathBuf::from("mpv");

    let mut cmd = Command::new(&mpv_bin);
    cmd.args(&args).stdout(Stdio::null()).stderr(Stdio::null());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x08000000);
    }

    match cmd.spawn() {
        Ok(_) => {
            spawn_mpv_progress_tracker(Arc::clone(&st), req.id);
            Json(json!({"ok": true, "attempt": attempt_num, "stream_url": play_url})).into_response()
        }
        Err(e) => (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"ok": false, "error": format!("Error iniciando mpv: {}", e)}))).into_response(),
    }
}

#[tokio::main]
async fn main() {
    if security::is_debugger_attached() {
        eprintln!("[AEGIS SECURITY] Entorno de depuración detectado. Abortando.");
        std::process::exit(1);
    }

    let gateway_url = std::env::var("AEGIS_GATEWAY_URL").unwrap_or_else(|_| "http://100.117.169.38:4600".to_string());
    let rqbit_url = std::env::var("AEGIS_RQBIT_URL").unwrap_or_else(|_| "http://127.0.0.1:3030".to_string());
    let hwid = security::compute_hwid();

    let state = Arc::new(ClientState {
        gateway_url,
        rqbit_url: rqbit_url.clone(),
        hwid,
        token: Arc::new(Mutex::new(None)),
        providers: Arc::new(Mutex::new(Vec::new())),
        http: Client::builder()
            .timeout(std::time::Duration::from_secs(15))
            .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36")
            .build()
            .unwrap(),
    });

    let rqbit_child = start_rqbit_if_needed(&state.http, &rqbit_url).await;

    let app = Router::new()
        .route("/", get(|| async { Html(UI_HTML) }))
        .route("/local/session", get(handle_session))
        .route("/local/login", post(handle_local_login))
        .route("/local/catalog/{kind}", get(handle_local_catalog))
        .route("/local/meta/{kind}/{id}", get(handle_local_meta))
        .route("/local/history", get(handle_get_history))
        .route("/local/history/{id}", delete(handle_delete_history))
        .route("/local/watch", post(handle_local_watch))
        .with_state(state);

    let addr = "127.0.0.1:4610";
    match tokio::net::TcpListener::bind(addr).await {
        Ok(listener) => {
            println!(">>> [Aegis Pro Client v1.2] Interfaz local en http://{}", addr);
            let server = tokio::spawn(async move {
                let _ = axum::serve(listener, app).await;
            });
            launch_aegis_window().await;
            server.abort();
        }
        Err(_) => {
            // Ya estaba corriendo en 4610 (evita crash OS Error 10048)
            launch_aegis_window().await;
        }
    }

    if let Some(mut child) = rqbit_child {
        let _ = child.kill();
    }
}

async fn start_rqbit_if_needed(http: &Client, rqbit_url: &str) -> Option<std::process::Child> {
    if http
        .get(format!("{}/torrents", rqbit_url))
        .timeout(std::time::Duration::from_millis(600))
        .send()
        .await
        .is_ok()
    {
        return None;
    }

    let exe_dir = std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|d| d.to_path_buf()))
        .unwrap_or_else(|| PathBuf::from("."));

    #[cfg(windows)]
    let rqbit_bin = exe_dir.join("rqbit.exe");
    #[cfg(not(windows))]
    let rqbit_bin = exe_dir.join("rqbit");

    if !rqbit_bin.exists() {
        return None;
    }

    let cache_dir = std::env::var("LOCALAPPDATA")
        .or_else(|_| std::env::var("HOME"))
        .map(PathBuf::from)
        .unwrap_or_else(|_| exe_dir.clone())
        .join("AegisPro")
        .join("cache");
    let _ = fs::create_dir_all(&cache_dir);

    let mut cmd = Command::new(&rqbit_bin);
    cmd.args([
        "--http-api-listen-addr",
        "127.0.0.1:3030",
        "--disable-dht-persistence",
        "server",
        "start",
        "--disable-persistence",
        &cache_dir.to_string_lossy(),
    ])
    .stdout(Stdio::null())
    .stderr(Stdio::null());

    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x08000000);
    }

    let child = cmd.spawn().ok()?;
    for _ in 0..20 {
        if http
            .get(format!("{}/torrents", rqbit_url))
            .timeout(std::time::Duration::from_millis(400))
            .send()
            .await
            .is_ok()
        {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(250)).await;
    }
    Some(child)
}

async fn launch_aegis_window() {
    #[cfg(target_os = "windows")]
    {
        let local_app_data = std::env::var("LOCALAPPDATA")
            .unwrap_or_else(|_| std::env::var("USERPROFILE").unwrap_or_else(|_| ".".to_string()));
        let profile_dir = PathBuf::from(local_app_data).join("AegisPro").join("EdgeApp");
        let _ = fs::create_dir_all(&profile_dir);

        let edge_candidates = [
            r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
            r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
        ];

        for edge in edge_candidates {
            if std::path::Path::new(edge).exists() {
                let profile_dir_clone = profile_dir.clone();
                let status = tokio::task::spawn_blocking(move || {
                    Command::new(edge)
                        .arg("--app=http://127.0.0.1:4610/")
                        .arg(format!("--user-data-dir={}", profile_dir_clone.display()))
                        .arg("--window-size=1360,880")
                        .arg("--no-first-run")
                        .status()
                })
                .await;
                if matches!(status, Ok(Ok(_))) {
                    return;
                }
            }
        }

        let _ = Command::new("cmd")
            .args(["/C", "start", "", "http://127.0.0.1:4610/"])
            .status();
        loop {
            tokio::time::sleep(std::time::Duration::from_secs(3600)).await;
        }
    }

    #[cfg(not(target_os = "windows"))]
    {
        loop {
            tokio::time::sleep(std::time::Duration::from_secs(3600)).await;
        }
    }
}
