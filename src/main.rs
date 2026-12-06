#![cfg_attr(target_os = "windows", windows_subsystem = "windows")]

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};

const EMBEDDED_UI: &str = include_str!("../assets/ui.html");
const EMBEDDED_ICON_PNG: &[u8] = include_bytes!("../assets/orfeo-icon.png");
use std::sync::Arc;
use std::time::Duration;

use axum::{
    body::Body,
    extract::{Path as AxumPath, State},
    http::{header, HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tokio::fs::{self, File};
use tokio::io::{AsyncReadExt, AsyncSeekExt, SeekFrom};
use tokio::sync::{Mutex, RwLock};
use tower_http::cors::{Any, CorsLayer};

#[derive(Clone)]
struct AppState {
    storage_dir: PathBuf,
    songs_dir: PathBuf,
    covers_dir: PathBuf,
    catalog_file: PathBuf,
    no_covers_file: PathBuf,
    icon_file: PathBuf,
    icon_svg_file: PathBuf,
    ui_file: PathBuf,
    navidrome_url: Arc<RwLock<String>>,
    client: reqwest::Client,
    color_cache: Arc<RwLock<HashMap<String, Vec<[u8; 3]>>>>,
    no_covers: Arc<RwLock<HashSet<String>>>,
    sync_state: Arc<Mutex<SyncState>>,
    covers_state: Arc<Mutex<CoversState>>,
}

#[derive(Default, Serialize, Clone)]
struct SyncState {
    running: bool,
    total: usize,
    done: usize,
    current_title: String,
    stop_requested: bool,
}

#[derive(Default, Serialize, Clone)]
struct CoversState {
    running: bool,
    total: usize,
    cached: usize,
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let home = std::env::var("USERPROFILE")
        .or_else(|_| std::env::var("HOME"))
        .unwrap_or_else(|_| ".".to_string());
    #[cfg(target_os = "windows")]
    let storage_dir = PathBuf::from(&home).join("Music").join("Orfeo_Local");
    #[cfg(not(target_os = "windows"))]
    let storage_dir = PathBuf::from(&home).join("Música/Orfeo_Local");
    let songs_dir = storage_dir.join("songs");
    let covers_dir = storage_dir.join("covers");
    let catalog_file = storage_dir.join("catalog.json");
    let no_covers_file = storage_dir.join("no_covers.json");
    let app_dir = std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|d| d.to_path_buf()))
        .unwrap_or_else(|| PathBuf::from("."));
    let icon_file = app_dir.join("orfeo-icon.png");
    let icon_svg_file = app_dir.join("orfeo-icon.svg");
    let ui_file = app_dir.join("ui.html");

    fs::create_dir_all(&songs_dir).await?;
    fs::create_dir_all(&covers_dir).await?;

    let mut no_covers_set = HashSet::new();
    if let Ok(data) = fs::read_to_string(&no_covers_file).await {
        if let Ok(list) = serde_json::from_str::<Vec<String>>(&data) {
            no_covers_set = list.into_iter().collect();
        }
    }

    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(15))
        .build()?;

    let resolved_url = resolve_navidrome_url(&client).await;
    println!(">>> [Orfeo-Engine Rust] Navidrome URL resuelta: {}", resolved_url);

    let state = AppState {
        storage_dir,
        songs_dir,
        covers_dir,
        catalog_file,
        no_covers_file,
        icon_file,
        icon_svg_file,
        ui_file,
        navidrome_url: Arc::new(RwLock::new(resolved_url)),
        client,
        color_cache: Arc::new(RwLock::new(HashMap::new())),
        no_covers: Arc::new(RwLock::new(no_covers_set)),
        sync_state: Arc::new(Mutex::new(SyncState::default())),
        covers_state: Arc::new(Mutex::new(CoversState::default())),
    };

    let cors = CorsLayer::new()
        .allow_origin(Any)
        .allow_methods(Any)
        .allow_headers(Any);

    let app = Router::new()
        .route("/", get(handle_ui))
        .route("/index.html", get(handle_ui))
        .route("/ui.html", get(handle_ui))
        .route("/orfeo-icon.png", get(handle_icon))
        .route("/orfeo-icon.svg", get(handle_icon_svg))
        .route("/local/catalog", get(handle_catalog))
        .route("/local/preload_covers_status", get(handle_preload_covers_status))
        .route("/local/sync_status", get(handle_sync_status))
        .route("/local/stream/:id", get(handle_stream))
        .route("/local/cover/:id", get(handle_cover))
        .route("/local/colors/:id", get(handle_colors))
        .route("/local/download_one", post(handle_download_one))
        .route("/local/delete_one", post(handle_delete_one))
        .route("/local/sync_all", post(handle_sync_all))
        .layer(cors)
        .with_state(state);

    let addr = "127.0.0.1:4539";
    match tokio::net::TcpListener::bind(addr).await {
        Ok(listener) => {
            println!(">>> [Orfeo-Engine Rust] Escuchando en http://{}", addr);
            let server = tokio::spawn(async move {
                let _ = axum::serve(listener, app).await;
            });
            launch_desktop_window().await;
            server.abort();
        }
        Err(_) => {
            // Engine already running; just open the window
            launch_desktop_window().await;
        }
    }
    Ok(())
}

