use super::onnx_engine::OnnxOcrEngine;
use super::pixel_fingerprint::detect_shop_grid;
use super::scan_coordinator::AdaptiveVisionState;
use super::BgraFrame;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::path::Path;
use windows::core::PCWSTR;
use windows::Win32::Foundation::RECT;
use windows::Win32::Graphics::Gdi::{
    CreateCompatibleDC, CreateDIBSection, CreateFontW, CreateSolidBrush, DeleteDC, DeleteObject,
    DrawTextW, FillRect, GdiFlush, SelectObject, SetBkMode, SetTextColor, BITMAPINFO,
    BITMAPINFOHEADER, BI_RGB, CLEARTYPE_QUALITY, CLIP_DEFAULT_PRECIS, DEFAULT_CHARSET,
    DEFAULT_PITCH, DIB_RGB_COLORS, DT_CENTER, DT_SINGLELINE, DT_VCENTER, FW_BOLD,
    OUT_DEFAULT_PRECIS, TRANSPARENT,
};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DemoScenarioSpec {
    pub id: usize,
    pub name: String,
    pub stage: String,
    pub hp: i32,
    pub level: i32,
    pub gold: i32,
    pub augments: Vec<String>,
    pub shop_units: Vec<String>,
}

pub fn default_demo_scenarios() -> Vec<DemoScenarioSpec> {
    vec![
        DemoScenarioSpec { id: 0, name: "1. Stage 2-1: 3 Augments".into(), stage: "2-1".into(), hp: 100, level: 4, gold: 10, augments: vec!["Rich Get Richer".into(), "Component Buffet".into(), "Pandora Items".into()], shop_units: vec!["Lillia".into(), "Neeko".into(), "Gragas".into(), "Jhin".into(), "Zac".into()] },
        DemoScenarioSpec { id: 1, name: "2. Stage 4-1: 52 HP".into(), stage: "4-1".into(), hp: 52, level: 8, gold: 54, augments: vec![], shop_units: vec!["Leona".into(), "Galio".into(), "Ahri".into(), "Thresh".into(), "Vayne".into()] },
        DemoScenarioSpec { id: 2, name: "3. Stage 4-5: 74 HP".into(), stage: "4-5".into(), hp: 74, level: 9, gold: 42, augments: vec![], shop_units: vec!["Bard".into(), "Ekko".into(), "Mel".into(), "Leona".into(), "Mundo".into()] },
        DemoScenarioSpec { id: 3, name: "4. Stage 5-1: Lv10".into(), stage: "5-1".into(), hp: 18, level: 10, gold: 36, augments: vec![], shop_units: vec!["Smeech".into(), "Sona".into(), "Rakan".into(), "Rell".into(), "Viego".into()] },
    ]
}

