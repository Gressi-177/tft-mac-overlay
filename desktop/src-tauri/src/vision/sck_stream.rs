use super::{BgraFrame, FrameCapturer};
use std::process::Command;
use std::sync::atomic::{AtomicU64, Ordering};

static CAP_SEQ: AtomicU64 = AtomicU64::new(1);

/// macOS CoreGraphics / screencapture adapter feeding shared pixel_fingerprint & ONNX OCR.
pub struct MacosFrameCapturer;

impl FrameCapturer for MacosFrameCapturer {
    fn capture_hwnd(&self, window_id: isize, max_width: u32) -> Result<BgraFrame, String> {
        let seq = CAP_SEQ.fetch_add(1, Ordering::Relaxed);
        let tmp = std::env::temp_dir().join(format!("tft_overlay_mac_{}_{}.bmp", std::process::id(), seq));
        let tmp_str = tmp.to_str().ok_or("Non-UTF8 temp path")?.to_string();

        let mut cmd = Command::new("/usr/sbin/screencapture");
        cmd.args(["-x", "-t", "bmp"]);
        if window_id > 1 {
            cmd.args(["-l", &window_id.to_string()]);
        }
        cmd.arg(&tmp_str);

        let status = cmd.status().map_err(|e| format!("screencapture failed: {e}"));
        let bytes = match status {
            Ok(s) if s.success() => std::fs::read(&tmp).map_err(|e| e.to_string()),
            Ok(_) => Err("screencapture exited non-zero (check Screen Recording permission)".into()),
            Err(e) => Err(e),
        };
        let _ = std::fs::remove_file(&tmp);
        let frame = parse_uncompressed_bmp_bgra(&bytes?)?;
        Ok(super::roi_cropper::downscale_bgra_even(&frame, max_width))
    }
}

fn parse_uncompressed_bmp_bgra(bytes: &[u8]) -> Result<BgraFrame, String> {
    if bytes.len() < 54 || &bytes[0..2] != b"BM" {
        return Err("Invalid BMP header".into());
    }
    let offset = u32::from_le_bytes(bytes[10..14].try_into().unwrap()) as usize;
    let width = i32::from_le_bytes(bytes[18..22].try_into().unwrap());
    let raw_h = i32::from_le_bytes(bytes[22..26].try_into().unwrap());
    let bpp = u16::from_le_bytes(bytes[28..30].try_into().unwrap());
    let compression = u32::from_le_bytes(bytes[30..34].try_into().unwrap());
    if width <= 0 || raw_h == 0 || (bpp != 24 && bpp != 32) || compression != 0 {
        return Err("Unsupported or compressed BMP geometry".into());
    }
    let w = width as usize;
    let h = raw_h.unsigned_abs() as usize;
    if w > 8192 || h > 8192 {
        return Err("BMP dimensions exceed safe bounds".into());
    }
    let top_down = raw_h < 0;
    let src_bpp = (bpp / 8) as usize;
    let src_stride = (w.checked_mul(src_bpp).ok_or("stride overflow")? + 3) & !3;
    let dst_stride = w.checked_mul(4).ok_or("dst stride overflow")?;
    let src_total = src_stride.checked_mul(h).ok_or("src size overflow")?;
    let end_off = offset.checked_add(src_total).ok_or("offset overflow")?;
    if end_off > bytes.len() {
        return Err("Truncated BMP body".into());
    }
    let dst_total = dst_stride.checked_mul(h).ok_or("dst size overflow")?;
    let mut data = vec![255u8; dst_total];
    for y in 0..h {
        let sy = if top_down { y } else { h - 1 - y };
        let s_row = offset + sy * src_stride;
        let d_row = y * dst_stride;
        for x in 0..w {
            let sp = s_row + x * src_bpp;
            let dp = d_row + x * 4;
            data[dp] = bytes[sp];
            data[dp + 1] = bytes[sp + 1];
            data[dp + 2] = bytes[sp + 2];
            data[dp + 3] = if src_bpp == 4 { bytes[sp + 3] } else { 255 };
        }
    }
    Ok(BgraFrame { width: w as u32, height: h as u32, stride: dst_stride, data })
}