async fn launch_desktop_window() {
    #[cfg(target_os = "windows")]
    {
        let local_app_data = std::env::var("LOCALAPPDATA")
            .unwrap_or_else(|_| std::env::var("USERPROFILE").unwrap_or_else(|_| ".".to_string()));
        let profile_dir = PathBuf::from(local_app_data).join("Orfeo").join("EdgeApp");
        let _ = std::fs::create_dir_all(&profile_dir);

        let edge_candidates = [
            r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
            r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
        ];

        for edge in edge_candidates {
            if Path::new(edge).exists() {
                let profile_dir_clone = profile_dir.clone();
                let status = tokio::task::spawn_blocking(move || {
                    std::process::Command::new(edge)
                        .arg("--app=http://127.0.0.1:4539/")
                        .arg(format!("--user-data-dir={}", profile_dir_clone.display()))
                        .arg("--window-size=1320,860")
                        .arg("--no-first-run")
                        .status()
                })
                .await;
                if matches!(status, Ok(Ok(_))) {
                    return;
                }
            }
        }

        // Fallback: open in default browser and keep server alive
        let _ = std::process::Command::new("cmd")
            .args(["/C", "start", "", "http://127.0.0.1:4539/"])
            .status();
        loop {
            tokio::time::sleep(Duration::from_secs(3600)).await;
        }
    }

    #[cfg(not(target_os = "windows"))]
    {
        loop {
            tokio::time::sleep(Duration::from_secs(3600)).await;
        }
    }
}

async fn resolve_navidrome_url(client: &reqwest::Client) -> String {
    let candidates = [
        "http://192.168.100.92:4533",
        "http://192.168.100.90:4533",
        "http://100.117.169.38:4533",
    ];

    for candidate in candidates {
        let url = format!("{}/api/orfeo/songs", candidate);
        if let Ok(resp) = client.get(&url).timeout(Duration::from_millis(1200)).send().await {
            if resp.status().is_success() {
                return candidate.to_string();
            }
        }
    }
    "http://100.117.169.38:4533".to_string()
}

async fn get_local_song_ids(songs_dir: &Path) -> Vec<String> {
    let mut ids = Vec::new();
    if let Ok(mut entries) = fs::read_dir(songs_dir).await {
        while let Ok(Some(entry)) = entries.next_entry().await {
            let name = entry.file_name().to_string_lossy().to_string();
            if name.ends_with(".audio") {
                ids.push(name.trim_end_matches(".audio").to_string());
            }
        }
    }
    ids
}