/// Renders a 1280x720 top-down BGRA UMG HUD frame using native Windows GDI ClearType text.
pub fn render_umg_scenario_frame(sc: &DemoScenarioSpec) -> Result<BgraFrame, String> {
    let (w, h) = (1280i32, 720i32);
    let scale = w as f64 / 1920.0;
    unsafe {
        let hdc = CreateCompatibleDC(None);
        if hdc.is_invalid() { return Err("CreateCompatibleDC failed".into()); }
        let bmi = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: w, biHeight: -h, biPlanes: 1, biBitCount: 32, biCompression: BI_RGB.0,
                ..Default::default()
            },
            ..Default::default()
        };
        let mut bits: *mut std::ffi::c_void = std::ptr::null_mut();
        let hbmp = CreateDIBSection(hdc, &bmi, DIB_RGB_COLORS, &mut bits, None, 0)
            .map_err(|e| { let _ = DeleteDC(hdc); format!("CreateDIBSection: {e}") })?;
        let old_bmp = SelectObject(hdc, hbmp);
        SetBkMode(hdc, TRANSPARENT);

        let bg = CreateSolidBrush(windows::Win32::Foundation::COLORREF(0x001A130E));
        FillRect(hdc, &RECT { left: 0, top: 0, right: w, bottom: h }, bg);
        let _ = DeleteObject(bg);

        // Paint 5 high-contrast shop cards (x=0.25..0.77, y=0.84..0.985) with unit-tinted splash art & 4 dark gutters
        let card_x0 = (w as f64 * 0.25) as i32;
        let stride_px = (w as f64 * 0.104) as i32;
        let card_top = (h as f64 * 0.84) as i32;
        let card_bot = (h as f64 * 0.985) as i32;
        for c in 0..5 {
            let name = sc.shop_units.get(c).map(|s| s.as_str()).unwrap_or("");
            let hash: u32 = name.bytes().fold(17u32, |acc, b| acc.wrapping_mul(31).wrapping_add(b as u32));
            let r_ch = 0x45 + (hash % 0x45);
            let g_ch = 0x40 + ((hash >> 5) % 0x45);
            let b_ch = 0x38 + ((hash >> 10) % 0x45);
            let card_brush = CreateSolidBrush(windows::Win32::Foundation::COLORREF((b_ch << 16) | (g_ch << 8) | r_ch));
            let r = RECT { left: card_x0 + (c as i32) * stride_px + 4, top: card_top, right: card_x0 + ((c as i32) + 1) * stride_px - 4, bottom: card_bot };
            FillRect(hdc, &r, card_brush);
            let _ = DeleteObject(card_brush);
        }

        draw_label(hdc, &sc.stage, 28, w / 2 - 55, 8, w / 2 + 55, 52, 0x00FFFFFF);
        draw_label(hdc, &format!("HP {}", sc.hp), 24, (w as f64 * 0.85) as i32, (h as f64 * 0.30) as i32, w - 12, (h as f64 * 0.38) as i32, 0x00FFFFFF);
        draw_label(hdc, &format!("Lv. {}", sc.level), 24, (w as f64 * 0.10) as i32, (h as f64 * 0.84) as i32, (w as f64 * 0.24) as i32, (h as f64 * 0.92) as i32, 0x00FFFFFF);
        draw_label(hdc, &format!("{}", sc.gold), 24, (w as f64 * 0.45) as i32, (h as f64 * 0.77) as i32, (w as f64 * 0.55) as i32, (h as f64 * 0.84) as i32, 0x0046D2FF);

        for (i, unit) in sc.shop_units.iter().take(5).enumerate() {
            let left = card_x0 + (i as i32) * stride_px + 6;
            let right = card_x0 + ((i as i32) + 1) * stride_px - 6;
            draw_label(hdc, unit, 21, left, (h as f64 * 0.90) as i32, right, card_bot - 4, 0x00FFFFFF);
        }

        let aug_offsets = [-408.0, 0.0, 405.0];
        let aug_brush = CreateSolidBrush(windows::Win32::Foundation::COLORREF(0x00342A20));
        for (i, aug) in sc.augments.iter().take(3).enumerate() {
            let cx = (w as f64 * 0.5 + aug_offsets[i] * scale) as i32;
            let r = RECT { left: cx - 125, top: (h as f64 * 0.39) as i32, right: cx + 125, bottom: (h as f64 * 0.58) as i32 };
            FillRect(hdc, &r, aug_brush);
            draw_label(hdc, aug, 22, r.left + 6, r.top + 36, r.right - 6, r.bottom - 36, 0x00FFFFFF);
        }
        let _ = DeleteObject(aug_brush);

        let _ = GdiFlush();
        let stride = (w * 4) as usize;
        let total = stride * h as usize;
        let res = if !bits.is_null() {
            let mut data = vec![0u8; total];
            data.copy_from_slice(std::slice::from_raw_parts(bits as *const u8, total));
            Ok(BgraFrame { width: w as u32, height: h as u32, stride, data })
        } else {
            Err("Null GDI DIB pointer".into())
        };
        SelectObject(hdc, old_bmp);
        let _ = DeleteObject(hbmp);
        let _ = DeleteDC(hdc);
        res
    }
}

