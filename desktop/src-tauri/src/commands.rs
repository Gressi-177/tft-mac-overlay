use crate::app_state::{ensure_meta_hub_window, AppState};
use crate::platform::current_platform;
use crate::riot_sensor::RiotSensorSnapshot;
use crate::storage::license_repo::{
    activate_license, entitlement_snapshot, verify_saved_license, EntitlementSnapshot, LicenseStatus,
};
use crate::storage::trial_quota::start_free_trial_session;
use crate::storage::playbook_repo::{
    delete_user_playbook, load_bootstrap_bundle, upsert_user_playbook, BootstrapBundle,
};
use crate::storage::sqlite_db::now_epoch_secs;
use serde_json::Value;
use tauri::{AppHandle, Emitter, LogicalSize, Manager, Size, State};

#[tauri::command]
pub fn get_bootstrap_bundle(state: State<'_, AppState>) -> Result<BootstrapBundle, String> {
    load_bootstrap_bundle(&state.db, &state.seeds_dir)
}

#[tauri::command]
pub fn get_sensor_snapshot(state: State<'_, AppState>) -> Result<RiotSensorSnapshot, String> {
    state
        .latest_sensor
        .lock()
        .map(|g| g.clone())
        .map_err(|_| "sensor lock failed".to_string())
}

#[tauri::command]
pub fn get_overlay_flags(state: State<'_, AppState>) -> Result<Value, String> {
    let pinned = state.pinned_comp_id.lock().ok().and_then(|g| g.clone());
    let server = state.server_url.lock().map(|g| g.clone()).unwrap_or_default();
    Ok(serde_json::json!({
        "ghostMode": state.ghost_mode.load(std::sync::atomic::Ordering::SeqCst),
        "calibrationMode": state.calibration_mode.load(std::sync::atomic::Ordering::SeqCst),
        "pinnedCompId": pinned,
        "serverUrl": server,
        "hardwareId": current_platform().hardware_id(),
        "osPlatform": current_platform().os_platform()
    }))
}

#[tauri::command]
pub fn set_pinned_comp(app: AppHandle, state: State<'_, AppState>, comp_id: Option<String>, team_code: Option<String>) -> Result<(), String> {
    if let Ok(mut guard) = state.pinned_comp_id.lock() {
        *guard = comp_id.clone();
    }
    if let Some(code) = team_code.as_deref().filter(|s| !s.is_empty()) {
        let _ = current_platform().copy_clipboard_text(code);
    }
    let _ = app.emit("pinned-comp-changed", serde_json::json!({ "compId": comp_id }));
    Ok(())
}

#[tauri::command]
pub fn copy_to_clipboard(text: String) -> Result<(), String> {
    current_platform().copy_clipboard_text(&text)
}

#[tauri::command]
pub fn set_top_dock_expanded(app: AppHandle, expanded: bool) -> Result<(), String> {
    let (w, h) = if expanded { (468.0, 168.0) } else { (360.0, 40.0) };
    set_top_dock_bounds(app, w, h)
}

#[tauri::command]
pub fn set_top_dock_bounds(app: AppHandle, width: f64, height: f64) -> Result<(), String> {
    if let Some(win) = app.get_webview_window("top-dock") {
        let w = width.clamp(260.0, 560.0);
        let h = height.clamp(36.0, 580.0);
        win.set_size(Size::Logical(LogicalSize::new(w, h))).map_err(|e| e.to_string())?;
    }
    Ok(())
}

#[tauri::command]
pub fn start_top_dock_drag(app: AppHandle) -> Result<(), String> {
    if let Some(win) = app.get_webview_window("top-dock") {
        win.start_dragging().map_err(|e| e.to_string())?;
    }
    Ok(())
}

