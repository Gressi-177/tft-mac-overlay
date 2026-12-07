use super::onnx_postproc::{ctc_greedy_decode, extract_text_boxes};
use super::roi_cropper::{crop_bgra_roi, project_box_to_frame};
use super::{BgraFrame, NormRoi, OcrEngine, OcrObservation};
use ort::session::builder::GraphOptimizationLevel;
use ort::session::Session;
use ort::value::Tensor;
use std::fs;
use std::path::Path;
use std::sync::Mutex;

const DET_MEAN: [f32; 3] = [0.485, 0.456, 0.406];
const DET_STD: [f32; 3] = [0.229, 0.224, 0.225];

pub struct OnnxOcrEngine {
    det: Mutex<Session>,
    rec: Mutex<Session>,
    dict: Vec<String>,
    rec_height: usize,
}

impl OnnxOcrEngine {
    pub fn load(models_dir: &Path) -> Result<Self, String> {
        let det_path = models_dir.join("ch_PP-OCRv4_det_infer.onnx");
        let rec_path = models_dir.join("latin_PP-OCRv3_rec_infer.onnx");
        let dict_path = models_dir.join("latin_dict.txt");
        if !det_path.exists() || !rec_path.exists() || !dict_path.exists() {
            return Err(format!("Missing ONNX OCR models in {}", models_dir.display()));
        }

        let env = ort::init().build().map_err(|e| format!("ort init: {e}"))?;
        let det = Session::builder(&env)
            .map_err(|e| e.to_string())?
            .with_optimization_level(GraphOptimizationLevel::Level1)
            .map_err(|e| e.to_string())?
            .with_intra_threads(2)
            .map_err(|e| e.to_string())?
            .with_inter_threads(1)
            .map_err(|e| e.to_string())?
            .commit_from_file(&det_path)
            .map_err(|e| format!("det load: {e}"))?;

        let rec = Session::builder(&env)
            .map_err(|e| e.to_string())?
            .with_optimization_level(GraphOptimizationLevel::Level1)
            .map_err(|e| e.to_string())?
            .with_intra_threads(2)
            .map_err(|e| e.to_string())?
            .with_inter_threads(1)
            .map_err(|e| e.to_string())?
            .commit_from_file(&rec_path)
            .map_err(|e| format!("rec load: {e}"))?;

        let dict_raw = fs::read_to_string(&dict_path).map_err(|e| e.to_string())?;
        let dict: Vec<String> = dict_raw.lines().map(|l| l.to_string()).collect();

        // Inspect rec input height dynamically (PP-OCRv5 mobile latin can be 48 or 32)
        let rec_height = detect_rec_height(&rec).unwrap_or(48);
        Ok(Self {
            det: Mutex::new(det),
            rec: Mutex::new(rec),
            dict,
            rec_height,
        })
    }

    fn run_roi(&self, frame: &BgraFrame, roi: &NormRoi) -> Result<Vec<OcrObservation>, String> {
        let crop = crop_bgra_roi(frame, roi);
        if crop.width == 0 || crop.height == 0 || crop.data.len() < crop.stride.saturating_mul(crop.height as usize) {
            return Ok(Vec::new());
        }
        let (det_tensor, det_w, det_h) = build_det_tensor(&crop);
        let (map_w, map_h, prob_map) = {
            let mut det = self.det.lock().map_err(|_| "det mutex poisoned")?;
            let input = Tensor::from_array(([1usize, 3, det_h, det_w], det_tensor.into_boxed_slice()))
                .map_err(|e| e.to_string())?;
            let outputs = det.run(ort::inputs![input]).map_err(|e| format!("det run: {e}"))?;
            if outputs.len() == 0 { return Ok(Vec::new()); }
            let (shape, slice) = outputs[0].try_extract_tensor::<f32>().map_err(|e| e.to_string())?;
            let dims: &[i64] = shape;
            let (mh, mw) = if dims.len() >= 4 {
                match (usize::try_from(dims[2]), usize::try_from(dims[3])) {
                    (Ok(h), Ok(w)) if h > 0 && w > 0 => (h, w),
                    _ => return Ok(Vec::new()),
                }
            } else {
                (det_h, det_w)
            };
            (mw, mh, slice.to_vec())
        };

        let boxes = extract_text_boxes(&prob_map, map_w, map_h, crop.width, crop.height);
        let mut results = Vec::new();
        let mut rec = self.rec.lock().map_err(|_| "rec mutex poisoned")?;

        for tb in boxes.into_iter().take(48) {
            let rec_w = (((tb.w as f32 * self.rec_height as f32) / tb.h.max(1) as f32).round() as usize)
                .clamp(16, 480);
            let rec_data = build_rec_tensor(&crop, tb.x, tb.y, tb.w, tb.h, rec_w, self.rec_height);
            let input = Tensor::from_array(([1usize, 3, self.rec_height, rec_w], rec_data.into_boxed_slice()))
                .map_err(|e| e.to_string())?;
            let Ok(outputs) = rec.run(ort::inputs![input]) else { continue; };
            if outputs.len() == 0 { continue; }
            let Ok((shape, logits)) = outputs[0].try_extract_tensor::<f32>() else { continue; };
            let dims: &[i64] = shape;
            if dims.len() < 3 { continue; }
            let (Ok(seq_len), Ok(num_classes)) = (usize::try_from(dims[1]), usize::try_from(dims[2])) else { continue; };
            if seq_len == 0 || num_classes == 0 { continue; }
            let (text, conf) = ctc_greedy_decode(logits, seq_len, num_classes, &self.dict);
            if !text.is_empty() && conf >= 0.35 {
                results.push(project_box_to_frame(
                    roi, crop.width, crop.height, tb.x, tb.y, tb.w, tb.h, text, conf,
                ));
            }
        }
        Ok(results)
    }
}

