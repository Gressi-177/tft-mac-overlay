CREATE TABLE IF NOT EXISTS meta_metadata (
    id INTEGER PRIMARY KEY CHECK(id = 1),
    tft_set TEXT NOT NULL,
    synced_at_iso TEXT NOT NULL,
    total_matches INTEGER NOT NULL,
    updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS units (
    api_name TEXT PRIMARY KEY,
    name_vi TEXT NOT NULL,
    name_en TEXT NOT NULL,
    cost INTEGER NOT NULL,
    code TEXT NOT NULL,
    role TEXT NOT NULL,
    avg_placement REAL NOT NULL,
    win_rate REAL NOT NULL,
    top4_rate REAL NOT NULL,
    pick_rate REAL NOT NULL,
    games_count INTEGER NOT NULL,
    payload_json TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_units_cost ON units(cost, avg_placement);
CREATE TABLE IF NOT EXISTS items (
    api_name TEXT PRIMARY KEY,
    name_vi TEXT NOT NULL,
    category TEXT NOT NULL,
    tier TEXT NOT NULL,
    avg_placement REAL NOT NULL,
    payload_json TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS augments (
    api_name TEXT PRIMARY KEY,
    name_vi TEXT NOT NULL,
    tier TEXT NOT NULL,
    rarity TEXT NOT NULL,
    payload_json TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_augments_tier ON augments(tier);
CREATE TABLE IF NOT EXISTS traits (
    api_name TEXT PRIMARY KEY,
    name_vi TEXT NOT NULL,
    is_unique INTEGER NOT NULL,
    payload_json TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS meta_comps (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    tier TEXT NOT NULL,
    style TEXT NOT NULL,
    avg_placement REAL NOT NULL,
    win_rate REAL NOT NULL,
    top4_rate REAL NOT NULL,
    pick_rate REAL NOT NULL,
    sort_order INTEGER NOT NULL,
    payload_json TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_comps_sort ON meta_comps(sort_order, avg_placement);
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
CREATE INDEX IF NOT EXISTS idx_curated_sort ON curated_playbooks(sort_order);
CREATE TABLE IF NOT EXISTS user_playbooks (
    id TEXT PRIMARY KEY,
    linked_comp_id TEXT,
    title TEXT NOT NULL,
    playstyle TEXT NOT NULL,
    is_curated_seed INTEGER NOT NULL DEFAULT 0,
    is_user_modified INTEGER NOT NULL DEFAULT 0,
    sort_order INTEGER NOT NULL DEFAULT 0,
    payload_json TEXT NOT NULL,
    updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_user_pb_sort ON user_playbooks(sort_order, updated_at DESC);
CREATE TABLE IF NOT EXISTS match_history (
    id TEXT PRIMARY KEY,
    played_at_iso TEXT NOT NULL,
    placement INTEGER NOT NULL,
    gpi_overall REAL NOT NULL,
    duration_minutes INTEGER NOT NULL,
    payload_json TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_match_played ON match_history(played_at_iso DESC);
CREATE TABLE IF NOT EXISTS hud_calibrations (
    resolution_key TEXT PRIMARY KEY,
    is_ota INTEGER NOT NULL DEFAULT 0,
    payload_json TEXT NOT NULL,
    updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS app_kv_store (
    key TEXT PRIMARY KEY,
    value_json TEXT NOT NULL,
    updated_at TEXT NOT NULL
);
PRAGMA user_version = 1;
