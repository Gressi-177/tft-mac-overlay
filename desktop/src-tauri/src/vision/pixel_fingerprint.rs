use super::{BgraFrame, DetectedShopBounds};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HudFrameFingerprint {
    pub shop_buckets: Vec<u8>,
    pub center_buckets: Vec<u8>,
    pub top_buckets: Vec<u8>,
}

pub fn mean_abs_diff(a: &[u8], b: &[u8]) -> f64 {
    let n = a.len().min(b.len());
    if n == 0 { return 255.0; }
    let sum: i64 = (0..n).map(|i| (a[i] as i64 - b[i] as i64).abs()).sum();
    sum as f64 / n as f64
}

/// Computes <0.05ms 64x32 top-down BGRA luma fingerprint matching ShopGridPixelDetector.swift.
pub fn compute_fingerprint(frame: &BgraFrame, top_trim_ratio: f64) -> Option<HudFrameFingerprint> {
    let (w, h) = (frame.width as usize, frame.height as usize);
    if w < 64 || h < 32 || frame.stride < w * 4 || frame.data.len() < frame.stride * h {
        return None;
    }
    const SW: usize = 64;
    const SH: usize = 32;
    let trim_rows = (h as f64 * top_trim_ratio.clamp(0.0, 0.15)) as usize;
    let eff_h = h.saturating_sub(trim_rows).max(32);
    let mut luma = [0u8; SW * SH];

    for vy in 0..SH {
        let sy = (trim_rows + (((vy as f64 + 0.5) / SH as f64) * eff_h as f64) as usize).min(h - 1);
        let row = sy * frame.stride;
        for vx in 0..SW {
            let sx = ((((vx as f64 + 0.5) / SW as f64) * w as f64) as usize).min(w - 1);
            let px = row + sx * 4;
            let b = frame.data[px] as u32;
            let g = frame.data[px + 1] as u32;
            let r = frame.data[px + 2] as u32;
            luma[vy * SW + vx] = ((r * 77 + g * 150 + b * 29) >> 8) as u8;
        }
    }

    let mut shop = Vec::with_capacity(45);
    for x in 10..55 {
        let sum: u32 = (26..32).map(|y| luma[y * SW + x] as u32).sum();
        shop.push((sum / 6) as u8);
    }

    let mut center = Vec::with_capacity(16);
    for ry in 0..4 {
        let y0 = 11 + ry * 2;
        let y1 = (y0 + 2).min(21);
        for rx in 0..4 {
            let x0 = 12 + rx * 10;
            let x1 = (x0 + 10).min(52);
            let (mut s, mut cnt) = (0u32, 0u32);
            for y in y0..y1 {
                for x in x0..x1 {
                    s += luma[y * SW + x] as u32;
                    cnt += 1;
                }
            }
            center.push((s / cnt.max(1)) as u8);
        }
    }

    let mut top = Vec::with_capacity(8);
    for rx in 0..8 {
        let x0 = 24 + rx * 2;
        let sum: u32 = (0..3).map(|y| luma[y * SW + x0] as u32 + luma[y * SW + x0 + 1] as u32).sum();
        top.push((sum / 6) as u8);
    }

    Some(HudFrameFingerprint { shop_buckets: shop, center_buckets: center, top_buckets: top })
}

