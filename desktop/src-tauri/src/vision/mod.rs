pub mod onnx_engine;
pub mod onnx_postproc;
pub mod pixel_fingerprint;
pub mod roi_cropper;
pub mod scan_coordinator;

#[cfg(windows)]
pub mod umg_simulator;
#[cfg(windows)]
pub mod wgc_stream;
#[cfg(target_os = "macos")]
pub mod apple_vision_ocr;
#[cfg(target_os = "macos")]
pub mod sck_stream;

use serde::{Deserialize, Serialize};
use std::path::PathBuf;

#[derive(Debug, Clone)]
pub struct BgraFrame {
    pub width: u32,
    pub height: u32,
    pub stride: usize,
    pub data: Vec<u8>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct NormRoi {
    pub x: f64,
    pub y_top: f64,
    pub w: f64,
    pub h: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OcrObservation {
    pub text: String,
    pub norm_x: f64,
    pub norm_y_top: f64,
    pub width: f64,
    pub height: f64,
    pub confidence: f32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DetectedShopBounds {
    pub first_slot_center_norm_x: f64,
    pub slot_stride_norm_x: f64,
    pub card_width_norm: f64,
    pub card_top_norm_y: f64,
    pub card_bottom_norm_y: f64,
    pub confidence: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VisionScanPayload {
    pub source_name: String,
    pub skipped_ocr: bool,
    pub scan_tier: String,
    pub elapsed_ms: u64,
    pub frame_width: u32,
    pub frame_height: u32,
    pub observations: Vec<OcrObservation>,
    pub detected_shop_bounds: Option<DetectedShopBounds>,
}

pub trait FrameCapturer: Send + Sync {
    fn capture_hwnd(&self, hwnd: isize, max_width: u32) -> Result<BgraFrame, String>;
}

pub trait OcrEngine: Send + Sync {
    fn recognize_rois(&self, frame: &BgraFrame, rois: &[NormRoi]) -> Result<Vec<OcrObservation>, String>;
}

pub fn resolve_models_dir(resource_dir: Option<PathBuf>) -> PathBuf {
    if let Some(dir) = resource_dir {
        let bundled = dir.join("models");
        if bundled.exists() {
            return bundled;
        }
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(exe_models) = exe.parent().map(|d| d.join("models")) {
            if exe_models.exists() {
                return exe_models;
            }
        }
        if let Some(mac_res) = exe.parent().and_then(|d| d.parent()).map(|c| c.join("Resources").join("models")) {
            if mac_res.exists() {
                return mac_res;
            }
        }
    }
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("resources")
        .join("models")
}
