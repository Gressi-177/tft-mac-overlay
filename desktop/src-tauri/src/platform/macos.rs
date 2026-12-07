use super::{sha256_prefix32, DisplayMode, GameWindowBounds, PlatformOverlay, RiotPaths};
use std::ffi::{c_char, c_void, CString};
use std::io::Write;
use std::path::PathBuf;
use std::process::{Command, Stdio};

pub struct MacosPlatform;
pub static MACOS_PLATFORM: MacosPlatform = MacosPlatform;

const NS_STATUS_WINDOW_LEVEL: isize = 25;
const COLLECTION_BEHAVIOR: usize = (1 << 0) | (1 << 4) | (1 << 8); // CanJoinAllSpaces | Stationary | FullScreenAuxiliary
const NS_WINDOW_SHARING_NONE: usize = 0;
const NS_WINDOW_SHARING_READ_ONLY: usize = 1;
const MACOS_WINDOWED_TITLEBAR_PT: i32 = 28;

#[link(name = "objc")]
extern "C" {
    fn sel_registerName(name: *const c_char) -> *const c_void;
    fn objc_msgSend();
}

unsafe fn sel(name: &str) -> *const c_void {
    let c = CString::new(name).unwrap_or_else(|_| CString::new("").unwrap());
    sel_registerName(c.as_ptr())
}

unsafe fn send_isize(obj: *mut c_void, selector: &str, val: isize) {
    let f: unsafe extern "C" fn(*mut c_void, *const c_void, isize) = std::mem::transmute(objc_msgSend as *const c_void);
    f(obj, sel(selector), val);
}

unsafe fn send_usize(obj: *mut c_void, selector: &str, val: usize) {
    let f: unsafe extern "C" fn(*mut c_void, *const c_void, usize) = std::mem::transmute(objc_msgSend as *const c_void);
    f(obj, sel(selector), val);
}

unsafe fn send_bool(obj: *mut c_void, selector: &str, val: bool) {
    let f: unsafe extern "C" fn(*mut c_void, *const c_void, i8) = std::mem::transmute(objc_msgSend as *const c_void);
    f(obj, sel(selector), if val { 1 } else { 0 });
}

impl PlatformOverlay for MacosPlatform {
    fn apply_overlay_styles(&self, ns_window_ptr: isize, non_activating: bool, capture_excluded: bool) -> Result<(), String> {
        if ns_window_ptr == 0 { return Err("Invalid NSWindow pointer".into()); }
        let win = ns_window_ptr as *mut c_void;
        unsafe {
            send_isize(win, "setLevel:", NS_STATUS_WINDOW_LEVEL);
            send_usize(win, "setCollectionBehavior:", COLLECTION_BEHAVIOR);
            send_usize(win, "setSharingType:", if capture_excluded { NS_WINDOW_SHARING_NONE } else { NS_WINDOW_SHARING_READ_ONLY });
            send_bool(win, "setHidesOnDeactivate:", false);
            send_bool(win, "setHasShadow:", false);
            if non_activating {
                send_bool(win, "setCanHide:", false);
            }
        }
        Ok(())
    }

    fn set_ghost_mode(&self, ns_window_ptr: isize, click_through: bool) -> Result<(), String> {
        if ns_window_ptr == 0 { return Err("Invalid NSWindow pointer".into()); }
        unsafe { send_bool(ns_window_ptr as *mut c_void, "setIgnoresMouseEvents:", click_through); }
        Ok(())
    }