#[tauri::command]
pub fn set_ghost_mode_cmd(app: AppHandle, state: State<'_, AppState>, enabled: bool) -> Result<(), String> {
    state.ghost_mode.store(enabled, std::sync::atomic::Ordering::SeqCst);
    if let Some(win) = app.get_webview_window("top-dock") {
        crate::apply_win_ghost_mode(&win, enabled);
    }
    let _ = app.emit("ghost-mode-changed", serde_json::json!({ "enabled": enabled }));
    Ok(())
}

#[tauri::command]
pub fn open_meta_hub(app: AppHandle) -> Result<(), String> {
    ensure_meta_hub_window(&app).map(|_| ())
}

#[tauri::command]
pub fn open_quick_palette(app: AppHandle, state: State<'_, AppState>) -> Result<(), String> {
    state.capture_foreground_before_palette();
    if let Some(win) = app.get_webview_window("quick-palette") {
        let _ = win.show();
        let _ = win.set_focus();
        let _ = app.emit("quick-palette-opened", serde_json::json!({}));
    }
    Ok(())
}

#[tauri::command]
pub fn dismiss_quick_palette(app: AppHandle, state: State<'_, AppState>) -> Result<(), String> {
    let _ = state.restore_last_game_focus();
    if let Some(win) = app.get_webview_window("quick-palette") {
        let _ = win.hide();
    }
    Ok(())
}

#[tauri::command]
pub fn get_entitlement(state: State<'_, AppState>) -> Result<EntitlementSnapshot, String> {
    Ok(entitlement_snapshot(&state.db, now_epoch_secs()))
}

#[tauri::command]
pub async fn activate_pro_license(state: State<'_, AppState>, license_key: String, server_url: String) -> Result<LicenseStatus, String> {
    if let Ok(mut s) = state.server_url.lock() {
        *s = server_url.clone();
    }
    activate_license(&state.db, current_platform(), &license_key, &server_url).await
}

#[tauri::command]
pub async fn verify_pro_license(state: State<'_, AppState>) -> Result<Option<LicenseStatus>, String> {
    Ok(verify_saved_license(&state.db, current_platform()).await)
}

#[tauri::command]
pub fn start_pro_trial(state: State<'_, AppState>) -> Result<EntitlementSnapshot, String> {
    start_free_trial_session(&state.db, now_epoch_secs())?;
    Ok(entitlement_snapshot(&state.db, now_epoch_secs()))
}

#[tauri::command]
pub fn save_user_playbook(state: State<'_, AppState>, playbook: Value) -> Result<(), String> {
    let bytes = serde_json::to_vec(&playbook).map_err(|e| e.to_string())?;
    if bytes.len() > 65_536 {
        return Err("Playbook exceeds 64KB limit".into());
    }
    upsert_user_playbook(&state.db, &playbook)
}

#[tauri::command]
pub fn remove_user_playbook(state: State<'_, AppState>, id: String) -> Result<(), String> {
    delete_user_playbook(&state.db, &id)
}

#[tauri::command]
pub fn save_hud_calibration(state: State<'_, AppState>, resolution_key: String, profile: Value) -> Result<(), String> {
    let bytes = serde_json::to_vec(&profile).map_err(|e| e.to_string())?;
    if bytes.len() > 16_384 || resolution_key.len() > 64 {
        return Err("Calibration payload too large".into());
    }
    state.db.save_hud_calibration(&resolution_key, false, &profile)
}

#[tauri::command]
pub fn get_cloud_player_stats_url(state: State<'_, AppState>, riot_id: String, region: Option<String>) -> Result<String, String> {
    let base = state.server_url.lock().map(|g| g.clone()).unwrap_or_default();
    let reg = url_encode(&region.unwrap_or_else(|| "VN2".into()));
    Ok(format!("{}/api/v1/player/{}?region={}", base.trim_end_matches('/'), url_encode(&riot_id), reg))
}

fn url_encode(input: &str) -> String {
    input.bytes().map(|b| match b {
        b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' => (b as char).to_string(),
        _ => format!("%{b:02X}"),
    }).collect()
}