async fn handle_catalog(State(state): State<AppState>) -> impl IntoResponse {
    let nav_url = state.navidrome_url.read().await.clone();
    let url = format!("{}/api/orfeo/songs", nav_url);
    let mut online = false;
    let mut songs: Vec<Value> = Vec::new();

    if let Ok(resp) = state.client.get(&url).timeout(Duration::from_millis(3500)).send().await {
        if resp.status().is_success() {
            if let Ok(data) = resp.json::<Value>().await {
                if let Some(list) = data.get("songs").and_then(|v| v.as_array()) {
                    songs = list.clone();
                    online = true;
                    if let Ok(serialized) = serde_json::to_string(&songs) {
                        let _ = fs::write(&state.catalog_file, serialized).await;
                    }
                }
            }
        }
    }

    if !online && state.catalog_file.exists() {
        if let Ok(data) = fs::read_to_string(&state.catalog_file).await {
            if let Ok(list) = serde_json::from_str::<Vec<Value>>(&data) {
                songs = list;
            }
        }
    }

    if online && !songs.is_empty() {
        spawn_preload_covers(state.clone(), songs.clone());
    }

    let local_ids = get_local_song_ids(&state.songs_dir).await;

    Json(json!({
        "online": online,
        "songs": songs,
        "local_ids": local_ids,
        "storage_dir": state.storage_dir.to_string_lossy(),
        "navidrome_url": nav_url
    }))
}

fn spawn_preload_covers(state: AppState, songs: Vec<Value>) {
    tokio::spawn(async move {
        {
            let mut st = state.covers_state.lock().await;
            if st.running {
                return;
            }
            st.running = true;
            st.total = songs.len();
        }

        let mut missing = Vec::new();
        {
            let no_covers = state.no_covers.read().await;
            for s in &songs {
                if let Some(id) = s.get("id").and_then(|v| v.as_str()) {
                    let has_cover = s.get("has_cover").and_then(|v| v.as_bool()).unwrap_or(true);
                    let cp = state.covers_dir.join(format!("{}.jpg", id));
                    if has_cover && !cp.exists() && !no_covers.contains(id) {
                        missing.push(id.to_string());
                    }
                }
            }
        }

        let cached_initial = songs.len().saturating_sub(missing.len());
        {
            let mut st = state.covers_state.lock().await;
            st.cached = cached_initial;
        }

        for sid in missing {
            let cp = state.covers_dir.join(format!("{}.jpg", sid));
            let nav_url = state.navidrome_url.read().await.clone();
            let url = format!("{}/api/orfeo/cover/{}", nav_url, sid);

            let fetch_res = state.client.get(&url).timeout(Duration::from_secs(5)).send().await;
            let mut is_no_cover = false;

            match fetch_res {
                Ok(resp) if resp.status().is_success() => {
                    if let Ok(bytes) = resp.bytes().await {
                        if bytes.len() > 500 {
                            let _ = fs::write(&cp, bytes).await;
                        } else {
                            is_no_cover = true;
                        }
                    }
                }
                Ok(resp) if resp.status() == StatusCode::NOT_FOUND => {
                    is_no_cover = true;
                }
                _ => {}
            }

            if is_no_cover {
                let mut nc = state.no_covers.write().await;
                nc.insert(sid.clone());
                let list: Vec<String> = nc.iter().cloned().collect();
                if let Ok(js) = serde_json::to_string(&list) {
                    let _ = fs::write(&state.no_covers_file, js).await;
                }
            }

            let mut st = state.covers_state.lock().await;
            st.cached += 1;
        }

        let mut st = state.covers_state.lock().await;
        st.running = false;
    });
}

async fn handle_preload_covers_status(State(state): State<AppState>) -> impl IntoResponse {
    let mut cached_disk = 0;
    if let Ok(mut entries) = fs::read_dir(&state.covers_dir).await {
        while let Ok(Some(e)) = entries.next_entry().await {
            if e.file_name().to_string_lossy().ends_with(".jpg") {
                cached_disk += 1;
            }
        }
    }
    let st = state.covers_state.lock().await.clone();
    Json(json!({
        "running": st.running,
        "total": st.total,
        "cached": st.cached,
        "cached_disk": cached_disk
    }))
}

async fn handle_sync_status(State(state): State<AppState>) -> impl IntoResponse {
    let local_count = get_local_song_ids(&state.songs_dir).await.len();
    let st = state.sync_state.lock().await.clone();
    Json(json!({
        "running": st.running,
        "total": st.total,
        "done": st.done,
        "current_title": st.current_title,
        "local_count": local_count
    }))
}

