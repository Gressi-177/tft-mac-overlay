use super::sqlite_db::{now_epoch_secs, SqliteDb};
use rusqlite::{params, Connection};
use serde_json::Value;

pub fn save_snapshot(db: &SqliteDb, snap: &Value) -> Result<(), String> {
    let ts = now_epoch_secs().to_string();
    let tft_set = snap.get("tftSet").and_then(|v| v.as_str()).unwrap_or("Set19");
    let synced_iso = snap.get("syncedAtISO").and_then(|v| v.as_str()).unwrap_or("");
    let total_matches = snap.get("totalMatches").and_then(|v| v.as_i64()).unwrap_or(0);

    db.with_conn(|conn| {
        let tx = conn.transaction().map_err(|e| e.to_string())?;
        tx.execute(
            "INSERT INTO meta_metadata (id, tft_set, synced_at_iso, total_matches, updated_at)
             VALUES (1, ?1, ?2, ?3, ?4)
             ON CONFLICT(id) DO UPDATE SET tft_set=excluded.tft_set, synced_at_iso=excluded.synced_at_iso, total_matches=excluded.total_matches, updated_at=excluded.updated_at",
            params![tft_set, synced_iso, total_matches, ts],
        ).map_err(|e| e.to_string())?;
        insert_units(&tx, snap.get("units"))?;
        insert_items(&tx, snap.get("items"))?;
        insert_augments(&tx, snap.get("augments"))?;
        insert_traits(&tx, snap.get("traits"))?;
        insert_comps(&tx, snap.get("comps"))?;
        tx.commit().map_err(|e| e.to_string())?;
        Ok(())
    })
}

fn insert_units(tx: &Connection, val: Option<&Value>) -> Result<(), String> {
    let Some(Value::Array(items)) = val else { return Ok(()); };
    tx.execute("DELETE FROM units", []).map_err(|e| e.to_string())?;
    let mut stmt = tx
        .prepare("INSERT INTO units (api_name, name_vi, name_en, cost, code, role, avg_placement, win_rate, top4_rate, pick_rate, games_count, payload_json) VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12)")
        .map_err(|e| e.to_string())?;
    for u in items {
        let api = s(u, "apiName");
        if api.is_empty() { continue; }
        stmt.execute(params![
            api, s2(u, "nameVI", "nameVi"), s2(u, "nameEN", "nameEn"), n_i(u, "cost"), s(u, "code"), s(u, "role"),
            n_f(u, "avgPlacement"), n_f(u, "winRate"), n_f(u, "top4Rate"), n_f(u, "pickRate"), n_i(u, "gamesCount"),
            serde_json::to_string(u).unwrap_or_default()
        ]).map_err(|e| e.to_string())?;
    }
    Ok(())
}

fn insert_items(tx: &Connection, val: Option<&Value>) -> Result<(), String> {
    let Some(Value::Array(items)) = val else { return Ok(()); };
    tx.execute("DELETE FROM items", []).map_err(|e| e.to_string())?;
    let mut stmt = tx.prepare("INSERT INTO items (api_name, name_vi, category, tier, avg_placement, payload_json) VALUES (?1,?2,?3,?4,?5,?6)").map_err(|e| e.to_string())?;
    for it in items {
        let api = s(it, "apiName");
        if api.is_empty() { continue; }
        stmt.execute(params![api, s2(it, "nameVI", "nameVi"), s(it, "category"), s(it, "tier"), n_f(it, "avgPlacement"), serde_json::to_string(it).unwrap_or_default()]).map_err(|e| e.to_string())?;
    }
    Ok(())
}

fn insert_augments(tx: &Connection, val: Option<&Value>) -> Result<(), String> {
    let Some(Value::Array(items)) = val else { return Ok(()); };
    tx.execute("DELETE FROM augments", []).map_err(|e| e.to_string())?;
    let mut stmt = tx.prepare("INSERT INTO augments (api_name, name_vi, tier, rarity, payload_json) VALUES (?1,?2,?3,?4,?5)").map_err(|e| e.to_string())?;
    for aug in items {
        let api = s(aug, "apiName");
        if api.is_empty() { continue; }
        stmt.execute(params![api, s2(aug, "nameVI", "nameVi"), s(aug, "tier"), s(aug, "rarity"), serde_json::to_string(aug).unwrap_or_default()]).map_err(|e| e.to_string())?;
    }
    Ok(())
}

fn insert_traits(tx: &Connection, val: Option<&Value>) -> Result<(), String> {
    let Some(Value::Array(items)) = val else { return Ok(()); };
    tx.execute("DELETE FROM traits", []).map_err(|e| e.to_string())?;
    let mut stmt = tx.prepare("INSERT INTO traits (api_name, name_vi, is_unique, payload_json) VALUES (?1,?2,?3,?4)").map_err(|e| e.to_string())?;
    for tr in items {
        let api = s(tr, "apiName");
        if api.is_empty() { continue; }
        let uniq = if tr.get("isUnique").and_then(|v| v.as_bool()).unwrap_or(false) { 1 } else { 0 };
        stmt.execute(params![api, s2(tr, "nameVI", "nameVi"), uniq, serde_json::to_string(tr).unwrap_or_default()]).map_err(|e| e.to_string())?;
    }
    Ok(())
}

fn insert_comps(tx: &Connection, val: Option<&Value>) -> Result<(), String> {
    let Some(Value::Array(items)) = val else { return Ok(()); };
    tx.execute("DELETE FROM meta_comps", []).map_err(|e| e.to_string())?;
    let mut stmt = tx
        .prepare("INSERT INTO meta_comps (id, title, tier, style, avg_placement, win_rate, top4_rate, pick_rate, sort_order, payload_json) VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10)")
        .map_err(|e| e.to_string())?;
    for (idx, c) in items.iter().enumerate() {
        let id = s(c, "id");
        if id.is_empty() { continue; }
        stmt.execute(params![id, s(c, "title"), s(c, "tier"), s(c, "style"), n_f(c, "avgPlacement"), n_f(c, "winRate"), n_f(c, "top4Rate"), n_f(c, "pickRate"), idx as i64, serde_json::to_string(c).unwrap_or_default()]).map_err(|e| e.to_string())?;
    }
    Ok(())
}

pub fn s<'a>(v: &'a Value, k: &str) -> &'a str { v.get(k).and_then(|x| x.as_str()).unwrap_or("") }
fn s2<'a>(v: &'a Value, k1: &str, k2: &str) -> &'a str {
    v.get(k1).or_else(|| v.get(k2)).and_then(|x| x.as_str()).unwrap_or("")
}
fn n_i(v: &Value, k: &str) -> i64 { v.get(k).and_then(|x| x.as_i64()).unwrap_or(0) }
fn n_f(v: &Value, k: &str) -> f64 { v.get(k).and_then(|x| x.as_f64()).unwrap_or(0.0) }
