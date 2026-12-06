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
  `);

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