async fn handle_stream(
    AxumPath(song_id): AxumPath<String>,
    headers: HeaderMap,
    State(state): State<AppState>,
) -> Response {
    let song_path = state.songs_dir.join(format!("{}.audio", song_id));

    if song_path.exists() {
        return serve_file_with_range(&song_path, &headers).await;
    }

    let nav_url = state.navidrome_url.read().await.clone();
    let redirect_url = format!("{}/api/orfeo/stream/{}", nav_url, song_id);
    (
        StatusCode::FOUND,
        [(header::LOCATION, redirect_url)],
    ).into_response()
}

async fn serve_file_with_range(path: &Path, headers: &HeaderMap) -> Response {
    let metadata = match fs::metadata(path).await {
        Ok(m) => m,
        Err(_) => return StatusCode::NOT_FOUND.into_response(),
    };
    let file_size = metadata.len();

    let mut mime = "audio/mpeg";
    if let Ok(mut file_peek) = File::open(path).await {
        let mut buf = [0u8; 12];
        if let Ok(n) = file_peek.read(&mut buf).await {
            if buf.starts_with(b"fLaC") {
                mime = "audio/flac";
            } else if buf.starts_with(b"OggS") {
                mime = "audio/ogg";
            } else if buf.starts_with(b"RIFF") {
                mime = "audio/wav";
            } else if n >= 8 && (&buf[4..8] == b"ftyp") {
                mime = "audio/mp4";
            }
        }
    }

    let range_header = headers.get(header::RANGE).and_then(|v| v.to_str().ok());
    if let Some(rh) = range_header {
        if let Some(r) = rh.strip_prefix("bytes=") {
            let parts: Vec<&str> = r.split('-').collect();
            let start: u64 = parts[0].parse().unwrap_or(0);
            let end: u64 = if parts.len() > 1 && !parts[1].is_empty() {
                parts[1].parse().unwrap_or(file_size.saturating_sub(1))
            } else {
                file_size.saturating_sub(1)
            };
            let end = end.min(file_size.saturating_sub(1));

            if start <= end && start < file_size {
                let content_length = end - start + 1;
                let mut file = match File::open(path).await {
                    Ok(f) => f,
                    Err(_) => return StatusCode::INTERNAL_SERVER_ERROR.into_response(),
                };
                if file.seek(SeekFrom::Start(start)).await.is_err() {
                    return StatusCode::INTERNAL_SERVER_ERROR.into_response();
                }

                let stream = tokio_util::io::ReaderStream::with_capacity(file.take(content_length), 65536);
                let body = Body::from_stream(stream);

                return Response::builder()
                    .status(StatusCode::PARTIAL_CONTENT)
                    .header(header::CONTENT_TYPE, mime)
                    .header(header::CONTENT_LENGTH, content_length.to_string())
                    .header(header::CONTENT_RANGE, format!("bytes {}-{}/{}", start, end, file_size))
                    .header(header::ACCEPT_RANGES, "bytes")
                    .body(body)
                    .unwrap_or_else(|_| StatusCode::INTERNAL_SERVER_ERROR.into_response());
            }
        }
    }

    let file = match File::open(path).await {
        Ok(f) => f,
        Err(_) => return StatusCode::INTERNAL_SERVER_ERROR.into_response(),
    };
    let stream = tokio_util::io::ReaderStream::with_capacity(file, 65536);
    let body = Body::from_stream(stream);

    Response::builder()
        .status(StatusCode::OK)
        .header(header::CONTENT_TYPE, mime)
        .header(header::CONTENT_LENGTH, file_size.to_string())
        .header(header::ACCEPT_RANGES, "bytes")
        .body(body)
        .unwrap_or_else(|_| StatusCode::INTERNAL_SERVER_ERROR.into_response())
}

