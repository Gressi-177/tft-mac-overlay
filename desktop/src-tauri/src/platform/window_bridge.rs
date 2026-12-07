use super::current_platform;
use tauri::{AppHandle, Manager, WebviewWindow};

pub fn apply_native_window_styles(app: &AppHandle) {
    if let Some(dock) = app.get_webview_window("top-dock") {
        apply_win_style(&dock, true, true, false);
    }
    if let Some(palette) = app.get_webview_window("quick-palette") {
        apply_win_style(&palette, false, true, false);
    }
    if let Some(ar) = app.get_webview_window("spatial-ar") {
        apply_win_style(&ar, true, true, true);
    }
}

pub fn apply_win_style(win: &WebviewWindow, non_activating: bool, capture_excluded: bool, click_through: bool) {
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        let _ = current_platform().apply_overlay_styles(hwnd.0 as isize, non_activating, capture_excluded);
        if click_through { let _ = current_platform().set_ghost_mode(hwnd.0 as isize, true); }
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
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        let _ = current_platform().set_ghost_mode(hwnd.0 as isize, click_through);
    }
    #[cfg(target_os = "macos")]
    {
        let w = win.clone();
        let _ = win.run_on_main_thread(move || {
            if let Ok(ns) = w.ns_window() {
                let _ = current_platform().set_ghost_mode(ns as isize, click_through);
            }
        });
    }
    #[cfg(not(any(windows, target_os = "macos")))]
    let _ = (win, click_through);
}
