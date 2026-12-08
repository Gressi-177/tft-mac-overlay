use super::{classify_display_mode, GameWindowBounds};
use std::ffi::OsString;
use std::os::windows::ffi::OsStringExt;
use windows::core::{PCWSTR, PWSTR};
use windows::Win32::Foundation::{BOOL, CloseHandle, GlobalFree, HANDLE, HGLOBAL, HWND, LPARAM, POINT, RECT};
use windows::Win32::Graphics::Gdi::{
    ClientToScreen, GetMonitorInfoW, MonitorFromWindow, MONITORINFO, MONITOR_DEFAULTTONEAREST,
};
use windows::Win32::System::DataExchange::{
    CloseClipboard, EmptyClipboard, OpenClipboard, SetClipboardData,
};
use windows::Win32::System::Memory::{GlobalAlloc, GlobalLock, GlobalUnlock, GMEM_MOVEABLE};
use windows::Win32::System::Registry::{RegGetValueW, HKEY_LOCAL_MACHINE, RRF_RT_REG_SZ};
use windows::Win32::System::Threading::{
    OpenProcess, QueryFullProcessImageNameW, PROCESS_NAME_WIN32, PROCESS_QUERY_LIMITED_INFORMATION,
};
use windows::Win32::UI::HiDpi::GetDpiForWindow;
use windows::Win32::UI::WindowsAndMessaging::{
    GetClassNameW, GetClientRect, GetForegroundWindow, GetWindowLongPtrW, GetWindowTextW,
    GetWindowThreadProcessId, IsWindowVisible, GWL_EXSTYLE, GWL_STYLE, WS_CAPTION, WS_EX_TOPMOST,
    WS_POPUP,
};

const CF_UNICODETEXT_ID: u32 = 13;

pub fn read_wide_text(buf: &[u16], len: usize) -> String {
    let clamped = len.min(buf.len());
    OsString::from_wide(&buf[..clamped])
        .to_string_lossy()
        .trim_end_matches('\0')
        .to_string()
}

unsafe fn query_hwnd_exe_lower(hwnd: HWND) -> Option<String> {
    let mut pid: u32 = 0;
    let _ = GetWindowThreadProcessId(hwnd, Some(&mut pid));
    if pid == 0 {
        return None;
    }
    let handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid).ok()?;
    let mut buf = [0u16; 320];
    let mut len = buf.len() as u32;
    let res = QueryFullProcessImageNameW(handle, PROCESS_NAME_WIN32, PWSTR(buf.as_mut_ptr()), &mut len);
    let _ = CloseHandle(handle);
    if res.is_err() || len == 0 {
        return None;
    }
    let full = read_wide_text(&buf, len as usize);
    full.rsplit(['\\', '/']).next().map(|s| s.to_lowercase())
}

