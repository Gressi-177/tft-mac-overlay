use super::{sha256_prefix32, windows_sys, GameWindowBounds, PlatformOverlay, RiotPaths};
use std::path::PathBuf;
use windows::Win32::Foundation::{HWND, LPARAM};
use windows::Win32::Graphics::Dwm::{
    DwmSetWindowAttribute, DWMNCRP_DISABLED, DWMWA_NCRENDERING_POLICY,
    DWMWA_TRANSITIONS_FORCEDISABLED, DWMWA_WINDOW_CORNER_PREFERENCE, DWMWCP_DONOTROUND,
};
use windows::Win32::UI::WindowsAndMessaging::{
    EnumWindows, GetForegroundWindow, GetWindowLongPtrW, SetForegroundWindow,
    SetWindowDisplayAffinity, SetWindowLongPtrW, SetWindowPos, GWL_EXSTYLE, HWND_TOPMOST,
    SWP_FRAMECHANGED, SWP_NOACTIVATE, SWP_NOMOVE, SWP_NOSIZE, WDA_EXCLUDEFROMCAPTURE, WDA_NONE,
    WS_EX_LAYERED, WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_EX_TOPMOST, WS_EX_TRANSPARENT,
};

pub struct WindowsPlatform;
pub static WINDOWS_PLATFORM: WindowsPlatform = WindowsPlatform;

impl PlatformOverlay for WindowsPlatform {
    fn apply_overlay_styles(&self, hwnd_raw: isize, non_activating: bool, capture_excluded: bool) -> Result<(), String> {
        if hwnd_raw == 0 { return Err("Invalid HWND (0)".into()); }
        let hwnd = HWND(hwnd_raw as *mut _);
        unsafe {
            // Do NOT force WS_EX_LAYERED here: tao uses WS_EX_NOREDIRECTIONBITMAP for WebView2 transparency;
            // adding WS_EX_LAYERED without SetLayeredWindowAttributes hides the entire window at 0 alpha.
            let mut ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE) as u32;
            ex |= WS_EX_TOPMOST.0 | WS_EX_TOOLWINDOW.0;
            if non_activating { ex |= WS_EX_NOACTIVATE.0; } else { ex &= !WS_EX_NOACTIVATE.0; }
            SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex as isize);
            let affinity = if capture_excluded { WDA_EXCLUDEFROMCAPTURE } else { WDA_NONE };
            let _ = SetWindowDisplayAffinity(hwnd, affinity);
            let corner = DWMWCP_DONOTROUND.0 as u32;
            let _ = DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, &corner as *const _ as *const _, 4);
            let ncrp = DWMNCRP_DISABLED.0 as u32;
            let _ = DwmSetWindowAttribute(hwnd, DWMWA_NCRENDERING_POLICY, &ncrp as *const _ as *const _, 4);
            let no_trans: u32 = 1;
            let _ = DwmSetWindowAttribute(hwnd, DWMWA_TRANSITIONS_FORCEDISABLED, &no_trans as *const _ as *const _, 4);
            SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED)
                .map_err(|e| format!("SetWindowPos failed: {e}"))?;
        }
        Ok(())
    }

    fn set_ghost_mode(&self, hwnd_raw: isize, click_through: bool) -> Result<(), String> {
        if hwnd_raw == 0 { return Err("Invalid HWND (0)".into()); }
        let hwnd = HWND(hwnd_raw as *mut _);
        unsafe {
            let mut ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE) as u32;
            if click_through { ex |= WS_EX_TRANSPARENT.0 | WS_EX_NOACTIVATE.0 | WS_EX_LAYERED.0; } else { ex &= !WS_EX_TRANSPARENT.0; }
            SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex as isize);
            SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED)
                .map_err(|e| format!("Ghost mode SetWindowPos failed: {e}"))?;
        }
        Ok(())
    }

    fn locate_game_window(&self) -> Option<GameWindowBounds> {
        let mut found: Option<GameWindowBounds> = None;
        unsafe { let _ = EnumWindows(Some(windows_sys::enum_game_window_proc), LPARAM(&mut found as *mut _ as isize)); }
        found
    }

    fn current_foreground_hwnd(&self) -> Option<isize> {
        let hwnd = unsafe { GetForegroundWindow() };
        if hwnd.0.is_null() { None } else { Some(hwnd.0 as isize) }
    }

    fn restore_focus(&self, hwnd_raw: isize) -> Result<(), String> {
        if hwnd_raw == 0 { return Ok(()); }
        let ok = unsafe { SetForegroundWindow(HWND(hwnd_raw as *mut _)).as_bool() };
        if ok { Ok(()) } else { Err("SetForegroundWindow returned false".into()) }
    }

    fn copy_clipboard_text(&self, text: &str) -> Result<(), String> {
        windows_sys::write_unicode_clipboard(text)
    }

    fn hardware_id(&self) -> String {
        let source = windows_sys::read_machine_guid().unwrap_or_else(|| {
            format!("{}::{}", std::env::var("COMPUTERNAME").unwrap_or_default(), std::env::var("USERNAME").unwrap_or_default())
        });
        sha256_prefix32(&format!("tftoverlay-win::{source}"))
    }

    fn device_name(&self) -> String { std::env::var("COMPUTERNAME").unwrap_or_else(|_| "Windows-PC".into()) }
    fn os_version(&self) -> String { "Windows".into() }
    fn os_platform(&self) -> &'static str { "windows" }

    fn app_data_dir(&self) -> PathBuf {
        std::env::var_os("APPDATA").map(PathBuf::from).unwrap_or_else(std::env::temp_dir).join("TFTOverlay")
    }

    fn riot_paths(&self) -> RiotPaths {
        let local = std::env::var_os("LOCALAPPDATA").map(PathBuf::from).unwrap_or_else(std::env::temp_dir);
        let mut lockfiles = Vec::new();
        if let Ok(custom) = std::env::var("RIOT_LOCKFILE_PATH") { lockfiles.push(PathBuf::from(custom)); }
        lockfiles.push(PathBuf::from(r"C:\Riot Games\League of Legends\lockfile"));
        lockfiles.push(PathBuf::from(r"D:\Riot Games\League of Legends\lockfile"));
        lockfiles.push(local.join(r"Riot Games\League of Legends\lockfile"));
        let log_dir = local.join(r"TFT\Saved\Logs");
        let tft_log = std::env::var_os("TFT_LOG_PATH").map(PathBuf::from).unwrap_or_else(|| log_dir.join("TFT.log"));
        RiotPaths {
            lockfile_candidates: lockfiles,
            tft_log_path: tft_log,
            eog_stats_path: log_dir.join("TFTEoGStats.json"),
            persisted_settings_path: PathBuf::from(r"C:\Riot Games\League of Legends\Config\PersistedSettings.json"),
            game_cfg_path: PathBuf::from(r"C:\Riot Games\League of Legends\Config\game.cfg"),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn windows_hardware_id_and_clipboard_work() {
        let a = WINDOWS_PLATFORM.hardware_id();
        assert_eq!(a, WINDOWS_PLATFORM.hardware_id());
        assert_eq!(a.len(), 32);
        assert!(WINDOWS_PLATFORM.copy_clipboard_text("02300310320000000000000000000000TFTSet19").is_ok());
    }
}
