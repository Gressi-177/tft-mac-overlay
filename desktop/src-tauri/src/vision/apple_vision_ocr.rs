use super::onnx_engine::OnnxOcrEngine;
use super::{BgraFrame, NormRoi, OcrEngine, OcrObservation};
use std::path::Path;

/// Unified macOS OCR adapter preferring embedded RapidOCR ONNX (`ort`) for 1:1 parity with Windows.
pub struct MacosOcrAdapter {
    onnx: OnnxOcrEngine,
}

impl MacosOcrAdapter {
    pub fn load(models_dir: &Path) -> Result<Self, String> {
        Ok(Self { onnx: OnnxOcrEngine::load(models_dir)? })
    }
}

impl OcrEngine for MacosOcrAdapter {
    fn recognize_rois(&self, frame: &BgraFrame, rois: &[NormRoi]) -> Result<Vec<OcrObservation>, String> {
        self.onnx.recognize_rois(frame, rois)
    }
}
