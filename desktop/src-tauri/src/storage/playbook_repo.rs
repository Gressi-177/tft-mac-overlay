use super::snapshot_writer::{s, save_snapshot};
use super::sqlite_db::{now_epoch_secs, SqliteDb};
use rusqlite::{params, Connection};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BootstrapBundle {
    pub snapshot: Value,
    pub curated_playbooks: Vec<Value>,
    pub user_playbooks: Vec<Value>,
    pub extras: Value,
    pub academy: Value,
    pub calibrations: Value,
    pub match_history: Vec<Value>,
}

pub fn hydrate_from_seed_dir(db: &SqliteDb, seeds_dir: &Path) -> Result<(), String> {
    let seeded: i64 = db.with_conn(|c| c.query_row("SELECT COUNT(*) FROM meta_metadata", [], |r| r.get(0)).map_err(|e| e.to_string()))?;
    if seeded == 0 {
        let snap_path = seeds_dir.join("seed_snapshot.json");
        if snap_path.exists() {
            let raw = fs::read_to_string(&snap_path).map_err(|e| e.to_string())?;
            let snap: Value = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
            save_snapshot(db, &snap)?;
        }
    }
    let curated_path = seeds_dir.join("curated_playbooks.json");
    if curated_path.exists() {
        let raw = fs::read_to_string(&curated_path).map_err(|e| e.to_string())?;
        if let Ok(Value::Array(items)) = serde_json::from_str::<Value>(&raw) {
            upsert_curated_and_seed_user(db, &items)?;
        }
    }
    Ok(())
}

pub fn upsert_curated_and_seed_user(db: &SqliteDb, items: &[Value]) -> Result<(), String> {
    let ts = now_epoch_secs().to_string();
    db.with_conn(|conn| {
        let tx = conn.transaction().map_err(|e| e.to_string())?;
        for (idx, item) in items.iter().enumerate() {
            let id = s(item, "id");
            if id.is_empty() { continue; }
            let json_str = serde_json::to_string(item).unwrap_or_default();
            tx.execute(
                "INSERT INTO curated_playbooks (id, linked_comp_id, title, playstyle, tier, sort_order, payload_json, updated_at)
                 VALUES (?1,?2,?3,?4,?5,?6,?7,?8)
                 ON CONFLICT(id) DO UPDATE SET linked_comp_id=excluded.linked_comp_id, title=excluded.title, playstyle=excluded.playstyle, tier=excluded.tier, sort_order=excluded.sort_order, payload_json=excluded.payload_json, updated_at=excluded.updated_at",
                params![id, item.get("linkedCompId").and_then(|v| v.as_str()), s(item, "title"), s(item, "playstyle"), s(item, "tier"), idx as i64, json_str, ts],
            ).map_err(|e| e.to_string())?;
            tx.execute(
                "INSERT INTO user_playbooks (id, linked_comp_id, title, playstyle, is_curated_seed, is_user_modified, sort_order, payload_json, updated_at)
                 VALUES (?1,?2,?3,?4,1,0,?5,?6,?7)
                 ON CONFLICT(id) DO UPDATE SET linked_comp_id=excluded.linked_comp_id, title=excluded.title, playstyle=excluded.playstyle, sort_order=excluded.sort_order, payload_json=excluded.payload_json, updated_at=excluded.updated_at WHERE user_playbooks.is_user_modified = 0",
                params![id, item.get("linkedCompId").and_then(|v| v.as_str()), s(item, "title"), s(item, "playstyle"), idx as i64, json_str, ts],
            ).map_err(|e| e.to_string())?;
        }
        tx.commit().map_err(|e| e.to_string())?;
        Ok(())
    })
}

pub fn upsert_user_playbook(db: &SqliteDb, pb: &Value) -> Result<(), String> {
    let id = s(pb, "id");
    if id.is_empty() { return Err("Playbook id required".into()); }
    let ts = now_epoch_secs().to_string();
    let json_str = serde_json::to_string(pb).map_err(|e| e.to_string())?;
    db.with_conn(|conn| {
        conn.execute(
            "INSERT INTO user_playbooks (id, linked_comp_id, title, playstyle, is_curated_seed, is_user_modified, sort_order, payload_json, updated_at)
             VALUES (?1,?2,?3,?4,0,1,0,?5,?6)
             ON CONFLICT(id) DO UPDATE SET linked_comp_id=excluded.linked_comp_id, title=excluded.title, playstyle=excluded.playstyle, is_user_modified=1, payload_json=excluded.payload_json, updated_at=excluded.updated_at",
            params![id, pb.get("linkedCompId").and_then(|v| v.as_str()), s(pb, "title"), s(pb, "playstyle"), json_str, ts],
        ).map_err(|e| e.to_string())?;
        Ok(())
    })
}