async fn handle_cover(
    AxumPath(song_id): AxumPath<String>,
    headers: HeaderMap,
    State(state): State<AppState>,
) -> Response {
    let cover_path = state.covers_dir.join(format!("{}.jpg", song_id));

    if !cover_path.exists() {
        let is_no_cover = state.no_covers.read().await.contains(&song_id);
        if !is_no_cover {
            let nav_url = state.navidrome_url.read().await.clone();
            let url = format!("{}/api/orfeo/cover/{}", nav_url, song_id);
            if let Ok(resp) = state.client.get(&url).timeout(Duration::from_secs(4)).send().await {
                if resp.status().is_success() {
                    if let Ok(bytes) = resp.bytes().await {
                        if bytes.len() > 500 {
                            let _ = fs::write(&cover_path, bytes).await;
                        } else {
                            let mut nc = state.no_covers.write().await;
                            nc.insert(song_id.clone());
                        }
                    }
                } else if resp.status() == StatusCode::NOT_FOUND {
                    let mut nc = state.no_covers.write().await;
                    nc.insert(song_id.clone());
                }
            }
        }
    }

    if cover_path.exists() {
        return serve_file_with_range(&cover_path, &headers).await;
    }

    if state.icon_file.exists() {
        return serve_file_with_range(&state.icon_file, &headers).await;
    }

    StatusCode::NOT_FOUND.into_response()
}

async fn handle_ui(State(state): State<AppState>) -> impl IntoResponse {
    let content = fs::read_to_string(&state.ui_file)
        .await
        .unwrap_or_else(|_| EMBEDDED_UI.to_string());
    (
        [
            (axum::http::header::CONTENT_TYPE, "text/html; charset=utf-8"),
            (axum::http::header::CACHE_CONTROL, "no-cache, no-store, must-revalidate"),
        ],
        content,
    )
        .into_response()
}

async fn handle_icon(State(state): State<AppState>, headers: HeaderMap) -> Response {
    if state.icon_file.exists() {
        return serve_file_with_range(&state.icon_file, &headers).await;
    }
    (
        [
            (axum::http::header::CONTENT_TYPE, "image/png"),
            (axum::http::header::CACHE_CONTROL, "public, max-age=86400"),
        ],
        EMBEDDED_ICON_PNG,
    )
        .into_response()
}

async fn handle_icon_svg(State(state): State<AppState>, headers: HeaderMap) -> Response {
    serve_file_with_range(&state.icon_svg_file, &headers).await
}

async fn handle_colors(
    AxumPath(song_id): AxumPath<String>,
    State(state): State<AppState>,
) -> impl IntoResponse {
    {
        let cache = state.color_cache.read().await;
        if let Some(colors) = cache.get(&song_id) {
            return Json(json!({ "colors": colors }));
        }
    }

    let cover_path = state.covers_dir.join(format!("{}.jpg", song_id));
    let colors = if cover_path.exists() {
        extract_aurora_colors(&cover_path).unwrap_or_else(|| fallback_palette(&song_id))
    } else {
        fallback_palette(&song_id)
    };

    {
        let mut cache = state.color_cache.write().await;
        cache.insert(song_id, colors.clone());
    }

    Json(json!({ "colors": colors }))
}

