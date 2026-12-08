use super::current_platform;
use crate::app_state::AppState;
use crate::storage::sqlite_db::SqliteDb;
use tauri::{AppHandle, Manager, PhysicalPosition, Position, WebviewWindow};

pub fn apply_native_window_styles(app: &AppHandle) {
    if let Some(dock) = app.get_webview_window("top-dock") {
        apply_win_style(&dock, true, false, false);
    }
    if let Some(palette) = app.get_webview_window("quick-palette") {
        apply_win_style(&palette, false, false, false);
    }
    if let Some(ar) = app.get_webview_window("spatial-ar") {
        apply_win_style(&ar, true, true, true);
    }
}

pub fn reassert_overlay_topmost(app: &AppHandle) {
    #[cfg(windows)]
    if let Some(dock) = app.get_webview_window("top-dock") {
        if dock.is_visible().unwrap_or(false) {
            if let Ok(hwnd) = dock.hwnd() {
                super::windows::reassert_topmost(hwnd.0 as isize);
            }
        }
    }
    #[cfg(not(windows))]
    let _ = app;
}

pub fn restore_top_dock_pos(app: &AppHandle, db: &SqliteDb) {
    let Ok(Some(raw)) = db.get_kv_json("top_dock_pos") else { return; };
    let Ok(val) = serde_json::from_str::<serde_json::Value>(&raw) else { return; };
    let (Some(x), Some(y)) = (val.get("x").and_then(|v| v.as_i64()), val.get("y").and_then(|v| v.as_i64())) else { return; };
    if (-100..7680).contains(&x) && (-20..4320).contains(&y) {
        if let Some(dock) = app.get_webview_window("top-dock") {
            let _ = dock.set_position(Position::Physical(PhysicalPosition::new(x as i32, y as i32)));
        }
    }
}

pub fn flush_pending_dock_pos(state: &AppState) {
    let moved = state.pending_dock_pos.lock().ok().and_then(|mut g| g.take());
    if let Some((x, y)) = moved {
        let payload = serde_json::json!({ "x": x, "y": y }).to_string();
        let _ = state.db.set_kv_json("top_dock_pos", &payload);
    }
}

pub fn apply_win_style(win: &WebviewWindow, non_activating: bool, capture_excluded: bool, click_through: bool) {
    let _ = win.set_ignore_cursor_events(click_through);
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        let _ = current_platform().apply_overlay_styles(hwnd.0 as isize, non_activating, capture_excluded);
    }
    #[cfg(target_os = "macos")]
    {
        let w = win.clone();
        let _ = win.run_on_main_thread(move || {
            if let Ok(ns) = w.ns_window() {
                let _ = current_platform().apply_overlay_styles(ns as isize, non_activating, capture_excluded);
                if click_through { let _ = current_platform().set_ghost_mode(ns as isize, true); }
            }
        });
    }
    #[cfg(not(any(windows, target_os = "macos")))]
    let _ = (win, non_activating, capture_excluded, click_through);
}

pub fn apply_win_ghost_mode(win: &WebviewWindow, click_through: bool) {
    let _ = win.set_ignore_cursor_events(click_through);
    #[cfg(target_os = "macos")]
    {
        let w = win.clone();
        let _ = win.run_on_main_thread(move || {
            if let Ok(ns) = w.ns_window() {
                let _ = current_platform().set_ghost_mode(ns as isize, click_through);
            }
        });
    }
}