    fn locate_game_window(&self) -> Option<GameWindowBounds> {
        // Lightweight non-invasive window bounds probe matching TFTClient-Mac-Shipping / League of Legends
        let script = r#"tell application "System Events"
            repeat with p in (every process whose name contains "League" or name contains "TFTClient")
                if exists window 1 of p then
                    set {x, y} to position of window 1 of p
                    set {w, h} to size of window 1 of p
                    set fg to frontmost of p
                    return (x as text) & "," & (y as text) & "," & (w as text) & "," & (h as text) & "," & (fg as text)
                end if
            end repeat
        end tell"#;
        let out = Command::new("/usr/bin/osascript").args(["-e", script]).output().ok()?;
        let line = String::from_utf8_lossy(&out.stdout).trim().to_string();
        let parts: Vec<&str> = line.split(',').collect();
        if parts.len() < 5 { return None; }
        let x: i32 = parts[0].trim().parse().ok()?;
        let raw_y: i32 = parts[1].trim().parse().ok()?;
        let w: i32 = parts[2].trim().parse().ok()?;
        let raw_h: i32 = parts[3].trim().parse().ok()?;
        let fg = parts[4].trim() == "true";
        let is_windowed = raw_y > 0 && raw_h < 1050;
        let inset = if is_windowed { MACOS_WINDOWED_TITLEBAR_PT } else { 0 };
        Some(GameWindowBounds {
            hwnd: 1,
            x,
            y: raw_y + inset,
            width: w,
            height: (raw_h - inset).max(360),
            dpi: 144,
            scale_factor: 2.0,
            display_mode: if is_windowed { DisplayMode::Windowed } else { DisplayMode::Borderless },
            is_foreground: fg,
        })
    }

    fn current_foreground_hwnd(&self) -> Option<isize> { None }
    fn restore_focus(&self, _hwnd: isize) -> Result<(), String> { Ok(()) }

    fn copy_clipboard_text(&self, text: &str) -> Result<(), String> {
        let mut child = Command::new("/usr/bin/pbcopy")
            .stdin(Stdio::piped())
            .spawn()
            .map_err(|e| format!("pbcopy spawn: {e}"))?;
        if let Some(mut stdin) = child.stdin.take() {
            stdin.write_all(text.as_bytes()).map_err(|e| format!("pbcopy write: {e}"))?;
        }
        let status = child.wait().map_err(|e| e.to_string())?;
        if status.success() { Ok(()) } else { Err("pbcopy failed".into()) }
    }

    fn hardware_id(&self) -> String {
        if let Some(uuid) = read_io_platform_uuid() {
            return sha256_prefix32(&format!("tftoverlay-mac::{uuid}"));
        }
        let host = self.device_name();
        let user = std::env::var("USER").unwrap_or_default();
        sha256_prefix32(&format!("tftoverlay-mac::{host}::{user}"))
    }

    fn device_name(&self) -> String {
        std::env::var("HOSTNAME").or_else(|_| std::env::var("USER")).unwrap_or_else(|_| "Mac".into())
    }

    fn os_version(&self) -> String { "macOS".into() }
    fn os_platform(&self) -> &'static str { "macos" }

    fn app_data_dir(&self) -> PathBuf {
        home_dir().join("Library/Application Support/TFTOverlay")
    }

    fn riot_paths(&self) -> RiotPaths {
        let home = home_dir();
        let mut lockfiles = Vec::new();
        if let Ok(custom) = std::env::var("RIOT_LOCKFILE_PATH") { lockfiles.push(PathBuf::from(custom)); }
        lockfiles.push(PathBuf::from("/Applications/League of Legends.app/Contents/LoL/lockfile"));
        let log_dir = home.join("Library/Logs/TFT");
        RiotPaths {
            lockfile_candidates: lockfiles,
            tft_log_path: std::env::var_os("TFT_LOG_PATH").map(PathBuf::from).unwrap_or_else(|| log_dir.join("TFT.log")),
            eog_stats_path: log_dir.join("TFTEoGStats.json"),
            persisted_settings_path: PathBuf::from("/Applications/League of Legends.app/Contents/LoL/Config/PersistedSettings.json"),
            game_cfg_path: home.join("Library/Application Support/Epic/TFT/Saved/Config/MacClient/GameUserSettings.ini"),
        }
    }
}

fn home_dir() -> PathBuf {
    std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(std::env::temp_dir)
}

fn read_io_platform_uuid() -> Option<String> {
    let out = Command::new("/usr/sbin/ioreg")
        .args(["-rd1", "-c", "IOPlatformExpertDevice"])
        .output()
        .ok()?;
    let text = String::from_utf8_lossy(&out.stdout);
    for line in text.lines() {
        if line.contains("IOPlatformUUID") {
            let parts: Vec<&str> = line.split('"').collect();
            if parts.len() >= 4 && !parts[3].trim().is_empty() {
                return Some(parts[3].trim().to_string());
            }
        }
    }
    None
}