fn extract_aurora_colors(path: &Path) -> Option<Vec<[u8; 3]>> {
    let img = image::ImageReader::open(path)
        .ok()?
        .with_guessed_format()
        .ok()?
        .decode()
        .ok()?
        .to_rgb8();
    let small = image::imageops::resize(&img, 40, 40, image::imageops::FilterType::Triangle);

    let mut bins: HashMap<u32, (usize, u64, u64, u64)> = HashMap::new();

    for pixel in small.pixels() {
        let (r, g, b) = (pixel[0], pixel[1], pixel[2]);
        let qr = (r >> 4) << 4;
        let qg = (g >> 4) << 4;
        let qb = (b >> 4) << 4;
        let key = ((qr as u32) << 16) | ((qg as u32) << 8) | (qb as u32);

        let entry = bins.entry(key).or_insert((0, 0, 0, 0));
        entry.0 += 1;
        entry.1 += r as u64;
        entry.2 += g as u64;
        entry.3 += b as u64;
    }

    struct Candidate {
        r: u8,
        g: u8,
        b: u8,
        weight: f64,
    }

    let mut candidates = Vec::new();
    for (_k, (count, sum_r, sum_g, sum_b)) in bins {
        let r = (sum_r / count as u64) as u8;
        let g = (sum_g / count as u64) as u8;
        let b = (sum_b / count as u64) as u8;

        let mx = r.max(g).max(b);
        let mn = r.min(g).min(b);
        let chroma = (mx as f64 - mn as f64) / 255.0;
        let weight = (count as f64).sqrt() * (1.0 + chroma * 1.6);

        candidates.push(Candidate { r, g, b, weight });
    }

    candidates.sort_by(|a, b| b.weight.partial_cmp(&a.weight).unwrap_or(std::cmp::Ordering::Equal));

    // Distancia adaptativa de 22.0 para conservar sutiles matices auténticos del disco
    let mut chosen: Vec<[u8; 3]> = Vec::new();
    for c in &candidates {
        let too_close = chosen.iter().any(|ex| {
            let dr = ex[0] as f64 - c.r as f64;
            let dg = ex[1] as f64 - c.g as f64;
            let db = ex[2] as f64 - c.b as f64;
            (dr * dr + dg * dg + db * db).sqrt() < 22.0
        });

        if !too_close {
            chosen.push([c.r, c.g, c.b]);
            if chosen.len() == 4 {
                break;
            }
        }
    }

    if !chosen.is_empty() {
        let prime = chosen[0];
        let (ph, pl, ps) = rgb_to_hls(prime[0] as f64 / 255.0, prime[1] as f64 / 255.0, prime[2] as f64 / 255.0);

        // Si la carátula es de baja saturación (sepia, blanco y negro, escala de grises o tonos oscuros neutros),
        // mantenemos la elegancia sin inventar tonos verdes o magentas chillones.
        let is_neutral = ps < 0.12;

        while chosen.len() < 4 {
            if is_neutral {
                if chosen.len() == 1 {
                    let r = ((prime[0] as f64) * 0.45).round() as u8;
                    let g = ((prime[1] as f64) * 0.45).round() as u8;
                    let b = ((prime[2] as f64) * 0.45).round() as u8;
                    chosen.push([r, g, b]);
                } else if chosen.len() == 2 {
                    let r = ((prime[0] as f64) * 1.25 + 15.0).min(220.0).round() as u8;
                    let g = ((prime[1] as f64) * 1.25 + 15.0).min(220.0).round() as u8;
                    let b = ((prime[2] as f64) * 1.25 + 15.0).min(220.0).round() as u8;
                    chosen.push([r, g, b]);
                } else {
                    let r = ((prime[0] as f64) * 0.70 + 8.0).min(200.0).round() as u8;
                    let g = ((prime[1] as f64) * 0.70 + 8.0).min(200.0).round() as u8;
                    let b = ((prime[2] as f64) * 0.70 + 8.0).min(200.0).round() as u8;
                    chosen.push([r, g, b]);
                }
            } else {
                if chosen.len() == 1 {
                    let (r, g, b) = hls_to_rgb(ph, (pl * 0.55).max(0.12), ps * 0.9);
                    chosen.push([r, g, b]);
                } else if chosen.len() == 2 {
                    let (r, g, b) = hls_to_rgb(ph, (pl * 1.35 + 0.1).min(0.70), (ps * 1.15).min(1.0));
                    chosen.push([r, g, b]);
                } else {
                    let (r, g, b) = hls_to_rgb(ph, 0.08, ps * 0.5);
                    chosen.push([r, g, b]);
                }
            }
        }
        return Some(chosen);
    }

    Some(fallback_palette(""))
}

fn fallback_palette(_seed_str: &str) -> Vec<[u8; 3]> {
    vec![
        [26, 30, 42],
        [45, 52, 70],
        [18, 20, 28],
        [60, 68, 92],
    ]
}

