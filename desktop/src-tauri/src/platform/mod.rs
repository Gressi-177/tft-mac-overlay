use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::path::PathBuf;

pub mod window_bridge;
#[cfg(windows)]
pub mod windows;
#[cfg(windows)]
pub mod windows_sys;
#[cfg(target_os = "macos")]
pub mod macos;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DisplayMode {
    Borderless,
    Windowed,
    ExclusiveFullscreen,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GameWindowBounds {
    pub hwnd: isize,
    pub x: i32,
    pub y: i32,
    pub width: i32,
    pub height: i32,
    pub dpi: u32,
    pub scale_factor: f64,
    pub display_mode: DisplayMode,
    pub is_foreground: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RiotPaths {
    pub lockfile_candidates: Vec<PathBuf>,
    pub tft_log_path: PathBuf,
    pub eog_stats_path: PathBuf,
    pub persisted_settings_path: PathBuf,
    pub game_cfg_path: PathBuf,
}

pub trait PlatformOverlay: Send + Sync {
    fn apply_overlay_styles(
        &self,
        hwnd: isize,
        non_activating: bool,
        capture_excluded: bool,
    ) -> Result<(), String>;
    fn set_ghost_mode(&self, hwnd: isize, click_through: bool) -> Result<(), String>;
    fn locate_game_window(&self) -> Option<GameWindowBounds>;
    fn current_foreground_hwnd(&self) -> Option<isize>;
    fn restore_focus(&self, hwnd: isize) -> Result<(), String>;
    fn copy_clipboard_text(&self, text: &str) -> Result<(), String>;
    fn hardware_id(&self) -> String;
    fn device_name(&self) -> String;
    fn os_version(&self) -> String;
    fn os_platform(&self) -> &'static str;
    fn app_data_dir(&self) -> PathBuf;
    fn riot_paths(&self) -> RiotPaths;
}

pub fn sha256_prefix32(input: &str) -> String {
    let mut hasher = Sha256::new();
    hasher.update(input.as_bytes());
    let digest = hasher.finalize();
    let full = hex::encode(digest);
    full[..32].to_lowercase()
}

pub fn classify_display_mode(
    has_caption: bool,
    has_popup: bool,
    is_topmost: bool,
    client_w: i32,
    client_h: i32,
    mon_w: i32,
    mon_h: i32,
) -> DisplayMode {
    let covers_monitor = client_w >= mon_w && client_h >= mon_h && mon_w > 0 && mon_h > 0;
    if has_caption || !covers_monitor {
        return DisplayMode::Windowed;
    }
    if !has_popup && is_topmost {
        return DisplayMode::ExclusiveFullscreen;
    }
    DisplayMode::Borderless
}

#[cfg(windows)]
pub fn current_platform() -> &'static dyn PlatformOverlay {
    &windows::WINDOWS_PLATFORM
}

#[cfg(target_os = "macos")]
pub fn current_platform() -> &'static dyn PlatformOverlay {
    &macos::MACOS_PLATFORM
}

#[cfg(not(any(windows, target_os = "macos")))]
pub struct StubPlatform;

#[cfg(not(any(windows, target_os = "macos")))]
static STUB_PLATFORM: StubPlatform = StubPlatform;

#[cfg(not(any(windows, target_os = "macos")))]
impl PlatformOverlay for StubPlatform {
    fn apply_overlay_styles(&self, _hwnd: isize, _n: bool, _c: bool) -> Result<(), String> {
        Ok(())
    }
    fn set_ghost_mode(&self, _hwnd: isize, _ct: bool) -> Result<(), String> {
        Ok(())
    }
    fn locate_game_window(&self) -> Option<GameWindowBounds> {
        None
    }
    fn current_foreground_hwnd(&self) -> Option<isize> {
        None
    }
    fn restore_focus(&self, _hwnd: isize) -> Result<(), String> {
        Ok(())
    }
    fn copy_clipboard_text(&self, _text: &str) -> Result<(), String> {
        Ok(())
    }
    fn hardware_id(&self) -> String {
        sha256_prefix32("tftoverlay-stub::unknown")
    }
    fn device_name(&self) -> String {
        std::env::var("HOSTNAME").unwrap_or_else(|_| "desktop".into())
    }
    fn os_version(&self) -> String {
        "unknown".into()
    }
    fn os_platform(&self) -> &'static str {
        "unknown"
    }
    fn app_data_dir(&self) -> PathBuf {
        std::env::temp_dir().join("TFTOverlay")
    }
    fn riot_paths(&self) -> RiotPaths {
        let base = std::env::temp_dir();
        RiotPaths {
            lockfile_candidates: vec![],
            tft_log_path: base.join("TFT.log"),
            eog_stats_path: base.join("TFTEoGStats.json"),
            persisted_settings_path: base.join("PersistedSettings.json"),
            game_cfg_path: base.join("game.cfg"),
        }
    }
}

#[cfg(not(any(windows, target_os = "macos")))]
pub fn current_platform() -> &'static dyn PlatformOverlay {
    &STUB_PLATFORM
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn classify_display_modes_accurately() {
        assert_eq!(
            classify_display_mode(true, false, false, 1920, 1080, 1920, 1080),
            DisplayMode::Windowed
        );
        assert_eq!(
            classify_display_mode(false, true, false, 1920, 1080, 1920, 1080),
            DisplayMode::Borderless
        );
        assert_eq!(
            classify_display_mode(false, false, true, 1920, 1080, 1920, 1080),
            DisplayMode::ExclusiveFullscreen
        );
        assert_eq!(
            classify_display_mode(false, true, false, 1600, 900, 1920, 1080),
            DisplayMode::Windowed
        );
    }

    #[test]
    fn sha256_prefix_has_32_hex_chars() {
        let h = sha256_prefix32("tftoverlay-win::test-guid");
        assert_eq!(h.len(), 32);
        assert!(h.chars().all(|c| c.is_ascii_hexdigit()));
    }
}