unsafe fn draw_label(hdc: windows::Win32::Graphics::Gdi::HDC, text: &str, px: i32, l: i32, t: i32, r: i32, b: i32, color: u32) {
    let face: Vec<u16> = "Segoe UI\0".encode_utf16().collect();
    let font = CreateFontW(px, 0, 0, 0, FW_BOLD.0 as i32, 0, 0, 0, DEFAULT_CHARSET.0 as u32, OUT_DEFAULT_PRECIS.0 as u32, CLIP_DEFAULT_PRECIS.0 as u32, CLEARTYPE_QUALITY.0 as u32, DEFAULT_PITCH.0 as u32, PCWSTR(face.as_ptr()));
    if font.is_invalid() { return; }
    let old = SelectObject(hdc, font);
    SetTextColor(hdc, windows::Win32::Foundation::COLORREF(color));
    let mut wide: Vec<u16> = text.encode_utf16().collect();
    let mut rect = RECT { left: l, top: t, right: r, bottom: b };
    DrawTextW(hdc, &mut wide, &mut rect, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
    SelectObject(hdc, old);
    let _ = DeleteObject(font);
}

pub fn run_headless_demo_verification(models_dir: &Path) -> Result<Value, String> {
    let engine = OnnxOcrEngine::load(models_dir)?;
    let scenarios = default_demo_scenarios();
    let mut adaptive = AdaptiveVisionState::default();
    let mut reports = Vec::new();

    for sc in &scenarios {
        let frame = render_umg_scenario_frame(sc)?;
        let scan = adaptive.scan_frame(&engine, &frame, &sc.name, true)?;
        let texts: Vec<String> = scan.observations.iter().map(|o| o.text.clone()).collect();
        let grid_ok = detect_shop_grid(&frame).is_some();
        reports.push(serde_json::json!({
            "scenario": sc.name,
            "stageExpected": sc.stage,
            "elapsedMs": scan.elapsed_ms,
            "observationCount": scan.observations.len(),
            "detectedShopGrid": grid_ok,
            "texts": texts,
            "observations": scan.observations
        }));
    }

    // Verify Path A (0ms identical frame skip) & Path B (shop-only change)
    let f1 = render_umg_scenario_frame(&scenarios[1])?;
    let _ = adaptive.scan_frame(&engine, &f1, "path_c_base", true)?;
    let path_a = adaptive.scan_frame(&engine, &f1, "path_a_repeat", false)?;
    let mut f1_rolled = scenarios[1].clone();
    f1_rolled.shop_units = vec!["Jhin".into(), "Zac".into(), "Sona".into(), "Rell".into(), "Bard".into()];
    let f1_mod = render_umg_scenario_frame(&f1_rolled)?;
    let path_b = adaptive.scan_frame(&engine, &f1_mod, "path_b_shop_roll", false)?;

    Ok(serde_json::json!({
        "ok": path_a.skipped_ocr && path_b.scan_tier == "path_b",
        "pathASkipped": path_a.skipped_ocr,
        "pathAElapsedMs": path_a.elapsed_ms,
        "pathBTier": path_b.scan_tier,
        "pathBElapsedMs": path_b.elapsed_ms,
        "scenarios": reports
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::vision::resolve_models_dir;

    #[test]
    fn verify_demo_pipeline_runs_real_onnx_and_adaptive_tiers() {
        let models_dir = resolve_models_dir(None);
        let report = run_headless_demo_verification(&models_dir).expect("demo verification");
        assert_eq!(report["pathASkipped"], true, "Path A must skip unchanged frame");
        assert_eq!(report["pathBTier"], "path_b", "Path B must trigger on shop-only change");
        let scenarios = report["scenarios"].as_array().unwrap();
        assert_eq!(scenarios.len(), 4);
        for sc in scenarios {
            assert_eq!(sc["detectedShopGrid"], true, "shop grid must lock on {}", sc["scenario"]);
            assert!(sc["observationCount"].as_u64().unwrap() >= 3, "expected >=3 ONNX OCR hits in {}", sc["scenario"]);
        }
    }
}
