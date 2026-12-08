pub mod lcu_client;
pub mod log_tailer;
pub mod riot_config;

use crate::platform::{current_platform, GameWindowBounds};
use lcu_client::{LcuClient, LcuStatus};
use log_tailer::TftLogSnapshot;
use serde::{Deserialize, Serialize};
use serde_json::Value;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OpponentEntry {
    pub game_name: String,
    pub tag_line: String,
    pub riot_id: String,
    pub puuid: String,
    pub cell_id: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RiotSensorSnapshot {
    pub lcu_connected: bool,
    pub game_client_running: bool,
    pub detected_source: String,
    pub phase: String,
    pub region: String,
    pub self_riot_id: Option<String>,
    pub game_id: Option<String>,
    pub queue_id: Option<i64>,
    pub opponents: Vec<OpponentEntry>,
    pub ui_scale: i32,
    pub game_window: Option<GameWindowBounds>,
    pub exclusive_fullscreen_warning: bool,
    pub latest_eog: Option<Value>,
}

pub fn collect_sensor_snapshot(lcu: &LcuClient, lcu_status: Option<LcuStatus>, _unused: ()) -> RiotSensorSnapshot {
    let platform = current_platform();
    let paths = platform.riot_paths();
    let log_snap: Option<TftLogSnapshot> = log_tailer::inspect_tft_log(&paths.tft_log_path);
    let eog_file = log_tailer::read_eog_file(&paths.eog_stats_path);
    let ui_scale = riot_config::read_ui_scale(&paths.persisted_settings_path, &paths.game_cfg_path);
    let game_window = platform.locate_game_window();
    let game_running = game_window.is_some();
    let fullscreen_warn = game_running && riot_config::is_true_exclusive_fullscreen(&paths.game_cfg_path);
    let _ = lcu;

    let (log_region, log_self, log_phase, log_game_id, log_queue, log_opps) = match log_snap {
        Some(ls) => (ls.region, ls.self_riot_id, ls.phase, ls.game_id, ls.queue_id, ls.opponents),
        None => ("VN2".into(), None, None, None, None, Vec::new()),
    };

    let (lcu_connected, detected_source, phase, lcu_self, lcu_game_id, lcu_queue, lcu_opps, lcu_eog) = match lcu_status {
        Some(s) => (true, "lcu".to_string(), s.phase, s.self_riot_id, s.game_id, s.queue_id, s.opponents, s.eog_stats),
        None if game_running => (
            true,
            "standalone_tft".to_string(),
            log_phase.unwrap_or_else(|| "Frontend".into()),
            None,
            None,
            None,
            Vec::new(),
            None,
        ),
        None => (false, "idle".to_string(), "Idle".into(), None, None, None, Vec::new(), None),
    };

    RiotSensorSnapshot {
        lcu_connected,
        game_client_running: game_running,
        detected_source,
        phase,
        region: log_region,
        self_riot_id: lcu_self.or(log_self),
        game_id: lcu_game_id.or(log_game_id),
        queue_id: lcu_queue.or(log_queue),
        opponents: if !lcu_opps.is_empty() { lcu_opps } else { log_opps },
        ui_scale,
        game_window,
        exclusive_fullscreen_warning: fullscreen_warn,
        latest_eog: lcu_eog.or(eog_file),
    }
}
