use crate::platform::current_platform;
use crate::riot_sensor::lcu_client::LcuClient;
use crate::riot_sensor::RiotSensorSnapshot;
use crate::storage::sqlite_db::SqliteDb;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicIsize, Ordering};
use std::sync::{Arc, Mutex};
use tauri::{AppHandle, Manager, WebviewUrl, WebviewWindow, WebviewWindowBuilder};

pub struct AppState {
    pub db: Arc<SqliteDb>,
    pub seeds_dir: PathBuf,
    pub server_url: Mutex<String>,
    pub ghost_mode: AtomicBool,
    pub calibration_mode: AtomicBool,
    pub pinned_comp_id: Mutex<Option<String>>,
    pub last_game_hwnd: AtomicIsize,
    pub latest_sensor: Mutex<RiotSensorSnapshot>,
    pub lcu_client: LcuClient,
}

impl AppState {
    pub fn new(db: Arc<SqliteDb>, seeds_dir: PathBuf, server_url: String) -> Result<Self, String> {
        let lcu_client = LcuClient::new()?;
        let initial_sensor = crate::riot_sensor::collect_sensor_snapshot(&lcu_client, None, ());
        Ok(Self {
            db,
            seeds_dir,
            server_url: Mutex::new(server_url),
            ghost_mode: AtomicBool::new(false),
            calibration_mode: AtomicBool::new(false),
            pinned_comp_id: Mutex::new(None),
            last_game_hwnd: AtomicIsize::new(0),
            latest_sensor: Mutex::new(initial_sensor),
            lcu_client,
        })
    }

    pub fn toggle_ghost_mode(&self) -> bool {
        let prev = self.ghost_mode.load(Ordering::SeqCst);
        let next = !prev;
        self.ghost_mode.store(next, Ordering::SeqCst);
        next
    }

    pub fn toggle_calibration_mode(&self) -> bool {
        let prev = self.calibration_mode.load(Ordering::SeqCst);
        let next = !prev;
        self.calibration_mode.store(next, Ordering::SeqCst);
        next
    }

    pub fn capture_foreground_before_palette(&self) {
        if let Some(fg) = current_platform().current_foreground_hwnd() {
            self.last_game_hwnd.store(fg, Ordering::SeqCst);
        }
    }

    pub fn restore_last_game_focus(&self) -> Result<(), String> {
        let saved = self.last_game_hwnd.load(Ordering::SeqCst);
        if saved != 0 {
            return current_platform().restore_focus(saved);
        }
        if let Some(game) = current_platform().locate_game_window() {
            if game.hwnd != 0 {
                return current_platform().restore_focus(game.hwnd);
            }
        }
        Ok(())
    }
}

pub fn ensure_meta_hub_window(app: &AppHandle) -> Result<WebviewWindow, String> {
    if let Some(existing) = app.get_webview_window("meta-hub") {
        let _ = existing.show();
        let _ = existing.set_focus();
        return Ok(existing);
    }
    WebviewWindowBuilder::new(app, "meta-hub", WebviewUrl::App("meta-hub.html".into()))
        .title("TFTOverlay Meta Hub")
        .inner_size(1180.0, 760.0)
        .min_inner_size(960.0, 620.0)
        .center()
        .build()
        .map_err(|e| format!("Failed creating meta-hub: {e}"))
}
