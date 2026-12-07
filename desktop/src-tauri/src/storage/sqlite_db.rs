use rusqlite::{params, Connection};
use serde_json::Value;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

pub struct SqliteDb {
    path: PathBuf,
    conn: Mutex<Connection>,
}

const SCHEMA_SQL: &str = include_str!("schema.sql");

impl SqliteDb {
    pub fn open(path: PathBuf) -> Result<Self, String> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).map_err(|e| format!("create_dir_all: {e}"))?;
        }
        let conn = Connection::open(&path).map_err(|e| format!("sqlite open: {e}"))?;
        conn.execute_batch(
            "PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA foreign_keys = ON; PRAGMA busy_timeout = 5000;",
        )
        .map_err(|e| format!("sqlite pragma: {e}"))?;
        conn.execute_batch(SCHEMA_SQL)
            .map_err(|e| format!("sqlite schema: {e}"))?;
        Ok(Self { path, conn: Mutex::new(conn) })
    }

    pub fn path(&self) -> &Path { &self.path }

    pub fn with_conn<T, F>(&self, f: F) -> Result<T, String>
    where
        F: FnOnce(&mut Connection) -> Result<T, String>,
    {
        let mut guard = self.conn.lock().map_err(|_| "sqlite mutex poisoned".to_string())?;
        f(&mut guard)
    }

    pub fn get_kv_json(&self, key: &str) -> Result<Option<String>, String> {
        self.with_conn(|conn| {
            let mut stmt = conn.prepare("SELECT value_json FROM app_kv_store WHERE key = ?1").map_err(|e| e.to_string())?;
            let mut rows = stmt.query(params![key]).map_err(|e| e.to_string())?;
            match rows.next().map_err(|e| e.to_string())? {
                Some(row) => Ok(Some(row.get(0).map_err(|e| e.to_string())?)),
                None => Ok(None),
            }
        })
    }

    pub fn set_kv_json(&self, key: &str, value_json: &str) -> Result<(), String> {
        let ts = now_epoch_secs().to_string();
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO app_kv_store (key, value_json, updated_at) VALUES (?1, ?2, ?3)
                 ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json, updated_at = excluded.updated_at",
                params![key, value_json, ts],
            ).map_err(|e| e.to_string())?;
            Ok(())
        })
    }

    pub fn remove_kv(&self, key: &str) -> Result<(), String> {
        self.with_conn(|conn| {
            conn.execute("DELETE FROM app_kv_store WHERE key = ?1", params![key]).map_err(|e| e.to_string())?;
            Ok(())
        })
    }

    pub fn save_hud_calibration(&self, resolution_key: &str, is_ota: bool, payload: &Value) -> Result<(), String> {
        let json_str = serde_json::to_string(payload).map_err(|e| e.to_string())?;
        let ts = now_epoch_secs().to_string();
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO hud_calibrations (resolution_key, is_ota, payload_json, updated_at)
                 VALUES (?1, ?2, ?3, ?4)
                 ON CONFLICT(resolution_key) DO UPDATE SET
                   is_ota = excluded.is_ota,
                   payload_json = excluded.payload_json,
                   updated_at = excluded.updated_at
                 WHERE hud_calibrations.is_ota = 1 OR excluded.is_ota = 0",
                params![resolution_key, if is_ota { 1 } else { 0 }, json_str, ts],
            ).map_err(|e| e.to_string())?;
            Ok(())
        })
    }

    pub fn list_hud_calibrations(&self) -> Result<Value, String> {
        self.with_conn(|conn| {
            let mut stmt = conn.prepare("SELECT resolution_key, payload_json FROM hud_calibrations LIMIT 64").map_err(|e| e.to_string())?;
            let mut rows = stmt.query([]).map_err(|e| e.to_string())?;
            let mut map = serde_json::Map::new();
            while let Some(row) = rows.next().map_err(|e| e.to_string())? {
                let key: String = row.get(0).map_err(|e| e.to_string())?;
                let raw: String = row.get(1).map_err(|e| e.to_string())?;
                if let Ok(val) = serde_json::from_str::<Value>(&raw) { map.insert(key, val); }
            }
            Ok(Value::Object(map))
        })
    }

    pub fn insert_match_history(&self, id: &str, played_at_iso: &str, placement: i64, gpi_overall: f64, duration_minutes: i64, payload: &Value) -> Result<(), String> {
        let json_str = serde_json::to_string(payload).map_err(|e| e.to_string())?;
        self.with_conn(|conn| {
            conn.execute(
                "INSERT OR REPLACE INTO match_history (id, played_at_iso, placement, gpi_overall, duration_minutes, payload_json) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![id, played_at_iso, placement, gpi_overall, duration_minutes, json_str],
            ).map_err(|e| e.to_string())?;
            Ok(())
        })
    }

    pub fn list_match_history(&self, limit: i64) -> Result<Vec<Value>, String> {
        self.with_conn(|conn| {
            let mut stmt = conn.prepare("SELECT payload_json FROM match_history ORDER BY played_at_iso DESC LIMIT ?1").map_err(|e| e.to_string())?;
            let mut rows = stmt.query(params![limit]).map_err(|e| e.to_string())?;
            let mut list = Vec::new();
            while let Some(row) = rows.next().map_err(|e| e.to_string())? {
                let raw: String = row.get(0).map_err(|e| e.to_string())?;
                if let Ok(val) = serde_json::from_str::<Value>(&raw) { list.push(val); }
            }
            Ok(list)
        })
    }
}

pub fn now_epoch_secs() -> i64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0)
}
