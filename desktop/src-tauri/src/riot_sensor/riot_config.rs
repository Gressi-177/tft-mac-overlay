use serde_json::Value;
use std::fs;
use std::path::Path;

pub fn read_ui_scale(persisted_settings: &Path, game_cfg: &Path) -> i32 {
    if let Ok(raw) = fs::read_to_string(persisted_settings) {
        if let Some(scale) = parse_persisted_settings_scale(&raw) {
            return scale;
        }
    }
    if let Ok(raw) = fs::read_to_string(game_cfg) {
        if let Some(scale) = parse_game_cfg_scale(&raw).or_else(|| parse_macos_user_settings_scale(&raw)) {
            return scale;
        }
    }
    100
}

pub fn parse_macos_user_settings_scale(raw: &str) -> Option<i32> {
    for line in raw.lines() {
        let trimmed = line.trim();
        if trimmed.starts_with(';') || trimmed.starts_with('#') { continue; }
        let lower = trimmed.to_ascii_lowercase();
        if let Some(pos) = lower.find("uiscale=") {
            let num_str: String = trimmed[pos + 8..]
                .chars()
                .take_while(|c| c.is_ascii_digit() || *c == '.')
                .collect();
            if let Ok(f) = num_str.parse::<f64>() {
                if f.is_finite() && f > 0.0 {
                    let pct = if f <= 3.0 { f * 100.0 } else { f };
                    return Some(pct.round().clamp(10.0, 200.0) as i32);
                }
            }
        }
    }
    None
}

pub fn is_true_exclusive_fullscreen(cfg_path: &Path) -> bool {
    let Ok(raw) = fs::read_to_string(cfg_path) else { return false; };
    parse_is_exclusive_fullscreen(&raw)
}

pub fn parse_is_exclusive_fullscreen(raw: &str) -> bool {
    let is_unreal = raw.contains("[/Script/") || raw.contains("FullscreenMode=");
    for line in raw.lines() {
        let trimmed = line.trim();
        let Some((k, v)) = trimmed.split_once('=') else { continue; };
        let key = k.trim();
        let val = v.trim();
        if is_unreal && key.eq_ignore_ascii_case("FullscreenMode") {
            return val == "0"; // Unreal 1 = WindowedFullscreen (Borderless), 2 = Windowed
        }
        if !is_unreal && key.eq_ignore_ascii_case("WindowMode") {
            return val == "0";
        }
    }
    false
}

pub fn parse_persisted_settings_scale(raw: &str) -> Option<i32> {
    let val: Value = serde_json::from_str(raw).ok()?;
    let files = val.get("files")?.as_array()?;
    for file in files {
        let Some(sections) = file.get("sections").and_then(|s| s.as_array()) else { continue; };
        for sec in sections {
            let name = sec.get("name").and_then(|v| v.as_str()).unwrap_or("");
            if name != "HUD" { continue; }
            let Some(settings) = sec.get("settings").and_then(|s| s.as_array()) else { continue; };
            for item in settings {
                let k = item.get("name").and_then(|v| v.as_str()).unwrap_or("");
                if k == "GlobalScale" || k == "HUDScale" {
                    if let Some(f) = parse_num_str(item.get("value")?) {
                        if f.is_finite() && f > 0.0 {
                            return Some((f * 100.0).round().clamp(10.0, 200.0) as i32);
                        }
                    }
                }
            }
        }
    }
    None
}

pub fn parse_game_cfg_scale(raw: &str) -> Option<i32> {
    let mut in_hud = false;
    for line in raw.lines() {
        let trimmed = line.trim();
        if trimmed.starts_with('[') && trimmed.ends_with(']') {
            in_hud = trimmed.eq_ignore_ascii_case("[HUD]");
            continue;
        }
        if !in_hud { continue; }
        if let Some((k, v)) = trimmed.split_once('=') {
            let key = k.trim();
            if key == "GlobalScale" || key == "HUDScale" {
                if let Ok(f) = v.trim().parse::<f64>() {
                    if f.is_finite() && f > 0.0 {
                        return Some((f * 100.0).round().clamp(10.0, 200.0) as i32);
                    }
                }
            }
        }
    }
    None
}

fn parse_num_str(v: &Value) -> Option<f64> {
    if let Some(f) = v.as_f64() {
        return Some(f);
    }
    v.as_str().and_then(|s| s.trim().parse::<f64>().ok())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn extracts_hud_scale_from_persisted_and_cfg() {
        let json = r#"{"files":[{"name":"game.cfg","sections":[{"name":"HUD","settings":[{"name":"GlobalScale","value":"0.75"}]}]}]}"#;
        assert_eq!(parse_persisted_settings_scale(json), Some(75));
        let cfg = "[General]\nWidth=1920\n[HUD]\nHUDScale=0.80\n";
        assert_eq!(parse_game_cfg_scale(cfg), Some(80));
        let ini = "[/Script/TFT.TFTGameUserSettings]\nUIScale=0.85\n";
        assert_eq!(parse_macos_user_settings_scale(ini), Some(85));
        let win_ini = "[/Script/TFTSettings.TFTUserSettings]\nGraphicsSettings=(QualitySettingPreset=3,UIScale=1.000000)\nFullscreenMode=1\n";
        assert_eq!(parse_macos_user_settings_scale(win_ini), Some(100));
        assert!(!parse_is_exclusive_fullscreen(win_ini));
        assert!(parse_is_exclusive_fullscreen("[/Script/TFTSettings.TFTUserSettings]\nFullscreenMode=0\n"));
    }
}
