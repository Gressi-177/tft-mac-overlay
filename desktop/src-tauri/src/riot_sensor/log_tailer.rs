use super::OpponentEntry;
use base64::engine::general_purpose::STANDARD;
use base64::Engine;
use serde_json::Value;
use std::fs::{self, OpenOptions};
use std::io::{Read, Seek, SeekFrom};
use std::path::Path;

const MAX_TAIL_BYTES: u64 = 3_000_000;

#[derive(Debug, Clone)]
pub struct TftLogSnapshot {
    pub region: String,
    pub self_riot_id: Option<String>,
    pub phase: Option<String>,
    pub game_id: Option<String>,
    pub queue_id: Option<i64>,
    pub opponents: Vec<OpponentEntry>,
}

pub fn inspect_tft_log(path: &Path) -> Option<TftLogSnapshot> {
    if !path.exists() { return None; }
    let mut opts = OpenOptions::new();
    opts.read(true);
    #[cfg(windows)]
    {
        use std::os::windows::fs::OpenOptionsExt;
        opts.share_mode(7);
    }
    let mut file = opts.open(path).ok()?;
    let size = file.seek(SeekFrom::End(0)).ok()?;
    if size == 0 { return None; }
    let header_len = size.min(64_000) as usize;
    let _ = file.seek(SeekFrom::Start(0));
    let mut header_buf = vec![0u8; header_len];
    let _ = file.read(&mut header_buf);
    let _ = file.seek(SeekFrom::Start(size.saturating_sub(MAX_TAIL_BYTES)));
    let mut tail_buf = Vec::new();
    let _ = file.read_to_end(&mut tail_buf);
    Some(parse_log_texts(&String::from_utf8_lossy(&header_buf), &String::from_utf8_lossy(&tail_buf)))
}

pub fn parse_log_texts(header_text: &str, tail_text: &str) -> TftLogSnapshot {
    let region = extract_region(header_text).or_else(|| extract_region(tail_text)).unwrap_or_else(|| "VN2".into());
    let self_riot_id = extract_latest_self_id(tail_text).or_else(|| extract_latest_self_id(header_text));
    let self_lower = self_riot_id.as_ref().map(|s| s.to_lowercase());
    let self_name_only = self_lower.as_deref().and_then(|s| s.split('#').next()).map(|s| s.to_string());
    let (phase, mut queue_id) = extract_standalone_phase_and_queue(tail_text);
    let (mut game_id, mut opponents) = (None, Vec::new());

    for line in tail_text.lines().rev() {
        if !line.contains("tbdGameDtoV1") || !line.contains("alliedTeam") { continue; }
        let (Some(start), Some(end)) = (line.find('{'), line.rfind('}')) else { continue; };
        if start > end { continue; }
        if let Some((gid, qid, entries)) = decode_team_builder_line(&line[start..=end]) {
            game_id = gid;
            if qid.is_some() { queue_id = qid; }
            opponents = entries.into_iter().filter(|e| {
                self_lower.as_deref() != Some(e.riot_id.to_lowercase().as_str())
                    && self_name_only.as_deref() != Some(e.game_name.to_lowercase().as_str())
            }).take(7).collect();
            if !opponents.is_empty() { break; }
        }
    }
    TftLogSnapshot { region, self_riot_id, phase, game_id, queue_id, opponents }
}

pub fn read_eog_file(path: &Path) -> Option<Value> {
    if !path.exists() { return None; }
    fs::read_to_string(path).ok().and_then(|s| serde_json::from_str::<Value>(&s).ok())
}

fn extract_region(text: &str) -> Option<String> {
    if let Some(idx) = text.find("-riotgamesapi-settings=") {
        let token: String = text[idx + 23..].chars().take_while(|c| !c.is_whitespace()).collect();
        if !token.is_empty() {
            let rem = token.len() % 4;
            let padded = if rem == 0 { token } else { format!("{token}{}", "=".repeat(4 - rem)) };
            if let Ok(bytes) = STANDARD.decode(padded) {
                if let Ok(val) = serde_json::from_slice::<Value>(&bytes) {
                    if let Some(reg) = val.get("default_region").and_then(|v| v.as_str()).filter(|s| !s.is_empty()) {
                        return Some(reg.to_uppercase());
                    }
                }
            }
        }
    }
    let marker = "\"platformId\":\"";
    if let Some(pos) = text.rfind(marker) {
        let reg: String = text[pos + marker.len()..].chars().take_while(|c| c.is_ascii_alphanumeric()).collect();
        if !reg.is_empty() { return Some(reg.to_uppercase()); }
    }
    None
}

