use super::{BgraFrame, NormRoi, OcrObservation};

/// Top-down normalized ROIs matching `shared/tft-domain/ocr-zone-parser.mjs`.
pub const ROI_SHOP_BOTTOM: NormRoi = NormRoi { x: 0.06, y_top: 0.71, w: 0.88, h: 0.29 };
pub const ROI_TOP_STAGE: NormRoi = NormRoi { x: 0.28, y_top: 0.00, w: 0.44, h: 0.12 };
pub const ROI_RIGHT_HP: NormRoi = NormRoi { x: 0.82, y_top: 0.20, w: 0.18, h: 0.56 };
pub const ROI_CENTER_AUGMENTS: NormRoi = NormRoi { x: 0.08, y_top: 0.18, w: 0.84, h: 0.54 };

pub fn downscale_bgra_even(frame: &BgraFrame, max_width: u32) -> BgraFrame {
    let cap_w = max_width.max(640) & !1;
    let valid_len = frame.stride.checked_mul(frame.height as usize).map(|n| frame.data.len() >= n).unwrap_or(false);
    if frame.width == 0 || frame.height == 0 || frame.stride < (frame.width as usize) * 4 || !valid_len || frame.width <= cap_w {
        return frame.clone();
    }
    let scale = cap_w as f64 / frame.width as f64;
    let dst_w = cap_w;
    let dst_h = (((frame.height as f64 * scale).round() as u32).max(360)) & !1;
    let dst_stride = (dst_w * 4) as usize;
    let mut out = vec![0u8; dst_stride * dst_h as usize];

    for dy in 0..dst_h as usize {
        let sy = (((dy as f64 + 0.5) / dst_h as f64) * frame.height as f64) as usize;
        let sy = sy.min(frame.height as usize - 1);
        let s_row = sy * frame.stride;
        let d_row = dy * dst_stride;
        for dx in 0..dst_w as usize {
            let sx = (((dx as f64 + 0.5) / dst_w as f64) * frame.width as f64) as usize;
            let sx = sx.min(frame.width as usize - 1);
            let sp = s_row + sx * 4;
            let dp = d_row + dx * 4;
            out[dp..dp + 4].copy_from_slice(&frame.data[sp..sp + 4]);
        }
    }
    BgraFrame { width: dst_w, height: dst_h, stride: dst_stride, data: out }
}

pub fn crop_bgra_roi(frame: &BgraFrame, roi: &NormRoi) -> BgraFrame {
    let valid_len = frame.stride.checked_mul(frame.height as usize).map(|n| frame.data.len() >= n).unwrap_or(false);
    if frame.width == 0 || frame.height == 0 || frame.stride < (frame.width as usize) * 4 || !valid_len {
        return BgraFrame { width: 0, height: 0, stride: 0, data: Vec::new() };
    }
    let x0 = ((roi.x.clamp(0.0, 1.0) * frame.width as f64).floor() as u32).min(frame.width.saturating_sub(1));
    let y0 = ((roi.y_top.clamp(0.0, 1.0) * frame.height as f64).floor() as u32).min(frame.height.saturating_sub(1));
    let cw = ((roi.w.clamp(0.0, 1.0) * frame.width as f64).ceil() as u32)
        .max(1)
        .min(frame.width - x0);
    let ch = ((roi.h.clamp(0.0, 1.0) * frame.height as f64).ceil() as u32)
        .max(1)
        .min(frame.height - y0);

    let dst_stride = (cw * 4) as usize;
    let mut data = vec![0u8; dst_stride * ch as usize];
    for row in 0..ch as usize {
        let src_off = (y0 as usize + row) * frame.stride + x0 as usize * 4;
        let dst_off = row * dst_stride;
        data[dst_off..dst_off + dst_stride]
            .copy_from_slice(&frame.data[src_off..src_off + dst_stride]);
    }
    BgraFrame { width: cw, height: ch, stride: dst_stride, data }
}

pub fn project_box_to_frame(
    roi: &NormRoi,
    roi_w: u32,
    roi_h: u32,
    bx: u32,
    by: u32,
    bw: u32,
    bh: u32,
    text: String,
    confidence: f32,
) -> OcrObservation {
    let rw = roi_w.max(1) as f64;
    let rh = roi_h.max(1) as f64;
    let center_x = roi.x + ((bx as f64 + bw as f64 * 0.5) / rw) * roi.w;
    let center_y = roi.y_top + ((by as f64 + bh as f64 * 0.5) / rh) * roi.h;
    OcrObservation {
        text,
        norm_x: center_x.clamp(0.0, 1.0),
        norm_y_top: center_y.clamp(0.0, 1.0),
        width: ((bw as f64 / rw) * roi.w).clamp(0.0, 1.0),
        height: ((bh as f64 / rh) * roi.h).clamp(0.0, 1.0),
        confidence,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn crops_roi_and_projects_normalized_box() {
        let frame = BgraFrame {
            width: 1920,
            height: 1080,
            stride: 1920 * 4,
            data: vec![0u8; 1920 * 1080 * 4],
        };
        let down = downscale_bgra_even(&frame, 1280);
        assert_eq!(down.width, 1280);
        assert_eq!(down.height, 720);

        let cropped = crop_bgra_roi(&down, &ROI_SHOP_BOTTOM);
        assert!(cropped.width > 1000 && cropped.height > 180);

        let obs = project_box_to_frame(
            &ROI_TOP_STAGE,
            cropped.width,
            100,
            cropped.width / 2 - 20,
            25,
            40,
            20,
            "4-1".into(),
            0.95,
        );
        assert!((obs.norm_x - 0.50).abs() < 0.02);
        assert!(obs.norm_y_top < 0.12);
    }
}
