use crate::platform::current_platform;
use crate::riot_sensor::lcu_client::LcuClient;
use crate::riot_sensor::RiotSensorSnapshot;
use crate::storage::sqlite_db::SqliteDb;
use crate::vision::onnx_engine::OnnxOcrEngine;
use crate::vision::{FrameCapturer, OcrEngine};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicIsize, Ordering};
use std::sync::{Arc, Mutex};
use tauri::{AppHandle, Manager, WebviewUrl, WebviewWindow, WebviewWindowBuilder};

#[cfg(not(any(windows, target_os = "macos")))]
struct NoopCapturer;
#[cfg(not(any(windows, target_os = "macos")))]
impl FrameCapturer for NoopCapturer {
    fn capture_hwnd(&self, _hwnd: isize, _max_w: u32) -> Result<crate::vision::BgraFrame, String> {
        Err("Capture adapter unavailable on this OS".into())
    }
}

pub struct AppState {
    pub db: Arc<SqliteDb>,
    pub seeds_dir: PathBuf,
    pub models_dir: PathBuf,
    pub server_url: Mutex<String>,
    pub ghost_mode: AtomicBool,
    pub calibration_mode: AtomicBool,
    pub augment_ar_active: AtomicBool,
    pub manual_scan_requested: AtomicBool,
    pub scan_notify: Arc<tokio::sync::Notify>,
    pub pinned_comp_id: Mutex<Option<String>>,
    pub pending_dock_pos: Mutex<Option<(i32, i32)>>,
    pub last_game_hwnd: AtomicIsize,
    pub latest_sensor: Mutex<RiotSensorSnapshot>,
    pub lcu_client: LcuClient,
    pub ocr_engine: Option<Arc<dyn OcrEngine>>,
    pub frame_capturer: Arc<dyn FrameCapturer>,
}

impl AppState {
    pub fn new(db: Arc<SqliteDb>, seeds_dir: PathBuf, models_dir: PathBuf, server_url: String) -> Result<Self, String> {
        let lcu_client = LcuClient::new()?;
        let initial_sensor = crate::riot_sensor::collect_sensor_snapshot(&lcu_client, None, ());
        let ocr_engine: Option<Arc<dyn OcrEngine>> = match OnnxOcrEngine::load(&models_dir) {
            Ok(e) => Some(Arc::new(e) as Arc<dyn OcrEngine>),
            Err(err) => {
                eprintln!("[vision] ONNX OCR engine unavailable: {err}");
                None
            }
        };
        #[cfg(windows)]
        let frame_capturer: Arc<dyn FrameCapturer> = Arc::new(crate::vision::wgc_stream::WindowsFrameCapturer);
        #[cfg(target_os = "macos")]
        let frame_capturer: Arc<dyn FrameCapturer> = Arc::new(crate::vision::sck_stream::MacosFrameCapturer);
        #[cfg(not(any(windows, target_os = "macos")))]
        let frame_capturer: Arc<dyn FrameCapturer> = Arc::new(NoopCapturer);

        Ok(Self {
            db,
            seeds_dir,
            models_dir,
            server_url: Mutex::new(server_url),
            ghost_mode: AtomicBool::new(false),
            calibration_mode: AtomicBool::new(false),
            augment_ar_active: AtomicBool::new(false),
            manual_scan_requested: AtomicBool::new(false),
            scan_notify: Arc::new(tokio::sync::Notify::new()),
            pinned_comp_id: Mutex::new(None),
            pending_dock_pos: Mutex::new(None),
            last_game_hwnd: AtomicIsize::new(0),
            latest_sensor: Mutex::new(initial_sensor),
            lcu_client,
            ocr_engine,
            frame_capturer,
        })
    }

    pub fn toggle_ghost_mode(&self) -> bool {
        !self.ghost_mode.fetch_xor(true, Ordering::SeqCst)
    }

    pub fn toggle_calibration_mode(&self) -> bool {
        !self.calibration_mode.fetch_xor(true, Ordering::SeqCst)
    }

    pub fn request_manual_scan(&self) {
        self.manual_scan_requested.store(true, Ordering::SeqCst);
        self.scan_notify.notify_one();
    }

    pub fn take_manual_scan_flag(&self) -> bool {
        self.manual_scan_requested.swap(false, Ordering::SeqCst)
    }

    pub fn capture_foreground_before_palette(&self) {
        if let Some(fg) = current_platform().current_foreground_hwnd() {
            self.last_game_hwnd.store(fg, Ordering::SeqCst);
        }
    }

    pub fn restore_last_game_focus(&self) -> Result<(), String> {
        let saved = self.last_game_hwnd.load(Ordering::SeqCst);
        if saved != 0 { return current_platform().restore_focus(saved); }
        if let Some(game) = current_platform().locate_game_window() {
            if game.hwnd != 0 { return current_platform().restore_focus(game.hwnd); }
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

pub fn ensure_demo_simulator_window(app: &AppHandle) -> Result<WebviewWindow, String> {
    if let Some(existing) = app.get_webview_window("demo-simulator") {
        let _ = existing.show();
        let _ = existing.set_focus();
        return Ok(existing);
    }
    WebviewWindowBuilder::new(app, "demo-simulator", WebviewUrl::App("demo-simulator.html".into()))
        .title("Teamfight Tactics — Demo Simulator OCR")
        .inner_size(1280.0, 720.0)
        .center()
        .build()
        .map_err(|e| format!("Failed creating demo-simulator: {e}"))
}
