use super::sqlite_db::{now_epoch_secs, SqliteDb};
use super::trial_quota::{load_trial_state, DailyProTrialState, DAILY_FREE_SESSIONS_LIMIT};
use crate::platform::PlatformOverlay;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::HashMap;
use std::time::Duration;

const OFFLINE_GRACE_SECS: i64 = 7 * 86_400;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LicenseStatus {
    pub license_key: String,
    pub plan_id: String,
    pub plan_name: String,
    pub is_valid: bool,
    pub expires_at: Option<String>,
    pub max_devices: i64,
    pub active_devices: i64,
    pub server_url: String,
    pub activated_epoch_secs: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EntitlementSnapshot {
    pub is_pro_active: bool,
    pub license: Option<LicenseStatus>,
    pub trial: DailyProTrialState,
    pub remaining_trial_sessions: i64,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ClientAuthResp {
    valid: Option<bool>,
    license_key: Option<String>,
    plan_id: Option<String>,
    plan_name: Option<String>,
    expires_at: Option<String>,
    max_devices: Option<i64>,
    active_devices: Option<i64>,
    error: Option<String>,
    ota_hud_layouts: Option<HashMap<String, Value>>,
}

pub fn is_valid_key_format(raw: &str) -> bool {
    let clean = raw.trim().to_uppercase();
    let parts: Vec<&str> = clean.split('-').collect();
    parts.len() == 5
        && parts[0] == "TFTP"
        && parts[1..].iter().all(|c| c.len() == 4 && c.chars().all(|ch| matches!(ch, 'A'..='Z' | '2'..='9')))
}

pub fn is_allowed_server_url(raw: &str) -> bool {
    let lower = raw.trim().to_lowercase();
    lower.starts_with("https://") || lower.starts_with("http://localhost") || lower.starts_with("http://127.0.0.1")
}

pub fn load_license_at(db: &SqliteDb, now_secs: i64) -> Option<LicenseStatus> {
    let raw = db.get_kv_json("license_status").ok().flatten()?;
    let status: LicenseStatus = serde_json::from_str(&raw).ok()?;
    if !status.is_valid { return None; }
    if now_secs - status.activated_epoch_secs > OFFLINE_GRACE_SECS {
        let _ = db.remove_kv("license_status");
        return None;
    }
    Some(status)
}

pub fn entitlement_snapshot(db: &SqliteDb, now_secs: i64) -> EntitlementSnapshot {
    let license = load_license_at(db, now_secs);
    let trial = load_trial_state(db, now_secs);
    let trial_active = trial.unlocked_until_epoch_secs.unwrap_or(0) > now_secs;
    let remaining = (DAILY_FREE_SESSIONS_LIMIT - trial.sessions_used).max(0);
    EntitlementSnapshot { is_pro_active: license.is_some() || trial_active, license, trial, remaining_trial_sessions: remaining }
}

fn client_payload(key: &str, platform: &dyn PlatformOverlay) -> Value {
    serde_json::json!({
        "licenseKey": key, "hardwareId": platform.hardware_id(), "deviceName": platform.device_name(),
        "osPlatform": platform.os_platform(), "osVersion": platform.os_version(), "appVersion": "3.3.0"
    })
}

pub async fn activate_license(db: &SqliteDb, platform: &dyn PlatformOverlay, license_key: &str, server_url: &str) -> Result<LicenseStatus, String> {
    let clean_key = license_key.trim().to_uppercase();
    if !is_valid_key_format(&clean_key) { return Err("Invalid key format (expected TFTP-XXXX-XXXX-XXXX-XXXX).".into()); }
    if !is_allowed_server_url(server_url) { return Err("License server URL must use https:// (or localhost HTTP).".into()); }
    let clean_base = server_url.trim().trim_end_matches('/').to_string();
    let client = reqwest::Client::builder().timeout(Duration::from_secs(12)).build().map_err(|e| e.to_string())?;
    let resp = client.post(format!("{clean_base}/api/v1/client/activate")).json(&client_payload(&clean_key, platform))
        .send().await.map_err(|e| format!("Network error: {e}"))?;
    let http_status = resp.status();
    let parsed: ClientAuthResp = resp.json().await.map_err(|e| format!("Bad JSON: {e}"))?;
    if !http_status.is_success() || parsed.valid != Some(true) {
        return Err(parsed.error.unwrap_or_else(|| format!("Activation rejected ({http_status})")));
    }
    if let Some(ota) = parsed.ota_hud_layouts {
        for (res_key, layout) in ota { let _ = db.save_hud_calibration(&res_key, true, &layout); }
    }
    let status = LicenseStatus {
        license_key: parsed.license_key.unwrap_or(clean_key),
        plan_id: parsed.plan_id.unwrap_or_else(|| "pro_season".into()),
        plan_name: parsed.plan_name.unwrap_or_else(|| "TFTOverlay Pro".into()),
        is_valid: true,
        expires_at: parsed.expires_at,
        max_devices: parsed.max_devices.unwrap_or(2),
        active_devices: parsed.active_devices.unwrap_or(1),
        server_url: clean_base,
        activated_epoch_secs: now_epoch_secs(),
    };
    db.set_kv_json("license_status", &serde_json::to_string(&status).map_err(|e| e.to_string())?)?;
    Ok(status)
}

pub async fn verify_saved_license(db: &SqliteDb, platform: &dyn PlatformOverlay) -> Option<LicenseStatus> {
    let raw = db.get_kv_json("license_status").ok().flatten()?;
    let saved: LicenseStatus = serde_json::from_str(&raw).ok()?;
    let now = now_epoch_secs();
    let endpoint = format!("{}/api/v1/client/verify", saved.server_url.trim_end_matches('/'));
    if let Ok(client) = reqwest::Client::builder().timeout(Duration::from_secs(8)).build() {
        if let Ok(resp) = client.post(&endpoint).json(&client_payload(&saved.license_key, platform)).send().await {
            let code = resp.status().as_u16();
            if code == 403 || code == 404 { let _ = db.remove_kv("license_status"); return None; }
            if (200..300).contains(&code) {
                if let Ok(parsed) = resp.json::<ClientAuthResp>().await {
                    if parsed.valid != Some(true) { let _ = db.remove_kv("license_status"); return None; }
                    let refreshed = LicenseStatus {
                        license_key: parsed.license_key.unwrap_or(saved.license_key),
                        plan_id: parsed.plan_id.unwrap_or(saved.plan_id),
                        plan_name: parsed.plan_name.unwrap_or(saved.plan_name),
                        is_valid: true,
                        expires_at: parsed.expires_at.or(saved.expires_at),
                        max_devices: parsed.max_devices.unwrap_or(saved.max_devices),
                        active_devices: parsed.active_devices.unwrap_or(saved.active_devices),
                        server_url: saved.server_url,
                        activated_epoch_secs: now,
                    };
                    if let Ok(json) = serde_json::to_string(&refreshed) { let _ = db.set_kv_json("license_status", &json); }
                    return Some(refreshed);
                }
            }
        }
    }
    if now - saved.activated_epoch_secs <= OFFLINE_GRACE_SECS { Some(saved) } else { let _ = db.remove_kv("license_status"); None }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn validates_tftp_keys_and_enforces_7_day_offline_grace() {
        assert!(is_valid_key_format("TFTP-AB23-CD45-EF67-GH89"));
        assert!(!is_valid_key_format("TFTP-0O1I-AAAA-BBBB-CCCC"));
        assert!(is_allowed_server_url("https://tft.example.com") && !is_allowed_server_url("http://evil.example.com"));
        let p = std::env::temp_dir().join("tft_overlay_lic_grace_test.sqlite");
        let _ = std::fs::remove_file(&p);
        let db = SqliteDb::open(p.clone()).expect("db");
        let lic = LicenseStatus {
            license_key: "TFTP-AB23-CD45-EF67-GH89".into(), plan_id: "pro_season".into(), plan_name: "Pro".into(),
            is_valid: true, expires_at: None, max_devices: 2, active_devices: 1,
            server_url: "https://tft.example.com".into(), activated_epoch_secs: 1_000_000,
        };
        db.set_kv_json("license_status", &serde_json::to_string(&lic).unwrap()).unwrap();
        assert!(load_license_at(&db, 1_000_000 + OFFLINE_GRACE_SECS - 10).is_some());
        assert!(load_license_at(&db, 1_000_000 + OFFLINE_GRACE_SECS + 10).is_none());
        drop(db);
        let _ = std::fs::remove_file(&p);
    }
}
