use super::sqlite_db::{now_epoch_secs, SqliteDb};
use rusqlite::params;
use serde::{Deserialize, Serialize};

pub const DAILY_FREE_SESSIONS_LIMIT: i64 = 3;
pub const TRIAL_SESSION_DURATION_SECS: i64 = 40 * 60;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DailyProTrialState {
    pub day_key: String,
    pub sessions_used: i64,
    pub unlocked_until_epoch_secs: Option<i64>,
}

pub fn current_day_key(epoch_secs: i64) -> String {
    let z = epoch_secs.div_euclid(86_400) + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    format!("{:04}-{:02}-{:02}", y + if m <= 2 { 1 } else { 0 }, m, d)
}

fn decode_trial_row(raw: Option<String>, today: &str, now_secs: i64) -> DailyProTrialState {
    if let Some(raw_str) = raw {
        if let Ok(parsed) = serde_json::from_str::<DailyProTrialState>(&raw_str) {
            if parsed.day_key == today {
                return parsed;
            }
            let carried = parsed.unlocked_until_epoch_secs.filter(|&u| u > now_secs);
            return DailyProTrialState { day_key: today.to_string(), sessions_used: 0, unlocked_until_epoch_secs: carried };
        }
    }
    DailyProTrialState { day_key: today.to_string(), sessions_used: 0, unlocked_until_epoch_secs: None }
}

pub fn load_trial_state(db: &SqliteDb, now_secs: i64) -> DailyProTrialState {
    let today = current_day_key(now_secs);
    let raw = db.get_kv_json("pro_trial_quota").ok().flatten();
    decode_trial_row(raw, &today, now_secs)
}

pub fn start_free_trial_session(db: &SqliteDb, now_secs: i64) -> Result<DailyProTrialState, String> {
    let today = current_day_key(now_secs);
    let ts = now_epoch_secs().to_string();
    db.with_conn(|conn| {
        let tx = conn.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate).map_err(|e| e.to_string())?;
        let existing: Option<String> = {
            let mut stmt = tx.prepare("SELECT value_json FROM app_kv_store WHERE key = 'pro_trial_quota'").map_err(|e| e.to_string())?;
            let mut rows = stmt.query([]).map_err(|e| e.to_string())?;
            rows.next().map_err(|e| e.to_string())?.and_then(|r| r.get(0).ok())
        };
        let mut cur = decode_trial_row(existing, &today, now_secs);
        if cur.unlocked_until_epoch_secs.unwrap_or(0) > now_secs {
            tx.commit().map_err(|e| e.to_string())?;
            return Ok(cur);
        }
        if cur.sessions_used >= DAILY_FREE_SESSIONS_LIMIT {
            return Err("Daily free Pro trial quota exhausted (3/3).".into());
        }
        cur.sessions_used += 1;
        cur.unlocked_until_epoch_secs = Some(now_secs + TRIAL_SESSION_DURATION_SECS);
        let raw = serde_json::to_string(&cur).map_err(|e| e.to_string())?;
        tx.execute(
            "INSERT INTO app_kv_store (key, value_json, updated_at) VALUES ('pro_trial_quota', ?1, ?2)
             ON CONFLICT(key) DO UPDATE SET value_json=excluded.value_json, updated_at=excluded.updated_at",
            params![raw, ts],
        ).map_err(|e| e.to_string())?;
        tx.commit().map_err(|e| e.to_string())?;
        Ok(cur)
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    #[test]
    fn enforces_3_per_day_40m_trial_quota_and_ota_protection() {
        let dir = std::env::temp_dir().join("tft_overlay_trial_test.sqlite");
        let _ = std::fs::remove_file(&dir);
        let db = SqliteDb::open(PathBuf::from(&dir)).expect("open sqlite");
        let day1 = 1_765_000_000;
        for idx in 1..=3 {
            let state = start_free_trial_session(&db, day1 + idx * 3_000).expect("trial start");
            assert_eq!(state.sessions_used, idx);
        }
        assert!(start_free_trial_session(&db, day1 + 12_000).is_err());
        assert_eq!(load_trial_state(&db, day1 + 90_000).sessions_used, 0);

        let user_prof = serde_json::json!({"shopY": 0.91});
        let ota_prof = serde_json::json!({"shopY": 0.77});
        db.save_hud_calibration("1920x1080_ui100", false, &user_prof).unwrap();
        db.save_hud_calibration("1920x1080_ui100", true, &ota_prof).unwrap();
        let saved = db.list_hud_calibrations().unwrap();
        assert_eq!(saved["1920x1080_ui100"]["shopY"], 0.91);
        drop(db);
        let _ = std::fs::remove_file(&dir);
    }
}
