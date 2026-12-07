use crate::app_state::AppState;
use crate::platform::current_platform;
use crate::storage::playbook_repo;
use base64::engine::general_purpose::{STANDARD, URL_SAFE, URL_SAFE_NO_PAD};
use base64::Engine;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use tauri::{AppHandle, Emitter, Manager};

const MAX_IMPORT_CHARS: usize = 16_384;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DeepLinkAction {
    pub action: String,
    pub comp_id: Option<String>,
    pub title: Option<String>,
    pub team_code: Option<String>,
    pub playbook: Option<Value>,
}

pub fn parse_deep_link_url(raw_url: &str) -> Result<DeepLinkAction, String> {
    let trimmed = raw_url.trim();
    let rest = trimmed
        .strip_prefix("tftoverlay://")
        .or_else(|| trimmed.strip_prefix("TFTOVERLAY://"))
        .ok_or_else(|| "Unsupported scheme".to_string())?;
    let (host_part, query_part) = rest.split_once('?').unwrap_or((rest, ""));
    let action = host_part.trim_end_matches('/').to_lowercase();
    let params = parse_query(query_part);

    if action == "pin" {
        let comp_id = params.get("comp").cloned().filter(|s| !s.is_empty());
        let team_code = params.get("teamCode").cloned().filter(|s| !s.is_empty());
        let title = params.get("title").cloned().filter(|s| !s.is_empty());
        if comp_id.is_none() && team_code.is_none() {
            return Err("Missing comp or teamCode parameter".into());
        }
        return Ok(DeepLinkAction {
            action: "pin".into(),
            comp_id,
            title,
            team_code,
            playbook: None,
        });
    }

    if action == "import" {
        let payload = params
            .get("payload")
            .ok_or_else(|| "Missing payload parameter".to_string())?;
        if payload.len() > MAX_IMPORT_CHARS {
            return Err("Import payload exceeds 16384 character limit".into());
        }
        let json_bytes = decode_base64_flexible(payload)?;
        let val: Value = serde_json::from_slice(&json_bytes)
            .map_err(|e| format!("Invalid payload JSON: {e}"))?;
        if !val.is_object() {
            return Err("Imported playbook payload must be a JSON object".into());
        }
        let title = val
            .get("title")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string());
        let team_code = val
            .get("teamCode")
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty())
            .map(|s| s.to_string());
        let comp_id = val
            .get("linkedCompId")
            .or_else(|| val.get("id"))
            .and_then(|v| v.as_str())
            .map(|s| s.to_string());
        return Ok(DeepLinkAction {
            action: "import".into(),
            comp_id,
            title,
            team_code,
            playbook: Some(val),
        });
    }

    Err(format!("Unsupported deep-link host: {action}"))
}

pub fn handle_deep_link_url(app: &AppHandle, raw_url: &str) -> Result<DeepLinkAction, String> {
    let parsed = parse_deep_link_url(raw_url)?;
    let state = app.state::<AppState>();

    if let Some(pb) = parsed.playbook.as_ref() {
        let _ = playbook_repo::upsert_user_playbook(&state.db, pb);
    }
    if let Some(code) = parsed.team_code.as_deref() {
        let _ = current_platform().copy_clipboard_text(code);
    }
    if let Ok(mut guard) = state.pinned_comp_id.lock() {
        if let Some(id) = parsed.comp_id.clone() {
            *guard = Some(id);
        }
    }

    if let Some(dock) = app.get_webview_window("top-dock") {
        let _ = dock.show();
    }
    let _ = app.emit("deep-link-received", &parsed);
    Ok(parsed)
}

fn decode_base64_flexible(input: &str) -> Result<Vec<u8>, String> {
    URL_SAFE_NO_PAD
        .decode(input)
        .or_else(|_| URL_SAFE.decode(input))
        .or_else(|_| STANDARD.decode(input))
        .map_err(|e| format!("Invalid base64 payload: {e}"))
}

fn parse_query(query: &str) -> std::collections::HashMap<String, String> {
    let mut map = std::collections::HashMap::new();
    for pair in query.split('&') {
        if pair.is_empty() {
            continue;
        }
        let (k, v) = pair.split_once('=').unwrap_or((pair, ""));
        map.insert(percent_decode(k), percent_decode(v));
    }
    map
}

fn percent_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'+' {
            out.push(b' ');
            i += 1;
        } else if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex_str) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(val) = u8::from_str_radix(hex_str, 16) {
                    out.push(val);
                    i += 3;
                    continue;
                }
            }
            out.push(bytes[i]);
            i += 1;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_pin_and_import_deep_links() {
        let pin = parse_deep_link_url(
            "tftoverlay://pin?comp=bilgewater_flex&teamCode=023003TFTSet19&title=Bilge%20Flex",
        )
        .expect("pin");
        assert_eq!(pin.comp_id.as_deref(), Some("bilgewater_flex"));
        assert_eq!(pin.team_code.as_deref(), Some("023003TFTSet19"));
        assert_eq!(pin.title.as_deref(), Some("Bilge Flex"));

        let b64 = URL_SAFE_NO_PAD.encode(r#"{"id":"pb1","title":"Test","teamCode":"0211TFTSet19"}"#);
        let imp = parse_deep_link_url(&format!("tftoverlay://import?payload={b64}")).expect("import");
        assert_eq!(imp.action, "import");
        assert_eq!(imp.team_code.as_deref(), Some("0211TFTSet19"));
    }
}