pub unsafe extern "system" fn enum_game_window_proc(hwnd: HWND, lparam: LPARAM) -> BOOL {
    if !IsWindowVisible(hwnd).as_bool() {
        return BOOL(1);
    }
    let mut cls = [0u16; 128];
    let cls_len = GetClassNameW(hwnd, &mut cls) as usize;
    let class_name = read_wide_text(&cls, cls_len);
    if class_name != "RiotWindowClass" && class_name != "UnrealWindow" {
        return BOOL(1);
    }

    let mut title = [0u16; 256];
    let title_len = GetWindowTextW(hwnd, &mut title) as usize;
    let win_title = read_wide_text(&title, title_len);
    let exe_lower = query_hwnd_exe_lower(hwnd).unwrap_or_default();

    let exe_match = matches!(
        exe_lower.as_str(),
        "tftclient.exe" | "tft-win64-shipping.exe" | "tft.exe" | "league of legends.exe"
    );
    let title_trim = win_title.trim();
    let title_match = title_trim.eq_ignore_ascii_case("TFT")
        || title_trim.contains("Teamfight Tactics")
        || title_trim.contains("Đấu Trường Chân Lý")
        || title_trim.contains("League of Legends");
    if !exe_match && !title_match {
        return BOOL(1);
    }

    let mut client = RECT::default();
    if GetClientRect(hwnd, &mut client).is_err() {
        return BOOL(1);
    }
    let client_w = client.right - client.left;
    let client_h = client.bottom - client.top;
    if client_w < 640 || client_h < 360 {
        return BOOL(1);
    }

    let mut origin = POINT { x: 0, y: 0 };
    let _ = ClientToScreen(hwnd, &mut origin);
    let dpi = GetDpiForWindow(hwnd).max(96);
    let style = GetWindowLongPtrW(hwnd, GWL_STYLE) as u32;
    let ex_style = GetWindowLongPtrW(hwnd, GWL_EXSTYLE) as u32;
    let monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    let mut mi = MONITORINFO {
        cbSize: std::mem::size_of::<MONITORINFO>() as u32,
        ..Default::default()
    };
    let _ = GetMonitorInfoW(monitor, &mut mi);
    let mon_w = mi.rcMonitor.right - mi.rcMonitor.left;
    let mon_h = mi.rcMonitor.bottom - mi.rcMonitor.top;
    let fg = GetForegroundWindow() == hwnd;

    let slot = &mut *(lparam.0 as *mut Option<GameWindowBounds>);
    *slot = Some(GameWindowBounds {
        hwnd: hwnd.0 as isize,
        x: origin.x,
        y: origin.y,
        width: client_w,
        height: client_h,
        dpi,
        scale_factor: dpi as f64 / 96.0,
        display_mode: classify_display_mode(
            (style & WS_CAPTION.0) != 0,
            (style & WS_POPUP.0) != 0,
            (ex_style & WS_EX_TOPMOST.0) != 0,
            client_w,
            client_h,
            mon_w,
            mon_h,
        ),
        is_foreground: fg,
    });
    BOOL(0)
}

pub fn read_machine_guid() -> Option<String> {
    let subkey: Vec<u16> = "SOFTWARE\\Microsoft\\Cryptography\0".encode_utf16().collect();
    let value: Vec<u16> = "MachineGuid\0".encode_utf16().collect();
    let mut buf = [0u16; 128];
    let mut size = (buf.len() * 2) as u32;
    let status = unsafe {
        RegGetValueW(
            HKEY_LOCAL_MACHINE,
            PCWSTR(subkey.as_ptr()),
            PCWSTR(value.as_ptr()),
            RRF_RT_REG_SZ,
            None,
            Some(buf.as_mut_ptr() as *mut _),
            Some(&mut size),
        )
    };
    if status.is_err() || size < 2 {
        return None;
    }
    let chars = (size as usize / 2).saturating_sub(1);
    let text = read_wide_text(&buf, chars).trim().to_string();
    if text.is_empty() { None } else { Some(text) }
}

pub fn write_unicode_clipboard(text: &str) -> Result<(), String> {
    let utf16: Vec<u16> = text.encode_utf16().chain(std::iter::once(0)).collect();
    let bytes = utf16.len() * 2;
    unsafe {
        OpenClipboard(HWND::default()).map_err(|e| format!("OpenClipboard: {e}"))?;
        let _ = EmptyClipboard();
        let hmem: HGLOBAL = GlobalAlloc(GMEM_MOVEABLE, bytes).map_err(|e| {
            let _ = CloseClipboard();
            format!("GlobalAlloc: {e}")
        })?;
        let ptr = GlobalLock(hmem) as *mut u16;
        if ptr.is_null() {
            let _ = GlobalFree(hmem);
            let _ = CloseClipboard();
            return Err("GlobalLock failed".into());
        }
        std::ptr::copy_nonoverlapping(utf16.as_ptr(), ptr, utf16.len());
        let _ = GlobalUnlock(hmem);
        let res = SetClipboardData(CF_UNICODETEXT_ID, HANDLE(hmem.0));
        let _ = CloseClipboard();
        if res.is_err() {
            let _ = GlobalFree(hmem);
            return Err("SetClipboardData failed".into());
        }
    }
    Ok(())
}