pub fn delete_user_playbook(db: &SqliteDb, id: &str) -> Result<(), String> {
    db.with_conn(|conn| { conn.execute("DELETE FROM user_playbooks WHERE id = ?1", params![id]).map_err(|e| e.to_string())?; Ok(()) })
}

pub fn load_bootstrap_bundle(db: &SqliteDb, seeds_dir: &Path) -> Result<BootstrapBundle, String> {
    let snapshot = db.with_conn(|c| {
        let (tft_set, synced_iso, total_matches): (String, String, i64) = c
            .query_row("SELECT tft_set, synced_at_iso, total_matches FROM meta_metadata WHERE id = 1", [], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
            .unwrap_or_else(|_| ("Set19".into(), String::new(), 0));
        Ok(serde_json::json!({
            "tftSet": tft_set,
            "syncedAtISO": synced_iso,
            "totalMatches": total_matches,
            "units": query_payloads(c, "SELECT payload_json FROM units ORDER BY cost, avg_placement")?,
            "items": query_payloads(c, "SELECT payload_json FROM items")?,
            "augments": query_payloads(c, "SELECT payload_json FROM augments")?,
            "traits": query_payloads(c, "SELECT payload_json FROM traits")?,
            "comps": query_payloads(c, "SELECT payload_json FROM meta_comps ORDER BY sort_order, avg_placement")?
        }))
    })?;
    Ok(BootstrapBundle {
        snapshot,
        curated_playbooks: db.with_conn(|c| query_payloads(c, "SELECT payload_json FROM curated_playbooks ORDER BY sort_order LIMIT 200"))?,
        user_playbooks: db.with_conn(|c| query_payloads(c, "SELECT payload_json FROM user_playbooks ORDER BY sort_order, updated_at DESC LIMIT 500"))?,
        extras: read_json_or_empty(&seeds_dir.join("set19_extras.json")),
        academy: read_json_or_empty(&seeds_dir.join("tftacademy_seed.json")),
        calibrations: db.list_hud_calibrations()?,
        match_history: db.list_match_history(50)?,
    })
}

pub fn resolve_seeds_dir(resource_dir: Option<PathBuf>) -> PathBuf {
    if let Some(dir) = resource_dir {
        let bundled = dir.join("seeds");
        if bundled.exists() { return bundled; }
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(exe_seeds) = exe.parent().map(|d| d.join("seeds")) {
            if exe_seeds.exists() { return exe_seeds; }
        }
        if let Some(mac_res) = exe.parent().and_then(|d| d.parent()).map(|c| c.join("Resources").join("seeds")) {
            if mac_res.exists() { return mac_res; }
        }
    }
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("resources").join("seeds")
}

fn query_payloads(conn: &Connection, sql: &str) -> Result<Vec<Value>, String> {
    let mut stmt = conn.prepare(sql).map_err(|e| e.to_string())?;
    let mut rows = stmt.query([]).map_err(|e| e.to_string())?;
    let mut out = Vec::new();
    while let Some(row) = rows.next().map_err(|e| e.to_string())? {
        let raw: String = row.get(0).map_err(|e| e.to_string())?;
        if let Ok(v) = serde_json::from_str::<Value>(&raw) { out.push(v); }
    }
    Ok(out)
}

fn read_json_or_empty(path: &Path) -> Value {
    fs::read_to_string(path).ok().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_else(|| serde_json::json!({}))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn hydrates_bundled_seeds_into_sqlite_wal() {
        let db_path = std::env::temp_dir().join("tft_overlay_seed_test.sqlite");
        let _ = fs::remove_file(&db_path);
        let db = SqliteDb::open(db_path.clone()).expect("open sqlite");
        let seeds = resolve_seeds_dir(None);
        hydrate_from_seed_dir(&db, &seeds).expect("hydrate seeds");
        let bundle = load_bootstrap_bundle(&db, &seeds).expect("bootstrap");
        assert!(!bundle.snapshot["comps"].as_array().unwrap().is_empty());
        assert!(!bundle.curated_playbooks.is_empty());
        drop(db);
        let _ = fs::remove_file(&db_path);
    }
}