fn rgb_to_hls(r: f64, g: f64, b: f64) -> (f64, f64, f64) {
    let mx = r.max(g).max(b);
    let mn = r.min(g).min(b);
    let l = (mx + mn) / 2.0;
    if (mx - mn).abs() < 1e-6 {
        return (0.0, l, 0.0);
    }
    let d = mx - mn;
    let s = if l > 0.5 { d / (2.0 - mx - mn) } else { d / (mx + mn) };
    let mut h = if (mx - r).abs() < 1e-6 {
        (g - b) / d + (if g < b { 6.0 } else { 0.0 })
    } else if (mx - g).abs() < 1e-6 {
        (b - r) / d + 2.0
    } else {
        (r - g) / d + 4.0
    };
    h /= 6.0;
    (h, l, s)
}

fn hls_to_rgb(h: f64, l: f64, s: f64) -> (u8, u8, u8) {
    if s.abs() < 1e-6 {
        let v = (l * 255.0).round().clamp(0.0, 255.0) as u8;
        return (v, v, v);
    }
    let q = if l < 0.5 { l * (1.0 + s) } else { l + s - l * s };
    let p = 2.0 * l - q;
    let r = hue_to_rgb(p, q, h + 1.0 / 3.0);
    let g = hue_to_rgb(p, q, h);
    let b = hue_to_rgb(p, q, h - 1.0 / 3.0);
    (
        (r * 255.0).round().clamp(0.0, 255.0) as u8,
        (g * 255.0).round().clamp(0.0, 255.0) as u8,
        (b * 255.0).round().clamp(0.0, 255.0) as u8,
    )
}

fn hue_to_rgb(p: f64, q: f64, mut t: f64) -> f64 {
    t = t.rem_euclid(1.0);
    if t < 1.0 / 6.0 {
        return p + (q - p) * 6.0 * t;
    }
    if t < 1.0 / 2.0 {
        return q;
    }
    if t < 2.0 / 3.0 {
        return p + (q - p) * (2.0 / 3.0 - t) * 6.0;
    }
    p
}

#[derive(Deserialize)]
struct DownloadOneReq {
    id: String,
    #[serde(default = "default_true")]
    has_cover: bool,
}

fn default_true() -> bool {
    true
}

async fn handle_download_one(
    State(state): State<AppState>,
    Json(payload): Json<DownloadOneReq>,
) -> impl IntoResponse {
    let sid = payload.id;
    let nav_url = state.navidrome_url.read().await.clone();
    let song_path = state.songs_dir.join(format!("{}.audio", sid));
    let cover_path = state.covers_dir.join(format!("{}.jpg", sid));

    if !song_path.exists() {
        let stream_url = format!("{}/api/orfeo/stream/{}", nav_url, sid);
        let part_path = state.songs_dir.join(format!("{}.audio.part", sid));
        if let Ok(resp) = state.client.get(&stream_url).timeout(Duration::from_secs(45)).send().await {
            if resp.status().is_success() {
                if let Ok(mut file) = File::create(&part_path).await {
                    let mut stream = resp.bytes_stream();
                    while let Some(chunk_res) = stream.next().await {
                        if let Ok(chunk) = chunk_res {
                            let _ = tokio::io::AsyncWriteExt::write_all(&mut file, &chunk).await;
                        }
                    }
                    let _ = fs::rename(&part_path, &song_path).await;
                }
            }
        }
    }

    if payload.has_cover && !cover_path.exists() {
        let cover_url = format!("{}/api/orfeo/cover/{}", nav_url, sid);
        if let Ok(resp) = state.client.get(&cover_url).timeout(Duration::from_secs(10)).send().await {
            if resp.status().is_success() {
                if let Ok(bytes) = resp.bytes().await {
                    if bytes.len() > 500 {
                        let _ = fs::write(&cover_path, bytes).await;
                    }
                }
            }
        }
    }

    let local_count = get_local_song_ids(&state.songs_dir).await.len();
    Json(json!({
        "ok": true,
        "id": sid,
        "local_count": local_count
    }))
}

#[derive(Deserialize)]
struct DeleteOneReq {
    id: String,
}

