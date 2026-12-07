import { DatabaseSync } from 'node:sqlite';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
export const WEB_ROOT = path.resolve(__dirname, '..');
export const REPO_ROOT = path.resolve(WEB_ROOT, '..');

const DEFAULT_OTA_LAYOUTS = {
  '2560x1440_ui100': {
    resolutionKey: '2560x1440_ui100',
    uiScale: 1.0,
    safeZoneInsetRatio: 0.0,
    shopOffsetX: 0.0,
    shopOffsetY: 0.0,
    shopWidthScale: 1.0,
    buttonOffsetX: 0.0,
    buttonOffsetY: 0.0,
    augmentOffsetY: 0.0
  },
  '1920x1080_ui100': {
    resolutionKey: '1920x1080_ui100',
    uiScale: 1.0,
    safeZoneInsetRatio: 0.0,
    shopOffsetX: 0.0,
    shopOffsetY: 0.0,
    shopWidthScale: 1.0,
    buttonOffsetX: 0.0,
    buttonOffsetY: 0.0,
    augmentOffsetY: 0.0
  }
};

export function resolveDatabasePath() {
  const explicit = process.env.VERIFY_DATABASE_URL || process.env.DATABASE_PATH;
  if (explicit && explicit.startsWith('file:')) {
    return explicit.slice(5);
  }
  return explicit || path.join(WEB_ROOT, 'data', 'tft_cloud.sqlite');
}

