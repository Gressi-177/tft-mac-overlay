use super::pixel_fingerprint::{compute_fingerprint, detect_shop_grid, mean_abs_diff, HudFrameFingerprint};
use super::roi_cropper::{ROI_CENTER_AUGMENTS, ROI_RIGHT_HP, ROI_SHOP_BOTTOM, ROI_TOP_STAGE};
use super::{BgraFrame, OcrEngine, OcrObservation, VisionScanPayload};
use crate::app_state::AppState;
use crate::platform::{current_platform, GameWindowBounds};
use std::sync::atomic::Ordering;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tauri::{AppHandle, Emitter, Manager, PhysicalPosition, PhysicalSize, Position, Size};

#[derive(Default)]
pub struct AdaptiveVisionState {
    pub last_fp: Option<HudFrameFingerprint>,
    pub last_size: (u32, u32),
    pub last_observations: Vec<OcrObservation>,
    pub keyframes_until_full: i32,
    pub watch_center_augments: bool,
}

impl AdaptiveVisionState {
    pub fn scan_frame(
        &mut self,
        engine: &dyn OcrEngine,
        frame: &BgraFrame,
        source_name: &str,
        force_full: bool,
    ) -> Result<VisionScanPayload, String> {
        let start = Instant::now();
        let fp = compute_fingerprint(frame, 0.0);
        let size_match = self.last_size == (frame.width, frame.height);

        if !force_full && size_match && self.keyframes_until_full > 0 {
            if let (Some(cur), Some(prev)) = (&fp, &self.last_fp) {
                let shop_diff = mean_abs_diff(&cur.shop_buckets, &prev.shop_buckets);
                let top_diff = mean_abs_diff(&cur.top_buckets, &prev.top_buckets);
                let center_diff = mean_abs_diff(&cur.center_buckets, &prev.center_buckets);
                let center_stable = !self.watch_center_augments || center_diff < 2.2;

                // Path A: <0.05ms zero-OCR skip
                if shop_diff < 1.8 && top_diff < 2.5 && center_stable {
                    self.keyframes_until_full -= 1;
                    return Ok(VisionScanPayload {
                        source_name: source_name.into(),
                        skipped_ocr: true,
                        scan_tier: "path_a".into(),
                        elapsed_ms: start.elapsed().as_millis() as u64,
                        frame_width: frame.width,
                        frame_height: frame.height,
                        observations: self.last_observations.clone(),
                        detected_shop_bounds: None,
                    });
                }

                // Path B: Shop-only ROI OCR
                if shop_diff >= 1.8 && top_diff < 2.5 && (!self.watch_center_augments || center_diff < 2.6) {
                    let shop_obs = engine.recognize_rois(frame, &[ROI_SHOP_BOTTOM])?;
                    let mut merged: Vec<OcrObservation> = self
                        .last_observations
                        .iter()
                        .filter(|o| o.norm_y_top < 0.71)
                        .cloned()
                        .collect();
                    merged.extend(shop_obs);
                    self.last_fp = fp;
                    self.last_observations = merged.clone();
                    self.keyframes_until_full -= 1;
                    return Ok(VisionScanPayload {
                        source_name: source_name.into(),
                        skipped_ocr: false,
                        scan_tier: "path_b".into(),
                        elapsed_ms: start.elapsed().as_millis() as u64,
                        frame_width: frame.width,
                        frame_height: frame.height,
                        observations: merged,
                        detected_shop_bounds: detect_shop_grid(frame),
                    });
                }
            }
        }

        // Path C: Targeted multi-ROI scan
        let mut rois = vec![ROI_SHOP_BOTTOM, ROI_TOP_STAGE, ROI_RIGHT_HP];
        let center_changed = match (&fp, &self.last_fp) {
            (Some(c), Some(p)) => mean_abs_diff(&c.center_buckets, &p.center_buckets) >= 2.2,
            _ => true,
        };
        if force_full || !size_match || self.last_fp.is_none() || (self.watch_center_augments && center_changed) {
            rois.push(ROI_CENTER_AUGMENTS);
        }
        let obs = engine.recognize_rois(frame, &rois)?;
        let shop_bounds = detect_shop_grid(frame);
        self.watch_center_augments = is_augment_candidate(&obs);
        self.last_fp = fp;
        self.last_size = (frame.width, frame.height);
        self.last_observations = obs.clone();
        self.keyframes_until_full = 8;

        Ok(VisionScanPayload {
            source_name: source_name.into(),
            skipped_ocr: false,
            scan_tier: "path_c".into(),
            elapsed_ms: start.elapsed().as_millis() as u64,
            frame_width: frame.width,
            frame_height: frame.height,
            observations: obs,
            detected_shop_bounds: shop_bounds,
        })
    }
}