fn extract_standalone_phase_and_queue(tail_text: &str) -> (Option<String>, Option<i64>) {
    let mut phase: Option<String> = None;
    let mut queue_id: Option<i64> = None;
    for line in tail_text.lines() {
        for qm in ["ActiveQueueId=[", "QueueId[", "to ["] {
            if let Some(pos) = line.find(qm) {
                let digits: String = line[pos + qm.len()..].chars().take_while(|c| c.is_ascii_digit()).collect();
                if let Ok(q) = digits.parse::<i64>() {
                    if q >= 1000 { queue_id = Some(q); }
                }
            }
        }
        if line.contains("Entering LobbyState[ETFTLobbyState::InGame]") {
            phase = Some("InProgress".into());
        } else if line.contains("Profile[ETFTLoadingBundle::Match]") && phase.as_deref() != Some("InProgress") {
            phase = Some("GameStart".into());
        } else if line.contains("Entering LobbyState[ETFTLobbyState::Matchmaking]") || line.contains("\"phaseName\":\"CHAMPION_SELECT\"") {
            phase = Some("Matchmaking".into());
        } else if line.contains("Entering LobbyState[ETFTLobbyState::EndOfGame") || line.contains("[WB_EOG_Layout") {
            phase = Some("EndOfGame".into());
        } else if line.contains("Entering LobbyState[ETFTLobbyState::SoloMode]")
            || line.contains("Entering LobbyState[ETFTLobbyState::Party]")
            || line.contains("Loading 3d level[Lobby_")
        {
            phase = Some("Lobby".into());
        } else if line.contains("Entering LobbyState[ETFTLobbyState::Frontend]") || line.contains("GameModeName[Frontend") {
            phase = Some("Frontend".into());
        }
    }
    (phase, queue_id)
}

fn extract_latest_self_id(text: &str) -> Option<String> {
    let marker = "Player display name update received:";
    let mut latest = None;
    for line in text.lines() {
        if let Some(pos) = line.find(marker) {
            let candidate = line[pos + marker.len()..].trim();
            if !candidate.is_empty() { latest = Some(candidate.to_string()); }
        }
    }
    latest
}

fn decode_team_builder_line(outer_json: &str) -> Option<(Option<String>, Option<i64>, Vec<OpponentEntry>)> {
    let outer: Value = serde_json::from_str(outer_json).ok()?;
    let inner: Value = match outer.pointer("/payload/payload").and_then(|v| v.as_str()) {
        Some(raw) => serde_json::from_str(raw).ok()?,
        None => outer,
    };
    let team = inner.pointer("/championSelectState/cells/alliedTeam")?.as_array()?;
    let game_id = inner.get("gameId").and_then(|v| v.as_i64().map(|n| n.to_string()))
        .or_else(|| inner.get("contextId").and_then(|v| v.as_str()).map(|s| s.to_string()));
    let queue_id = inner.get("queueId").and_then(|v| v.as_i64());
    let entries = team.iter().filter_map(|m| {
        let gn = m.get("gameName").or_else(|| m.get("summonerName")).and_then(|v| v.as_str())?.trim();
        if gn.is_empty() { return None; }
        let tag = m.get("tagLine").and_then(|v| v.as_str()).unwrap_or("").trim();
        let riot_id = if tag.is_empty() { gn.to_string() } else { format!("{gn}#{tag}") };
        Some(OpponentEntry {
            game_name: gn.into(),
            tag_line: tag.into(),
            riot_id,
            puuid: m.get("puuid").and_then(|v| v.as_str()).unwrap_or("").into(),
            cell_id: m.get("cellId").and_then(|v| v.as_i64()).unwrap_or(0),
        })
    }).collect();
    Some((game_id, queue_id, entries))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn parses_tft_log_region_self_and_opponents() {
        let settings = STANDARD.encode(r#"{"default_region":"vn2"}"#);
        let inner = serde_json::json!({"gameId":99887766,"queueId":1100,"championSelectState":{"cells":{"alliedTeam":[{"gameName":"Me","tagLine":"VN2"},{"gameName":"Rival1","tagLine":"VN2"},{"gameName":"Rival2","tagLine":"KR1"}]}}});
        let outer = serde_json::json!({"payload":{"payload":inner.to_string()}});
        let parsed = parse_log_texts(&format!("-riotgamesapi-settings={settings}"), &format!("Player display name update received: Me#VN2\ntbdGameDtoV1 alliedTeam {outer}"));
        assert_eq!(parsed.region, "VN2");
        assert_eq!(parsed.opponents.len(), 2);

        let standalone_tail = format!(
            "RGIOPRms: payload '{{\"player\":{{\"platformId\":\"VN2\"}}}}'\n\
             TFT: [Standalone] ActiveQueueId=[1100]\n\
             TFT: [Standalone] Entering LobbyState[ETFTLobbyState::SoloMode]\n\
             RGIOPRms: resource 'teambuilder/v1/tbdGameDtoV1/tft' payload '{inner}'\n\
             TFT: [Client] Entering LobbyState[ETFTLobbyState::InGame]"
        );
        let st = parse_log_texts("", &standalone_tail);
        assert_eq!(st.region, "VN2");
        assert_eq!(st.phase.as_deref(), Some("InProgress"));
        assert_eq!(st.queue_id, Some(1100));
        assert_eq!(st.opponents.len(), 3);
    }
}
