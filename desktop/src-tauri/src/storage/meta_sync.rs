use super::snapshot_writer::save_snapshot;
use super::sqlite_db::SqliteDb;
use serde_json::Value;
use std::sync::Arc;
use std::time::Duration;

pub async fn sync_meta_once(db: &SqliteDb, server_url: &str) -> Result<bool, String> {
    let base = server_url.trim().trim_end_matches('/');
    if base.is_empty() {
        return Ok(false);
    }
    let url = format!("{base}/api/v1/meta/snapshot");
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(12))
        .build()
        .map_err(|e| e.to_string())?;
    let resp = client.get(&url).send().await.map_err(|e| e.to_string())?;
    if !resp.status().is_success() {
        return Ok(false);
    }
    let body: Value = resp.json().await.map_err(|e| e.to_string())?;
    let snap = body.get("snapshot").unwrap_or(&body);
    let has_comps = snap
        .get("comps")
        .and_then(|v| v.as_array())
        .map(|a| !a.is_empty())
        .unwrap_or(false);
    if !has_comps {
        return Ok(false);
    }
    save_snapshot(db, snap)?;
    Ok(true)
}

pub fn spawn_background_sync(db: Arc<SqliteDb>, server_url: String) {
    tauri::async_runtime::spawn(async move {
        let mut interval = tokio::time::interval(Duration::from_secs(2 * 60 * 60));
        loop {
            interval.tick().await;
            let _ = sync_meta_once(&db, &server_url).await;
        }
    });
}