fn is_augment_candidate(obs: &[OcrObservation]) -> bool {
    for o in obs {
        if o.norm_y_top <= 0.16 {
            let t = o.text.trim();
            if ["1-1", "1-2", "2-1", "2-2", "3-2", "3-3", "4-2", "4-3"].iter().any(|s| t.contains(s)) {
                return true;
            }
        }
    }
    false
}

pub fn sync_spatial_ar_window(app: &AppHandle, game: Option<&GameWindowBounds>) {
    let state = app.state::<AppState>();
    let calibration = state.calibration_mode.load(Ordering::SeqCst);
    let game_focused = game.map(|g| g.is_foreground).unwrap_or(false);
    if !calibration && !game_focused {
        state.augment_ar_active.store(false, Ordering::SeqCst);
    }
    let augment_active = state.augment_ar_active.load(Ordering::SeqCst);
    let Some(ar) = app.get_webview_window("spatial-ar") else { return; };

    if !calibration && (!augment_active || !game_focused) {
        let _ = ar.hide();
        return;
    }

    if let Some(bounds) = game {
        #[cfg(target_os = "macos")]
        {
            let _ = ar.set_position(Position::Logical(tauri::LogicalPosition::new(bounds.x as f64, bounds.y as f64)));
            let _ = ar.set_size(Size::Logical(tauri::LogicalSize::new(bounds.width.max(1) as f64, bounds.height.max(1) as f64)));
        }
        #[cfg(not(target_os = "macos"))]
        {
            let _ = ar.set_position(Position::Physical(PhysicalPosition::new(bounds.x, bounds.y)));
            let _ = ar.set_size(Size::Physical(PhysicalSize::new(bounds.width.max(1) as u32, bounds.height.max(1) as u32)));
        }
    }
    crate::apply_win_ghost_mode(&ar, !calibration);
    let _ = ar.show();
}

pub fn spawn_vision_loop(app: AppHandle) {
    tauri::async_runtime::spawn(async move {
        let adaptive = Arc::new(Mutex::new(AdaptiveVisionState::default()));
        loop {
            let force = app.state::<AppState>().take_manual_scan_flag();
            let notify = app.state::<AppState>().scan_notify.clone();
            let game = current_platform().locate_game_window();
            sync_spatial_ar_window(&app, game.as_ref());

            let mut sleep_ms = 2200u64;
            if let Some(bounds) = game {
                let engine_opt = app.state::<AppState>().ocr_engine.clone();
                let capturer = app.state::<AppState>().frame_capturer.clone();
                if let Some(engine) = engine_opt {
                    let hwnd = bounds.hwnd;
                    let adaptive_c = Arc::clone(&adaptive);
                    let res = tokio::task::spawn_blocking(move || {
                        let frame = capturer.capture_hwnd(hwnd, 1280)?;
                        let mut guard = adaptive_c.lock().map_err(|_| "adaptive lock poisoned")?;
                        guard.scan_frame(engine.as_ref(), &frame, "live_wgc", force)
                    })
                    .await;
                    if let Ok(Ok(payload)) = res {
                        if !payload.skipped_ocr { sleep_ms = 1100; }
                        let _ = app.emit("vision-scan-update", &payload);
                    }
                }
            }
            let _ = tokio::time::timeout(Duration::from_millis(sleep_ms), notify.notified()).await;
        }
    });
}