async fn handle_delete_one(
    State(state): State<AppState>,
    Json(payload): Json<DeleteOneReq>,
) -> impl IntoResponse {
    let song_path = state.songs_dir.join(format!("{}.audio", payload.id));
    if song_path.exists() {
        let _ = fs::remove_file(&song_path).await;
    }
    let local_count = get_local_song_ids(&state.songs_dir).await.len();
    Json(json!({
        "ok": true,
        "id": payload.id,
        "local_count": local_count
    }))
}

#[derive(Deserialize)]
struct SyncAllReq {
    #[serde(default = "default_action")]
    action: String,
    #[serde(default)]
    songs: Vec<Value>,
}

fn default_action() -> String {
    "start".to_string()
}

async fn handle_sync_all(
    State(state): State<AppState>,
    Json(payload): Json<SyncAllReq>,
) -> impl IntoResponse {
    if payload.action == "stop" {
        let mut st = state.sync_state.lock().await;
        st.stop_requested = true;
        return Json(json!({ "ok": true, "status": "stopping" }));
    }

    {
        let mut st = state.sync_state.lock().await;
        if st.running {
            return Json(json!({ "ok": true, "status": "already_running" }));
        }
        st.running = true;
        st.stop_requested = false;
    }

    let mut songs = payload.songs;
    if songs.is_empty() && state.catalog_file.exists() {
        if let Ok(data) = fs::read_to_string(&state.catalog_file).await {
            if let Ok(list) = serde_json::from_str::<Vec<Value>>(&data) {
                songs = list;
            }
        }
    }

    tokio::spawn(async move {
        let local_ids: HashSet<String> = get_local_song_ids(&state.songs_dir).await.into_iter().collect();
        let pending: Vec<Value> = songs
            .iter()
            .filter(|s| {
                s.get("id").and_then(|v| v.as_str()).map(|id| !local_ids.contains(id)).unwrap_or(false)
            })
            .cloned()
            .collect();

        {
            let mut st = state.sync_state.lock().await;
            st.total = songs.len();
            st.done = songs.len().saturating_sub(pending.len());
        }

        for song in pending {
            {
                let st = state.sync_state.lock().await;
                if st.stop_requested {
                    break;
                }
            }

            if let Some(sid) = song.get("id").and_then(|v| v.as_str()) {
                let title = song.get("title").and_then(|v| v.as_str()).unwrap_or(sid).to_string();
                {
                    let mut st = state.sync_state.lock().await;
                    st.current_title = title;
                }

                let song_path = state.songs_dir.join(format!("{}.audio", sid));
                let nav_url = state.navidrome_url.read().await.clone();
                let stream_url = format!("{}/api/orfeo/stream/{}", nav_url, sid);
                let part_path = state.songs_dir.join(format!("{}.audio.part", sid));

                if let Ok(resp) = state.client.get(&stream_url).timeout(Duration::from_secs(45)).send().await {
                    if resp.status().is_success() {
                        if let Ok(mut file) = File::create(&part_path).await {
                            let mut stream = resp.bytes_stream();
                            while let Some(chunk_res) = stream.next().await {
                                if let Ok(chunk) = chunk_res {
                                    let _ = tokio::io::AsyncWriteExt::write_all(&mut file, &chunk).await;
                                }
                            }
                            let _ = fs::rename(&part_path, &song_path).await;
                        }
                    }
                }

                let has_cover = song.get("has_cover").and_then(|v| v.as_bool()).unwrap_or(true);
                let cover_path = state.covers_dir.join(format!("{}.jpg", sid));
                if has_cover && !cover_path.exists() {
                    let cover_url = format!("{}/api/orfeo/cover/{}", nav_url, sid);
                    if let Ok(resp) = state.client.get(&cover_url).timeout(Duration::from_secs(10)).send().await {
                        if resp.status().is_success() {
                            if let Ok(bytes) = resp.bytes().await {
                                if bytes.len() > 500 {
                                    let _ = fs::write(&cover_path, bytes).await;
                                }
                            }
                        }
                    }
                }

                let mut st = state.sync_state.lock().await;
                st.done += 1;
            }
        }

        let mut st = state.sync_state.lock().await;
        st.running = false;
        st.current_title = String::new();
    });

    Json(json!({ "ok": true, "status": "started" }))
}
