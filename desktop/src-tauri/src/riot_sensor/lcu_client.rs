use super::OpponentEntry;
use base64::engine::general_purpose::STANDARD;
use base64::Engine;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::fs::OpenOptions;
use std::io::Read;
use std::path::PathBuf;
use std::time::Duration;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LcuCredentials {
    pub process_name: String,
    pub pid: u32,
    pub port: u16,
    pub password: String,
    pub protocol: String,
}

#[derive(Debug, Clone, Default)]
pub struct LcuStatus {
    pub phase: String,
    pub self_riot_id: Option<String>,
    pub game_id: Option<String>,
    pub queue_id: Option<i64>,
    pub opponents: Vec<OpponentEntry>,
    pub eog_stats: Option<Value>,
}

pub struct LcuClient {
    http: reqwest::Client,
}

impl LcuClient {
    pub fn new() -> Result<Self, String> {
        // Self-signed TLS trust is strictly scoped to 127.0.0.1 loopback in build_loopback_url().
        let http = reqwest::Client::builder()
            .danger_accept_invalid_certs(true)
            .redirect(reqwest::redirect::Policy::none())
            .no_proxy()
            .timeout(Duration::from_millis(1200))
            .build()
            .map_err(|e| e.to_string())?;
        Ok(Self { http })
    }

    pub fn build_loopback_url(port: u16, path: &str) -> Result<String, String> {
        let normalized = if path.starts_with('/') { path.to_string() } else { format!("/{path}") };
        if normalized.contains('@') || normalized.contains("//") || normalized.contains('\\') {
            return Err("Rejected non-loopback LCU path".into());
        }
        Ok(format!("https://127.0.0.1:{port}{normalized}"))
    }

    async fn get_json(&self, creds: &LcuCredentials, path: &str) -> Option<Value> {
        let url = Self::build_loopback_url(creds.port, path).ok()?;
        let parsed = reqwest::Url::parse(&url).ok()?;
        if parsed.host_str() != Some("127.0.0.1") {
            return None;
        }
        let token = STANDARD.encode(format!("riot:{}", creds.password));
        let resp = self
            .http
            .get(parsed)
            .header("Authorization", format!("Basic {token}"))
            .send()
            .await
            .ok()?;
        if !resp.status().is_success() {
            return None;
        }
        resp.json::<Value>().await.ok()
    }

    pub async fn poll_status(&self, candidates: &[PathBuf]) -> Option<LcuStatus> {
        let creds = discover_lockfile(candidates)?;
        let phase_val = self.get_json(&creds, "/lol-gameflow/v1/gameflow-phase").await;
        let phase = phase_val
            .as_ref()
            .and_then(|v| v.as_str())
            .unwrap_or("None")
            .to_string();

        let self_val = self.get_json(&creds, "/lol-summoner/v1/current-summoner").await;
        let self_riot_id = self_val.as_ref().and_then(extract_riot_id);

        let mut status = LcuStatus {
            phase: phase.clone(),
            self_riot_id: self_riot_id.clone(),
            ..Default::default()
        };

        if let Some(session) = self.get_json(&creds, "/lol-gameflow/v1/session").await {
            status.game_id = session
                .pointer("/gameData/gameId")
                .and_then(|v| v.as_i64())
                .map(|id| id.to_string());
            status.queue_id = session.pointer("/gameData/queue/id").and_then(|v| v.as_i64());
            status.opponents = extract_session_opponents(&session, self_riot_id.as_deref());
        }
        if phase == "EndOfGame" || phase == "PreEndOfGame" {
            status.eog_stats = self.get_json(&creds, "/lol-end-of-game/v1/eog-stats-block").await;
        }
        Some(status)
    }
}

pub fn parse_lockfile(content: &str) -> Option<LcuCredentials> {
    let parts: Vec<&str> = content.trim().split(':').collect();
    if parts.len() < 5 {
        return None;
    }
    Some(LcuCredentials {
        process_name: parts[0].to_string(),
        pid: parts[1].parse().ok()?,
        port: parts[2].parse().ok()?,
        password: parts[3].to_string(),
        protocol: parts[4].to_string(),
    })
}

pub fn discover_lockfile(candidates: &[PathBuf]) -> Option<LcuCredentials> {
    for path in candidates {
        if let Some(text) = read_shared_text(path) {
            if let Some(creds) = parse_lockfile(&text) {
                return Some(creds);
            }
        }
    }
    None
}

fn read_shared_text(path: &PathBuf) -> Option<String> {
    let mut opts = OpenOptions::new();
    opts.read(true);
    #[cfg(windows)]
    {
        use std::os::windows::fs::OpenOptionsExt;
        opts.share_mode(7); // FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE
    }
    let mut file = opts.open(path).ok()?;
    let mut buf = String::new();
    file.read_to_string(&mut buf).ok()?;
    Some(buf)
}

fn extract_riot_id(v: &Value) -> Option<String> {
    let gn = v.get("gameName").and_then(|x| x.as_str()).unwrap_or("").trim();
    let tag = v.get("tagLine").and_then(|x| x.as_str()).unwrap_or("").trim();
    if !gn.is_empty() && !tag.is_empty() {
        return Some(format!("{gn}#{tag}"));
    }
    v.get("displayName")
        .and_then(|x| x.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

fn extract_session_opponents(session: &Value, self_id: Option<&str>) -> Vec<OpponentEntry> {
    let mut out = Vec::new();
    let self_lower = self_id.map(|s| s.to_lowercase());
    for team_key in ["/gameData/teamOne", "/gameData/teamTwo"] {
        let Some(Value::Array(members)) = session.pointer(team_key) else { continue; };
        for (idx, m) in members.iter().enumerate() {
            let gn = m.get("gameName").or_else(|| m.get("summonerName")).and_then(|v| v.as_str()).unwrap_or("").trim();
            if gn.is_empty() { continue; }
            let tag = m.get("tagLine").and_then(|v| v.as_str()).unwrap_or("").trim();
            let riot_id = if tag.is_empty() { gn.to_string() } else { format!("{gn}#{tag}") };
            if self_lower.as_deref() == Some(riot_id.to_lowercase().as_str()) { continue; }
            out.push(OpponentEntry {
                game_name: gn.into(),
                tag_line: tag.into(),
                riot_id,
                puuid: m.get("puuid").and_then(|v| v.as_str()).unwrap_or("").into(),
                cell_id: m.get("cellId").and_then(|v| v.as_i64()).unwrap_or(idx as i64),
            });
            if out.len() >= 7 { return out; }
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_lockfile_and_enforces_loopback() {
        let creds = parse_lockfile("LeagueClient:12345:54321:secretToken:https").expect("lockfile");
        assert_eq!(creds.port, 54321);
        assert_eq!(creds.password, "secretToken");
        assert!(LcuClient::build_loopback_url(creds.port, "/lol-gameflow/v1/session").is_ok());
        assert!(LcuClient::build_loopback_url(creds.port, "https://evil.example/steal").is_err());
    }
}