impl OcrEngine for OnnxOcrEngine {
    fn recognize_rois(&self, frame: &BgraFrame, rois: &[NormRoi]) -> Result<Vec<OcrObservation>, String> {
        let mut all = Vec::new();
        for roi in rois {
            let mut part = self.run_roi(frame, roi)?;
            all.append(&mut part);
        }
        Ok(all)
    }
}

fn detect_rec_height(rec: &Session) -> Option<usize> {
    let input = rec.inputs().first()?;
    let shape = input.dtype().tensor_shape()?;
    let h = *shape.get(2)?;
    if h == 32 || h == 48 { Some(h as usize) } else { None }
}

fn build_det_tensor(frame: &BgraFrame) -> (Vec<f32>, usize, usize) {
    let max_side = 960.0f64;
    let scale = (max_side / frame.width.max(frame.height).max(1) as f64).min(1.0);
    let tw = ((((frame.width as f64 * scale) / 32.0).round() as usize) * 32).max(32);
    let th = ((((frame.height as f64 * scale) / 32.0).round() as usize) * 32).max(32);
    let plane = tw * th;
    let mut buf = vec![0.0f32; 3 * plane];

    for dy in 0..th {
        let sy = (((dy as f64 + 0.5) / th as f64) * frame.height as f64) as usize;
        let row = sy.min(frame.height as usize - 1) * frame.stride;
        for dx in 0..tw {
            let sx = (((dx as f64 + 0.5) / tw as f64) * frame.width as f64) as usize;
            let px = row + sx.min(frame.width as usize - 1) * 4;
            let b = frame.data[px] as f32 / 255.0;
            let g = frame.data[px + 1] as f32 / 255.0;
            let r = frame.data[px + 2] as f32 / 255.0;
            let off = dy * tw + dx;
            buf[off] = (b - DET_MEAN[0]) / DET_STD[0];
            buf[plane + off] = (g - DET_MEAN[1]) / DET_STD[1];
            buf[2 * plane + off] = (r - DET_MEAN[2]) / DET_STD[2];
        }
    }
    (buf, tw, th)
}

fn build_rec_tensor(frame: &BgraFrame, bx: u32, by: u32, bw: u32, bh: u32, tw: usize, th: usize) -> Vec<f32> {
    let plane = tw * th;
    let mut buf = vec![0.0f32; 3 * plane];
    for dy in 0..th {
        let sy = (by as usize + (((dy as f64 + 0.5) / th as f64) * bh as f64) as usize)
            .min(frame.height as usize - 1);
        let row = sy * frame.stride;
        for dx in 0..tw {
            let sx = (bx as usize + (((dx as f64 + 0.5) / tw as f64) * bw as f64) as usize)
                .min(frame.width as usize - 1);
            let px = row + sx * 4;
            let off = dy * tw + dx;
            buf[off] = (frame.data[px] as f32 / 255.0 - 0.5) / 0.5;
            buf[plane + off] = (frame.data[px + 1] as f32 / 255.0 - 0.5) / 0.5;
            buf[2 * plane + off] = (frame.data[px + 2] as f32 / 255.0 - 0.5) / 0.5;
        }
    }
    buf
}
