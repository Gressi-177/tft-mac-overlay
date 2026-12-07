use crate::app_state::{ensure_meta_hub_window, AppState};
use crate::platform::current_platform;
use tauri::{AppHandle, Emitter, Manager};
use tauri_plugin_global_shortcut::{GlobalShortcutExt, ShortcutState};

pub fn register_hotkeys(app: &AppHandle) {
    let gs = app.global_shortcut();

    bind_shortcut(app, gs, "Alt+T", |app| {
        if let Some(win) = app.get_webview_window("top-dock") {
            let visible = win.is_visible().unwrap_or(true);
            if visible {
                let _ = win.hide();
            } else {
                let _ = win.show();
            }
        }
    });

    bind_shortcut(app, gs, "Alt+S", |app| {
        app.state::<AppState>().request_manual_scan();
        let _ = app.emit("manual-scan-requested", serde_json::json!({ "source": "hotkey" }));
    });

    bind_shortcut(app, gs, "Alt+M", |app| {
        if let Some(hub) = app.get_webview_window("meta-hub") {
            if hub.is_visible().unwrap_or(false) {
                let _ = hub.hide();
            } else {
                let _ = hub.show();
                let _ = hub.set_focus();
            }
        } else {
            let _ = ensure_meta_hub_window(app);
        }
    });

    bind_shortcut(app, gs, "Alt+G", |app| {
        let state = app.state::<AppState>();
        let next = state.toggle_ghost_mode();
        if let Some(win) = app.get_webview_window("top-dock") {
            #[cfg(windows)]
            if let Ok(hwnd) = win.hwnd() {
                let _ = current_platform().set_ghost_mode(hwnd.0 as isize, next);
            }
        }
        let _ = app.emit("ghost-mode-changed", serde_json::json!({ "enabled": next }));
    });

    bind_shortcut(app, gs, "Alt+C", |app| {
        let state = app.state::<AppState>();
        let next = state.toggle_calibration_mode();
        let game = current_platform().locate_game_window();
        crate::vision::scan_coordinator::sync_spatial_ar_window(app, game.as_ref());
        let _ = app.emit("calibration-mode-changed", serde_json::json!({ "enabled": next }));
    });

    bind_shortcut(app, gs, "Alt+K", |app| {
        let state = app.state::<AppState>();
        if let Some(win) = app.get_webview_window("quick-palette") {
            if win.is_visible().unwrap_or(false) {
                let _ = state.restore_last_game_focus();
                let _ = win.hide();
            } else {
                state.capture_foreground_before_palette();
                let _ = win.show();
                let _ = win.set_focus();
                let _ = app.emit("quick-palette-opened", serde_json::json!({}));
            }
        }
    });
}

fn bind_shortcut<F>(app: &AppHandle, gs: &tauri_plugin_global_shortcut::GlobalShortcut<tauri::Wry>, key: &str, handler: F)
where
    F: Fn(&AppHandle) + Send + Sync + 'static,
{
    let app_handle = app.clone();
    if let Err(err) = gs.on_shortcut(key, move |_app, _shortcut, event| {
        if event.state == ShortcutState::Pressed {
            handler(&app_handle);
        }
    }) {
        eprintln!("[hotkey] skipped {key}: {err}");
    }
}