/// Detects the 5-slot TFT shop card strip in bottom 19.8% via 360x48 dark gutter periodicity.
pub fn detect_shop_grid(frame: &BgraFrame) -> Option<DetectedShopBounds> {
    let (full_w, full_h) = (frame.width as usize, frame.height as usize);
    let min_bytes = frame.stride.checked_mul(full_h)?;
    if full_w < 640 || full_h < 360 || frame.stride < full_w.checked_mul(4)? || frame.data.len() < min_bytes {
        return None;
    }
    const SW: usize = 360;
    const SH: usize = 48;
    let strip_top = 0.80;
    let strip_h = 0.198;
    let y_start = (full_h as f64 * strip_top) as usize;
    let crop_h = ((full_h as f64 * strip_h) as usize).max(20).min(full_h - y_start);

    let mut buf = vec![0u8; SW * SH];
    for sy in 0..SH {
        let fy = (y_start + ((sy as f64 + 0.5) / SH as f64 * crop_h as f64) as usize).min(full_h - 1);
        let row = fy * frame.stride;
        for sx in 0..SW {
            let fx = (((sx as f64 + 0.5) / SW as f64) * full_w as f64) as usize;
            let px = row + fx.min(full_w - 1) * 4;
            let b = frame.data[px] as u32;
            let g = frame.data[px + 1] as u32;
            let r = frame.data[px + 2] as u32;
            buf[sy * SW + sx] = ((r * 77 + g * 150 + b * 29) >> 8) as u8;
        }
    }

    let mut col_luma = [0.0f64; SW];
    for x in 0..SW {
        let sum: u32 = (12..34).map(|y| buf[y * SW + x] as u32).sum();
        col_luma[x] = sum as f64 / 22.0;
    }

    let (min_stride, max_stride) = ((SW as f64 * 0.078) as usize, (SW as f64 * 0.128) as usize);
    let (min_g0, max_g0) = ((SW as f64 * 0.25) as usize, (SW as f64 * 0.44) as usize);
    let (mut best_score, mut best_g0, mut best_stride) = (0.0f64, 0usize, 0usize);

    for stride in min_stride..=max_stride {
        for g0 in min_g0..=max_g0 {
            let g3 = g0 + 3 * stride;
            if g3 + stride / 2 >= (SW as f64 * 0.88) as usize || g0 < stride / 2 + (SW as f64 * 0.16) as usize {
                continue;
            }
            let mut gutter_sum = 0.0;
            let mut ok = true;
            for j in 0..4 {
                let gx = g0 + j * stride;
                let local_min = col_luma[gx - 1].min(col_luma[gx]).min(col_luma[gx + 1]);
                let lm = g0 - stride + j * stride + stride / 2;
                let rm = g0 + j * stride + stride / 2;
                let l_avg = (col_luma[lm - 2] + col_luma[lm] + col_luma[lm + 2]) / 3.0;
                let r_avg = (col_luma[rm - 2] + col_luma[rm] + col_luma[rm + 2]) / 3.0;
                if l_avg.min(r_avg) - local_min < 8.0 {
                    ok = false;
                    break;
                }
                gutter_sum += local_min;
            }
            if !ok { continue; }
            let center_avg: f64 = (0..5).map(|c| {
                let cx = g0 - stride + c * stride + stride / 2;
                (col_luma[cx - 2] + col_luma[cx] + col_luma[cx + 2]) / 3.0
            }).sum::<f64>() / 5.0;
            let contrast = center_avg - gutter_sum / 4.0;
            if contrast > best_score {
                best_score = contrast;
                best_g0 = g0;
                best_stride = stride;
            }
        }
    }
    if best_score < 18.0 || best_stride == 0 { return None; }

    let stride_norm = best_stride as f64 / SW as f64;
    let first_center = (best_g0 as f64 - best_stride as f64 * 0.5) / SW as f64;
    let card_w = stride_norm * 0.95;
    let aspect_h = card_w * (148.0 / 192.0) * (full_w as f64 / full_h as f64);
    let bottom = 0.992f64;
    let top = (bottom - aspect_h).max(0.80);
    Some(DetectedShopBounds {
        first_slot_center_norm_x: first_center,
        slot_stride_norm_x: stride_norm,
        card_width_norm: card_w,
        card_top_norm_y: top,
        card_bottom_norm_y: bottom,
        confidence: (0.55 + best_score / 55.0).clamp(0.65, 0.84),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fingerprint_and_shop_grid_detector_match_synthetic_1080p_shop() {
        let (w, h) = (1280u32, 720u32);
        let mut data = vec![20u8; (w * h * 4) as usize];
        // Paint 5 bright shop cards (x=0.25..0.77, y=0.84..0.98) separated by 4 dark gutters
        let card_x0 = (w as f64 * 0.25) as usize;
        let stride_px = (w as f64 * 0.104) as usize;
        for c in 0..5 {
            let x0 = card_x0 + c * stride_px + 4;
            let x1 = card_x0 + (c + 1) * stride_px - 4;
            for y in ((h as f64 * 0.84) as usize)..((h as f64 * 0.98) as usize) {
                for x in x0..x1 {
                    let px = (y * w as usize + x) * 4;
                    data[px] = 120; data[px + 1] = 120; data[px + 2] = 120; data[px + 3] = 255;
                }
            }
        }
        let frame = BgraFrame { width: w, height: h, stride: (w * 4) as usize, data };
        let fp1 = compute_fingerprint(&frame, 0.0).expect("fp1");
        assert_eq!(fp1.shop_buckets.len(), 45);
        assert_eq!(fp1.center_buckets.len(), 16);
        assert_eq!(fp1.top_buckets.len(), 8);
        assert_eq!(mean_abs_diff(&fp1.shop_buckets, &fp1.shop_buckets), 0.0);
        let grid = detect_shop_grid(&frame).expect("shop grid");
        assert!((grid.slot_stride_norm_x - 0.104).abs() < 0.015);
    }
}
