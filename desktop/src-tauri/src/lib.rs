use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::sync::atomic::{AtomicU64, AtomicU8, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tauri::webview::WebviewBuilder;
use tauri::window::WindowBuilder;
use tauri::{AppHandle, Emitter, LogicalPosition, LogicalSize, Manager, State, WebviewUrl};
use tauri_plugin_updater::UpdaterExt;
use url::Url;

const DIRECT_SITE_BRIDGE_JS: &str = include_str!("../../../shared/direct_site_bridge.js");

/// WebView2 browser args (Windows only; ignored elsewhere). Keeps wry's default
/// `--disable-features` and allows programmatic play() without a user gesture.
/// Must be identical for every webview sharing the default data directory.
const WEBVIEW2_BROWSER_ARGS: &str = "--disable-features=msWebOOUI,msPdfOOUI,msSmartScreenProtection --autoplay-policy=no-user-gesture-required";

/// Delays for the setInitialState fallback after navigating to a direct site,
/// used only if the bridge's `direct_ready` event has not arrived yet.
const DIRECT_INIT_FALLBACK_DELAYS_MS: [u64; 2] = [1500, 4000];

struct PendingServerLoad {
    payload: Value,
    start_seconds: f64,
    should_play: bool,
    issued_at: Instant,
}

#[derive(Default)]
struct PlayerState {
    mode: AtomicU8,
    /// Incremented on every direct-site navigation or clear_media.
    nav_gen: Arc<AtomicU64>,
    /// Last `nav_gen` for which `direct_ready` was received.
    ready_gen: Arc<AtomicU64>,
    /// Deferred ServerPlayer loadMedia payload waiting for `api_ready` after navigate.
    pending_server_load: Mutex<Option<PendingServerLoad>>,
}

#[repr(u8)]
#[derive(Clone, Copy, PartialEq, Eq, Default)]
enum PlayerMode {
    #[default]
    ServerPlayer = 0,
    DirectSite = 1,
}

impl PlayerState {
    fn mode(&self) -> PlayerMode {
        match self.mode.load(Ordering::SeqCst) {
            1 => PlayerMode::DirectSite,
            _ => PlayerMode::ServerPlayer,
        }
    }

    fn set_mode(&self, mode: PlayerMode) {
        self.mode.store(mode as u8, Ordering::SeqCst);
    }

    fn set_pending_server_load(&self, load: Option<PendingServerLoad>) {
        *self
            .pending_server_load
            .lock()
            .unwrap_or_else(|e| e.into_inner()) = load;
    }

    fn take_pending_server_load(&self) -> Option<PendingServerLoad> {
        self.pending_server_load
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .take()
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct LoadMediaArgs {
    provider: String,
    video_id: String,
    embed_url: String,
    source_url: String,
    server_player_url: String,
    start_seconds: f64,
    should_play: bool,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct BoundsArgs {
    x: f64,
    y: f64,
    width: f64,
    height: f64,
}

fn finite_non_neg(v: f64) -> f64 {
    if v.is_finite() && v > 0.0 {
        v
    } else {
        0.0
    }
}

fn is_allowed_vk_url(u: &Url) -> bool {
    if u.scheme() != "https" && u.scheme() != "http" {
        return false;
    }
    match u.host_str().map(|h| h.to_ascii_lowercase()) {
        Some(h) => {
            h == "vk.com"
                || h.ends_with(".vk.com")
                || h == "vkvideo.ru"
                || h.ends_with(".vkvideo.ru")
        }
        None => false,
    }
}

fn direct_url_for(provider: &str, video_id: &str, source_url: &str) -> Option<Url> {
    match provider {
        "youtube" => {
            if video_id.is_empty()
                || video_id.len() > 32
                || !video_id
                    .chars()
                    .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
            {
                return None;
            }
            Url::parse(&format!("https://www.youtube.com/watch?v={video_id}")).ok()
        }
        "vk" => {
            if !source_url.is_empty() {
                if let Ok(u) = Url::parse(source_url) {
                    if is_allowed_vk_url(&u) {
                        return Some(u);
                    }
                }
            }
            if video_id.is_empty()
                || !video_id
                    .chars()
                    .all(|c| c.is_ascii_digit() || c == '_' || c == '-')
            {
                return None;
            }
            Url::parse(&format!("https://vkvideo.ru/video{video_id}")).ok()
        }
        _ => None,
    }
}

#[tauri::command]
fn player_event(app: AppHandle, state: State<PlayerState>, payload: Value) {
    match payload.get("type").and_then(Value::as_str) {
        Some("direct_ready") => {
            state
                .ready_gen
                .store(state.nav_gen.load(Ordering::SeqCst), Ordering::SeqCst);
        }
        Some("api_ready") => {
            if state.mode() == PlayerMode::ServerPlayer {
                if let Some(pending) = state.take_pending_server_load() {
                    if let Some(wv) = app.get_webview("player") {
                        let elapsed = if pending.should_play {
                            pending.issued_at.elapsed().as_secs_f64().min(15.0)
                        } else {
                            0.0
                        };
                        let start = finite_non_neg(pending.start_seconds + elapsed);
                        let play = if pending.should_play { "true" } else { "false" };
                        let js = format!(
                            "window.usPlayerAPI && window.usPlayerAPI.loadMedia({}, {start}, {play});",
                            pending.payload
                        );
                        if let Err(e) = wv.eval(&js) {
                            eprintln!("[us] api_ready loadMedia eval failed: {e}");
                        }
                    }
                }
            }
        }
        _ => {}
    }
    let _ = app.emit_to("main", "player-event", payload);
}

#[tauri::command]
fn set_player_bounds(app: AppHandle, bounds: BoundsArgs) -> Result<(), String> {
    if let Some(wv) = app.get_webview("player") {
        let w = bounds.width.max(1.0);
        let h = bounds.height.max(1.0);
        wv.set_position(LogicalPosition::new(bounds.x, bounds.y))
            .map_err(|e| e.to_string())?;
        wv.set_size(LogicalSize::new(w, h))
            .map_err(|e| e.to_string())?;
    }
    Ok(())
}

#[tauri::command]
fn load_media(
    app: AppHandle,
    state: State<PlayerState>,
    args: LoadMediaArgs,
) -> Result<(), String> {
    let wv = app
        .get_webview("player")
        .ok_or_else(|| "player webview not found".to_string())?;

    if let Some(direct_url) = direct_url_for(&args.provider, &args.video_id, &args.source_url) {
        state.set_pending_server_load(None);
        state.set_mode(PlayerMode::DirectSite);
        let current = wv.url().ok().map(|u| u.to_string()).unwrap_or_default();
        if current == direct_url.as_str() {
            let start = finite_non_neg(args.start_seconds);
            let play = if args.should_play { "true" } else { "false" };
            let init_js = format!(
                "window.__usDirectAPI && window.__usDirectAPI.setInitialState({start}, {play});"
            );
            if let Err(e) = wv.eval(&init_js) {
                eprintln!("[us] load_media direct setInitialState eval failed: {e}");
            }
        } else {
            let gen = state.nav_gen.fetch_add(1, Ordering::SeqCst) + 1;
            wv.navigate(direct_url).map_err(|e| e.to_string())?;
            // Fallback: if direct_ready never reaches us (IPC blocked/slow),
            // still push the room position into the freshly loaded page.
            let nav_gen = Arc::clone(&state.nav_gen);
            let ready_gen = Arc::clone(&state.ready_gen);
            let app_handle = app.clone();
            let base_start = finite_non_neg(args.start_seconds);
            let should_play = args.should_play;
            let issued_at = Instant::now();
            tauri::async_runtime::spawn(async move {
                for delay in DIRECT_INIT_FALLBACK_DELAYS_MS {
                    let target = issued_at + Duration::from_millis(delay);
                    if let Some(wait) = target.checked_duration_since(Instant::now()) {
                        tokio::time::sleep(wait).await;
                    }
                    if nav_gen.load(Ordering::SeqCst) != gen || ready_gen.load(Ordering::SeqCst) == gen {
                        return;
                    }
                    let Some(wv_fallback) = app_handle.get_webview("player") else {
                        return;
                    };
                    let elapsed = if should_play { issued_at.elapsed().as_secs_f64() } else { 0.0 };
                    let start = base_start + elapsed;
                    let play = if should_play { "true" } else { "false" };
                    let js = format!(
                        "window.__usDirectAPI && window.__usDirectAPI.setInitialState({start}, {play});"
                    );
                    if let Err(e) = wv_fallback.eval(&js) {
                        eprintln!("[us] load_media fallback setInitialState eval failed: {e}");
                    }
                }
            });
        }
        return Ok(());
    }

    // Direct .mp4 / .m3u8 via server's embedded player.html
    state.nav_gen.fetch_add(1, Ordering::SeqCst);
    state.set_mode(PlayerMode::ServerPlayer);
    let payload = serde_json::json!({
        "provider": args.provider,
        "videoId": args.video_id,
        "embedUrl": args.embed_url,
        "sourceUrl": args.source_url,
    });
    let start = args.start_seconds.max(0.0);
    let mut navigated = false;
    if let Ok(player_url) = Url::parse(&args.server_player_url) {
        let current = wv.url().ok().map(|u| u.to_string()).unwrap_or_default();
        if current != player_url.as_str() {
            state.set_pending_server_load(Some(PendingServerLoad {
                payload: payload.clone(),
                start_seconds: start,
                should_play: args.should_play,
                issued_at: Instant::now(),
            }));
            wv.navigate(player_url).map_err(|e| e.to_string())?;
            navigated = true;
        }
    }
    if !navigated {
        state.set_pending_server_load(None);
        let play = if args.should_play { "true" } else { "false" };
        let js = format!(
            "window.usPlayerAPI && window.usPlayerAPI.loadMedia({payload}, {start}, {play});"
        );
        if let Err(e) = wv.eval(&js) {
            eprintln!("[us] load_media server loadMedia eval failed: {e}");
        }
    }
    Ok(())
}

#[tauri::command]
fn clear_media(app: AppHandle, state: State<PlayerState>, server_player_url: String) -> Result<(), String> {
    let wv = app
        .get_webview("player")
        .ok_or_else(|| "player webview not found".to_string())?;
    state.nav_gen.fetch_add(1, Ordering::SeqCst);
    state.set_pending_server_load(None);
    state.set_mode(PlayerMode::ServerPlayer);
    if let Ok(u) = Url::parse(&server_player_url) {
        if let Err(e) = wv.navigate(u) {
            eprintln!("[us] clear_media navigate server player failed: {e}");
        }
    } else if let Ok(blank) = Url::parse("about:blank") {
        if let Err(e) = wv.navigate(blank) {
            eprintln!("[us] clear_media navigate about:blank failed: {e}");
        }
    }
    Ok(())
}

#[tauri::command]
fn set_direct_initial_state(app: AppHandle, start_seconds: f64, should_play: bool) {
    if let Some(wv) = app.get_webview("player") {
        let start = finite_non_neg(start_seconds);
        let play = if should_play { "true" } else { "false" };
        let js = format!(
            "window.__usDirectAPI && window.__usDirectAPI.setInitialState({start}, {play});"
        );
        if let Err(e) = wv.eval(&js) {
            eprintln!("[us] set_direct_initial_state eval failed: {e}");
        }
    }
}

#[tauri::command]
fn apply_playback(app: AppHandle, state: State<PlayerState>, action: String, time: f64) {
    let Some(wv) = app.get_webview("player") else {
        return;
    };
    let mode = state.mode();
    let action_json = serde_json::to_string(&action).unwrap_or_else(|_| "\"pause\"".to_string());
    let t = finite_non_neg(time);
    let js = match mode {
        PlayerMode::DirectSite => {
            format!("window.__usDirectAPI && window.__usDirectAPI.applyPlayback({action_json}, {t});")
        }
        PlayerMode::ServerPlayer => {
            format!("window.usPlayerAPI && window.usPlayerAPI.applyPlayback({action_json}, {t});")
        }
    };
    if let Err(e) = wv.eval(&js) {
        eprintln!("[us] apply_playback eval failed: {e}");
    }
}

#[tauri::command]
fn sync_drift(
    app: AppHandle,
    state: State<PlayerState>,
    expected_time: f64,
    should_play: bool,
    force: bool,
) {
    let Some(wv) = app.get_webview("player") else {
        return;
    };
    let mode = state.mode();
    let t = finite_non_neg(expected_time);
    let play = if should_play { "true" } else { "false" };
    let force_str = if force { "true" } else { "false" };
    let js = match mode {
        PlayerMode::DirectSite => format!(
            "window.__usDirectAPI && window.__usDirectAPI.syncDrift({t}, {play}, {force_str});"
        ),
        PlayerMode::ServerPlayer => format!(
            "window.usPlayerAPI && window.usPlayerAPI.syncDrift({t}, {play}, {force_str});"
        ),
    };
    if let Err(e) = wv.eval(&js) {
        eprintln!("[us] sync_drift eval failed: {e}");
    }
}

#[tauri::command]
fn seek_by(app: AppHandle, state: State<PlayerState>, delta: f64) {
    if !delta.is_finite() {
        return;
    }
    let Some(wv) = app.get_webview("player") else {
        return;
    };
    let mode = state.mode();
    let js = match mode {
        PlayerMode::DirectSite => {
            format!("window.__usDirectAPI && window.__usDirectAPI.seekBy({delta});")
        }
        PlayerMode::ServerPlayer => format!(
            "(function(){{var v=document.querySelector('video');if(!v)return;var d=isFinite(v.duration)&&v.duration>0?v.duration:Infinity;v.currentTime=Math.max(0,Math.min(d,(v.currentTime||0)+({delta})));}})();"
        ),
    };
    if let Err(e) = wv.eval(&js) {
        eprintln!("[us] seek_by eval failed: {e}");
    }
}

#[tauri::command]
fn toggle_mute(app: AppHandle, state: State<PlayerState>) {
    let Some(wv) = app.get_webview("player") else {
        return;
    };
    let mode = state.mode();
    let js = match mode {
        PlayerMode::DirectSite => {
            "window.__usDirectAPI && window.__usDirectAPI.toggleMute();".to_string()
        }
        PlayerMode::ServerPlayer => {
            "(function(){var v=document.querySelector('video');if(!v)return;v.muted=!v.muted;})();".to_string()
        }
    };
    if let Err(e) = wv.eval(&js) {
        eprintln!("[us] toggle_mute eval failed: {e}");
    }
}

#[tauri::command]
fn open_login_window(app: AppHandle, provider: String) -> Result<(), String> {
    let (title, target_url) = match provider.as_str() {
        "vk" => ("VK Login", "https://vkvideo.ru/"),
        _ => ("YouTube Login", "https://accounts.google.com/ServiceLogin?service=youtube"),
    };
    let parsed = Url::parse(target_url).map_err(|e| e.to_string())?;
    if let Some(existing) = app.get_webview_window("login") {
        if let Err(e) = existing.navigate(parsed) {
            eprintln!("[us] open_login_window navigate failed: {e}");
        }
        let _ = existing.set_focus();
        return Ok(());
    }
    tauri::WebviewWindowBuilder::new(&app, "login", WebviewUrl::External(parsed))
        .additional_browser_args(WEBVIEW2_BROWSER_ARGS)
        .title(title)
        .inner_size(960.0, 700.0)
        .build()
        .map_err(|e| e.to_string())?;
    Ok(())
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct UpdateInfo {
    available: bool,
    current_version: String,
    version: Option<String>,
    body: Option<String>,
}

#[tauri::command]
async fn check_update(app: AppHandle) -> Result<UpdateInfo, String> {
    let current_version = app.package_info().version.to_string();
    let updater = app.updater().map_err(|e| e.to_string())?;
    match updater.check().await.map_err(|e| e.to_string())? {
        Some(update) => Ok(UpdateInfo {
            available: true,
            current_version,
            version: Some(update.version.clone()),
            body: update.body.clone(),
        }),
        None => Ok(UpdateInfo {
            available: false,
            current_version,
            version: None,
            body: None,
        }),
    }
}

#[tauri::command]
fn load_initial_config(app: AppHandle) -> Option<Value> {
    let mut candidates = Vec::new();
    if let Ok(dir) = app.path().app_config_dir() {
        candidates.push(dir.join("config.json"));
    }
    if let Ok(xdg) = std::env::var("XDG_CONFIG_HOME") {
        if !xdg.trim().is_empty() {
            candidates.push(std::path::PathBuf::from(xdg).join("dev.uswatch.us").join("config.json"));
        }
    }
    if let Ok(home) = std::env::var("HOME") {
        if !home.trim().is_empty() {
            candidates.push(
                std::path::PathBuf::from(home)
                    .join(".config")
                    .join("dev.uswatch.us")
                    .join("config.json"),
            );
        }
    }
    for path in candidates {
        if let Ok(raw) = std::fs::read_to_string(&path) {
            if let Ok(val) = serde_json::from_str::<Value>(&raw) {
                return Some(val);
            }
        }
    }
    None
}

#[tauri::command]
async fn install_update(app: AppHandle) -> Result<bool, String> {
    let updater = app.updater().map_err(|e| e.to_string())?;
    let Some(update) = updater.check().await.map_err(|e| e.to_string())? else {
        return Ok(false);
    };
    update
        .download_and_install(|_, _| {}, || {})
        .await
        .map_err(|e| e.to_string())?;
    Ok(true)
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(tauri_plugin_process::init())
        .manage(PlayerState::default())
        .invoke_handler(tauri::generate_handler![
            player_event,
            set_player_bounds,
            load_media,
            clear_media,
            set_direct_initial_state,
            apply_playback,
            sync_drift,
            seek_by,
            toggle_mute,
            open_login_window,
            load_initial_config,
            check_update,
            install_update,
        ])
        .setup(|app| {
            let win_w = 1280.0_f64;
            let win_h = 760.0_f64;
            let top_bar = 52.0_f64;
            let sidebar_w = 320.0_f64;

            let window = WindowBuilder::new(app, "root")
                .title("us")
                .inner_size(win_w, win_h)
                .min_inner_size(860.0, 540.0)
                .build()?;

            let _main_wv = window.add_child(
                WebviewBuilder::new("main", WebviewUrl::App("index.html".into()))
                    .additional_browser_args(WEBVIEW2_BROWSER_ARGS),
                LogicalPosition::new(0.0, 0.0),
                LogicalSize::new(win_w, win_h),
            )?;

            let _player_wv = window.add_child(
                WebviewBuilder::new("player", WebviewUrl::External(Url::parse("about:blank")?))
                    .initialization_script_for_all_frames(DIRECT_SITE_BRIDGE_JS)
                    .additional_browser_args(WEBVIEW2_BROWSER_ARGS),
                LogicalPosition::new(0.0, top_bar),
                LogicalSize::new((win_w - sidebar_w).max(200.0), (win_h - top_bar).max(200.0)),
            )?;

            let app_handle = app.handle().clone();
            window.on_window_event(move |event| {
                if let tauri::WindowEvent::Resized(phys_size) = event {
                    if let Some(root_win) = app_handle.get_window("root") {
                        let scale = root_win.scale_factor().unwrap_or(1.0);
                        let logical = phys_size.to_logical::<f64>(scale);
                        if let Some(main_wv) = app_handle.get_webview("main") {
                            let _ = main_wv.set_size(LogicalSize::new(
                                logical.width.max(1.0),
                                logical.height.max(1.0),
                            ));
                        }
                    }
                }
            });

            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running us desktop");
}