export function openDatabase(dbPath = resolveDatabasePath()) {
  if (dbPath !== ':memory:') {
    fs.mkdirSync(path.dirname(dbPath), { recursive: true });
  }
  const db = new DatabaseSync(dbPath);
  db.exec('PRAGMA journal_mode = WAL;');
  db.exec('PRAGMA foreign_keys = ON;');

  db.exec(`
    CREATE TABLE IF NOT EXISTS users (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      email TEXT NOT NULL UNIQUE,
      display_name TEXT NOT NULL,
      password_hash TEXT NOT NULL,
      role TEXT NOT NULL DEFAULT 'user',
      created_at TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS sessions (
      token_hash TEXT PRIMARY KEY,
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      expires_at TEXT NOT NULL,
      created_at TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS orders (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      order_code TEXT NOT NULL UNIQUE,
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      plan_id TEXT NOT NULL,
      amount_vnd INTEGER NOT NULL,
      amount_usd REAL NOT NULL,
      payment_method TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'pending',
      paid_at TEXT,
      created_at TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS licenses (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      license_key TEXT NOT NULL UNIQUE,
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      order_id INTEGER REFERENCES orders(id) ON DELETE SET NULL,
      plan_id TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'active',
      max_devices INTEGER NOT NULL DEFAULT 2,
      expires_at TEXT,
      created_at TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS device_activations (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      license_id INTEGER NOT NULL REFERENCES licenses(id) ON DELETE CASCADE,
      hardware_id TEXT NOT NULL,
      device_name TEXT NOT NULL,
      os_platform TEXT NOT NULL DEFAULT 'macos',
      os_version TEXT NOT NULL DEFAULT '',
      macos_version TEXT NOT NULL DEFAULT '',
      app_version TEXT NOT NULL DEFAULT '2.0.0',
      last_seen_at TEXT NOT NULL,
      created_at TEXT NOT NULL,
      UNIQUE(license_id, hardware_id)
    );

    CREATE TABLE IF NOT EXISTS download_events (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      version TEXT NOT NULL,
      platform TEXT NOT NULL DEFAULT 'macos-arm64',
      ip_hash TEXT NOT NULL,
      created_at TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS ota_configs (
      key TEXT PRIMARY KEY,
      payload_json TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS meta_seed_state (
      key TEXT PRIMARY KEY,
      content_hash TEXT NOT NULL,
      tft_set TEXT NOT NULL,
      synced_at_iso TEXT NOT NULL,
      total_matches INTEGER NOT NULL,
      updated_at TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS curated_playbooks (
      id TEXT PRIMARY KEY,
      linked_comp_id TEXT,
      title TEXT NOT NULL,
      playstyle TEXT NOT NULL,
      tier TEXT NOT NULL,
      sort_order INTEGER NOT NULL,
      payload_json TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_curated_pb_sort ON curated_playbooks(sort_order);

    CREATE TABLE IF NOT EXISTS meta_comps_cache (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      tier TEXT NOT NULL,
      style TEXT NOT NULL,
      avg_placement REAL NOT NULL,
      win_rate REAL NOT NULL,
      top4_rate REAL NOT NULL,
      pick_rate REAL NOT NULL,
      is_curated INTEGER NOT NULL DEFAULT 0,
      sort_order INTEGER NOT NULL,
      payload_json TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_meta_comps_sort ON meta_comps_cache(sort_order, avg_placement);

    CREATE TABLE IF NOT EXISTS meta_units_cache (
      api_name TEXT PRIMARY KEY,
      name_vi TEXT NOT NULL,
      cost INTEGER NOT NULL,
      avg_placement REAL NOT NULL,
      payload_json TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_meta_units_cost ON meta_units_cache(cost, avg_placement);

    CREATE TABLE IF NOT EXISTS meta_items_cache (
      api_name TEXT PRIMARY KEY,
      name_vi TEXT NOT NULL,
      category TEXT NOT NULL,
      avg_placement REAL NOT NULL,
      payload_json TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS meta_augments_cache (
      api_name TEXT PRIMARY KEY,
      name_vi TEXT NOT NULL,
      tier TEXT NOT NULL,
      rarity TEXT NOT NULL,
      payload_json TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS user_saved_comps (
      id TEXT PRIMARY KEY,
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      title TEXT NOT NULL,
      playstyle TEXT NOT NULL DEFAULT 'Fast 8',
      team_code TEXT NOT NULL DEFAULT '',
      payload_json TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_user_saved_comps_user ON user_saved_comps(user_id, updated_at DESC);

    CREATE TABLE IF NOT EXISTS gpi_reports (
      id TEXT PRIMARY KEY,
      player_name TEXT NOT NULL,
      payload_json TEXT NOT NULL,
      created_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_gpi_reports_created ON gpi_reports(created_at DESC);

    CREATE TABLE IF NOT EXISTS player_profiles_cache (
      cache_key TEXT PRIMARY KEY,
      region TEXT NOT NULL,
      game_name TEXT NOT NULL,
      tag_line TEXT NOT NULL,
      puuid TEXT,
      tier TEXT,
      rank_div TEXT,
      lp INTEGER NOT NULL DEFAULT 0,
      avg_place REAL NOT NULL DEFAULT 4.5,
      top4_rate REAL NOT NULL DEFAULT 50,
      win_rate REAL NOT NULL DEFAULT 12.5,
      games INTEGER NOT NULL DEFAULT 0,
      source TEXT NOT NULL,
      payload_json TEXT NOT NULL,
      fetched_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_player_cache_region_lp ON player_profiles_cache(region, lp DESC);

    CREATE TABLE IF NOT EXISTS leaderboards_cache (
      region TEXT PRIMARY KEY,
      source TEXT NOT NULL,
      payload_json TEXT NOT NULL,
      fetched_at TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS match_details_cache (
      match_id TEXT PRIMARY KEY,
      region TEXT NOT NULL,
      payload_json TEXT NOT NULL,
      fetched_at TEXT NOT NULL
    );
  `);

  db.liveSnapshotPath = dbPath !== ':memory:'
    ? path.join(path.dirname(dbPath), 'live_snapshot_cache.json')
    : null;

  const deviceCols = new Set(db.prepare('PRAGMA table_info(device_activations)').all().map((c) => c.name));
  if (!deviceCols.has('os_platform') || !deviceCols.has('os_version')) {
    db.exec('BEGIN IMMEDIATE;');
    try {
      if (!deviceCols.has('os_platform')) {
        db.exec("ALTER TABLE device_activations ADD COLUMN os_platform TEXT NOT NULL DEFAULT 'macos';");
      }
      if (!deviceCols.has('os_version')) {
        db.exec("ALTER TABLE device_activations ADD COLUMN os_version TEXT NOT NULL DEFAULT '';");
        db.exec("UPDATE device_activations SET os_version = macos_version WHERE os_version = '' AND macos_version != '';");
      }
      db.exec('COMMIT;');
    } catch (err) {
      db.exec('ROLLBACK;');
      throw err;
    }
  }

  const existingOta = db.prepare('SELECT key FROM ota_configs WHERE key = ?').get('hud_layouts_v2');
  if (!existingOta) {
    db.prepare('INSERT INTO ota_configs (key, payload_json, updated_at) VALUES (?, ?, ?)').run(
      'hud_layouts_v2',
      JSON.stringify(DEFAULT_OTA_LAYOUTS, null, 2),
      new Date().toISOString()
    );
  }

  return db;
}
