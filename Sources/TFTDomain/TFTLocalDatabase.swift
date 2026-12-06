import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Authoritative local SQLite database (`WAL` mode) for TFTOverlay macOS.
/// Consolidates MetaTFT seasonal data, offline Challenger curated playbooks, user playbooks,
/// post-game GPI forensics, HUD calibrations, licensing state, and daily Pro trial quota into
/// a single ACID store at `~/Library/Application Support/TFTOverlay/tft_local.sqlite`.
public final class TFTLocalDatabase: @unchecked Sendable {
    public static let shared: TFTLocalDatabase = {
        let dir = MetaDatabase.appSupportDirectory
        return TFTLocalDatabase(
            url: dir.appendingPathComponent("tft_local.sqlite"),
            legacyDirectory: dir
        )
    }()

    public let databaseURL: URL
    private let lock = NSLock()
    private var db: OpaquePointer?
    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()
    private let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()
    private let legacyDecoder = JSONDecoder()

    public init(url: URL, legacyDirectory: URL? = nil) {
        self.databaseURL = url
        let parentDir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK {
            self.db = handle
            lock.lock()
            defer { lock.unlock() }
            try? execLocked("PRAGMA journal_mode = WAL;")
            try? execLocked("PRAGMA synchronous = NORMAL;")
            try? execLocked("PRAGMA foreign_keys = ON;")
            try? execLocked("PRAGMA busy_timeout = 5000;")
            try? createSchemaLocked()
            bootstrapLocked(legacyDir: legacyDirectory ?? parentDir)
        } else {
            if let handle { sqlite3_close_v2(handle) }
            self.db = nil
        }
    }

    deinit {
        lock.lock()
        if let db {
            sqlite3_close_v2(db)
            self.db = nil
        }
        lock.unlock()
    }

    // MARK: - Schema & One-Time Legacy Migration

    private func createSchemaLocked() throws {
        try execLocked("""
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
        """)
    }

    private func bootstrapLocked(legacyDir: URL) {
        // 1. Seed or migrate MetaSnapshot
        if scalarIntLocked("SELECT COUNT(*) FROM meta_metadata;") == 0 {
            let legacyMetaURL = legacyDir.appendingPathComponent("meta_cache.json")
            var initialSnapshot: MetaSnapshot? = nil
            if FileManager.default.fileExists(atPath: legacyMetaURL.path),
               let data = try? Data(contentsOf: legacyMetaURL),
               let cached = decodeFlex(MetaSnapshot.self, from: data),
               !cached.units.isEmpty,
               !(cached.comps.first?.steps.isEmpty ?? true) {
                initialSnapshot = cached
            }
            if initialSnapshot == nil {
                initialSnapshot = loadBundledSeedSnapshot()
            }
            if let snap = initialSnapshot {
                try? saveSnapshotLocked(snap)
            }
        }

        // 2. Sync bundled curated playbooks (never overwritten by MetaTFT live sync)
        let curatedList = Self.loadBundledCuratedPlaybooks()
        if !curatedList.isEmpty {
            try? upsertCuratedPlaybooksLocked(curatedList)
        }

        // 3. Seed or migrate user_playbooks
        migrateAndSyncUserPlaybooksLocked(legacyDir: legacyDir, curatedList: curatedList)

        // 4. Migrate legacy match history
        if scalarIntLocked("SELECT COUNT(*) FROM match_history;") == 0 {
            let legacyHistory = legacyDir.appendingPathComponent("match_history_v2.json")
            if let data = try? Data(contentsOf: legacyHistory),
               let reports = decodeFlex([PostGameReport].self, from: data),
               !reports.isEmpty {
                try? saveMatchHistoryLocked(reports)
            }
        }

        // 5. Migrate legacy HUD calibrations (user calibration + OTA layouts)
        if scalarIntLocked("SELECT COUNT(*) FROM hud_calibrations;") == 0 {
            let otaURL = legacyDir.appendingPathComponent("hud_layouts_ota.json")
            if let data = try? Data(contentsOf: otaURL),
               let otaMap = decodeFlex([String: HUDCalibrationProfile].self, from: data) {
                for (_, prof) in otaMap {
                    try? saveHUDCalibrationLocked(prof, isOTA: true)
                }
            }
            let calURL = legacyDir.appendingPathComponent("hud_calibration.json")
            if let data = try? Data(contentsOf: calURL),
               let calMap = decodeFlex([String: HUDCalibrationProfile].self, from: data) {
                for (_, prof) in calMap {
                    try? saveHUDCalibrationLocked(prof, isOTA: false)
                }
            }
        }

        // 6. Migrate License & Pro Trial Quota into app_kv_store
        if loadKVStringLocked(forKey: "license_status") == nil {
            let licURL = legacyDir.appendingPathComponent("license_v2.json")
            if let data = try? Data(contentsOf: licURL),
               let lic = decodeFlex(LicenseStatus.self, from: data),
               lic.isValid {
                try? saveKVStringLocked(encodeToString(lic) ?? "", forKey: "license_status")
            }
        }
        if loadKVStringLocked(forKey: "pro_trial_quota") == nil {
            let quotaURL = legacyDir.appendingPathComponent("pro_trial_quota_v3.json")
            if let data = try? Data(contentsOf: quotaURL),
               let quota = decodeFlex(DailyProTrialState.self, from: data),
               let str = encodeToString(quota) {
                try? saveKVStringLocked(str, forKey: "pro_trial_quota")
            }
        }
    }

    private func migrateAndSyncUserPlaybooksLocked(legacyDir: URL, curatedList: [UserPlaybook]) {
        let existingCount = scalarIntLocked("SELECT COUNT(*) FROM user_playbooks;")
        let deletedCurated = Set(loadKVDecodableLocked([String].self, forKey: "deleted_curated_ids") ?? [])

        if existingCount == 0 {
            let legacyPBURL = legacyDir.appendingPathComponent("user_playbooks_v5.json")
            var customList: [UserPlaybook] = []
            if let data = try? Data(contentsOf: legacyPBURL),
               let parsed = decodeFlex([UserPlaybook].self, from: data) {
                let curatedIds = Set(curatedList.map(\.id))
                customList = parsed.filter { !curatedIds.contains($0.id) }
            }

            try? inTransactionLocked {
                for (idx, pb) in curatedList.enumerated() where !deletedCurated.contains(pb.id) {
                    try upsertUserPlaybookRowLocked(
                        pb,
                        isCuratedSeed: true,
                        isUserModified: false,
                        sortOrder: idx
                    )
                }
                for (cIdx, pb) in customList.enumerated() {
                    try upsertUserPlaybookRowLocked(
                        pb,
                        isCuratedSeed: false,
                        isUserModified: true,
                        sortOrder: curatedList.count + cIdx
                    )
                }
            }
            return
        }

        // Refresh unmodified curated playbooks & insert newly released curated ones
        try? inTransactionLocked {
            for (idx, pb) in curatedList.enumerated() where !deletedCurated.contains(pb.id) {
                guard let status = userPlaybookStatusLocked(id: pb.id) else {
                    try upsertUserPlaybookRowLocked(pb, isCuratedSeed: true, isUserModified: false, sortOrder: idx)
                    continue
                }
                if status.isCuratedSeed && !status.isUserModified {
                    try upsertUserPlaybookRowLocked(pb, isCuratedSeed: true, isUserModified: false, sortOrder: idx)
                }
            }
        }
    }

    // MARK: - Bundled Seed Helpers

    private func loadBundledSeedSnapshot() -> MetaSnapshot? {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "seed_snapshot", withExtension: "json"),
            Bundle.module.url(forResource: "seed_snapshot", withExtension: "json")
        ]
        guard let url = candidates.compactMap({ $0 }).first,
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return decodeFlex(MetaSnapshot.self, from: data)
    }

    public static func loadBundledCuratedPlaybooks() -> [UserPlaybook] {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "curated_playbooks", withExtension: "json"),
            Bundle.module.url(forResource: "curated_playbooks", withExtension: "json")
        ]
        guard let url = candidates.compactMap({ $0 }).first,
              let data = try? Data(contentsOf: url) else {
            return []
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let decoded = try? dec.decode([UserPlaybook].self, from: data) {
            return decoded
        }
        return (try? JSONDecoder().decode([UserPlaybook].self, from: data)) ?? []
    }

    // MARK: - Public MetaSnapshot API

    public func loadSnapshot() -> MetaSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard db != nil else { return nil }

        guard let metaRow = queryMetadataLocked() else { return nil }
        let units = queryPayloadsLocked("SELECT payload_json FROM units ORDER BY avg_placement ASC, cost DESC;", as: UnitRecord.self)
        let items = queryPayloadsLocked("SELECT payload_json FROM items ORDER BY avg_placement ASC;", as: ItemRecord.self)
        let augments = queryPayloadsLocked("SELECT payload_json FROM augments;", as: AugmentRecord.self)
        let traits = queryPayloadsLocked("SELECT payload_json FROM traits;", as: TraitRecord.self)
        let comps = queryPayloadsLocked("SELECT payload_json FROM meta_comps ORDER BY sort_order ASC, avg_placement ASC;", as: MetaCompRecord.self)

        guard !units.isEmpty, !comps.isEmpty else { return nil }
        return MetaSnapshot(
            tftSet: metaRow.tftSet,
            syncedAtISO: metaRow.syncedAtISO,
            totalMatchesAnalyzed: metaRow.totalMatches,
            units: units,
            items: items,
            augments: augments,
            traits: traits,
            comps: comps
        )
    }

    public func saveSnapshot(_ snapshot: MetaSnapshot) throws {
        lock.lock()
        defer { lock.unlock() }
        try saveSnapshotLocked(snapshot)
    }

    private func saveSnapshotLocked(_ snapshot: MetaSnapshot) throws {
        let nowISO = ISO8601DateFormatter().string(from: Date())
        try inTransactionLocked {
            try execLocked("DELETE FROM units;")
            try execLocked("DELETE FROM items;")
            try execLocked("DELETE FROM augments;")
            try execLocked("DELETE FROM traits;")
            try execLocked("DELETE FROM meta_comps;")
            try execLocked("DELETE FROM meta_metadata;")

            try executeInsertLocked(
                "INSERT INTO meta_metadata (id, tft_set, synced_at_iso, total_matches, updated_at) VALUES (1, ?, ?, ?, ?);"
            ) { stmt in
                bindText(stmt, 1, snapshot.tftSet)
                bindText(stmt, 2, snapshot.syncedAtISO)
                sqlite3_bind_int64(stmt, 3, Int64(snapshot.totalMatchesAnalyzed))
                bindText(stmt, 4, nowISO)
            }

            let unitSQL = "INSERT OR REPLACE INTO units (api_name, name_vi, name_en, cost, code, role, avg_placement, win_rate, top4_rate, pick_rate, games_count, payload_json) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);"
            try batchInsertLocked(unitSQL, items: snapshot.units) { stmt, u in
                guard let json = encodeToString(u) else { return false }
                bindText(stmt, 1, u.apiName)
                bindText(stmt, 2, u.nameVI)
                bindText(stmt, 3, u.nameEN)
                sqlite3_bind_int(stmt, 4, Int32(u.cost))
                bindText(stmt, 5, u.code)
                bindText(stmt, 6, u.role)
                sqlite3_bind_double(stmt, 7, u.avgPlacement)
                sqlite3_bind_double(stmt, 8, u.winRate)
                sqlite3_bind_double(stmt, 9, u.top4Rate)
                sqlite3_bind_double(stmt, 10, u.pickRate)
                sqlite3_bind_int64(stmt, 11, Int64(u.gamesCount))
                bindText(stmt, 12, json)
                return true
            }

            let itemSQL = "INSERT OR REPLACE INTO items (api_name, name_vi, category, tier, avg_placement, payload_json) VALUES (?, ?, ?, ?, ?, ?);"
            try batchInsertLocked(itemSQL, items: snapshot.items) { stmt, it in
                guard let json = encodeToString(it) else { return false }
                bindText(stmt, 1, it.apiName)
                bindText(stmt, 2, it.nameVI)
                bindText(stmt, 3, it.category)
                bindText(stmt, 4, it.tier)
                sqlite3_bind_double(stmt, 5, it.avgPlacement)
                bindText(stmt, 6, json)
                return true
            }

            let augSQL = "INSERT OR REPLACE INTO augments (api_name, name_vi, tier, rarity, payload_json) VALUES (?, ?, ?, ?, ?);"
            try batchInsertLocked(augSQL, items: snapshot.augments) { stmt, aug in
                guard let json = encodeToString(aug) else { return false }
                bindText(stmt, 1, aug.apiName)
                bindText(stmt, 2, aug.nameVI)
                bindText(stmt, 3, aug.tier)
                bindText(stmt, 4, aug.rarity)
                bindText(stmt, 5, json)
                return true
            }

            let traitSQL = "INSERT OR REPLACE INTO traits (api_name, name_vi, is_unique, payload_json) VALUES (?, ?, ?, ?);"
            try batchInsertLocked(traitSQL, items: snapshot.traits) { stmt, tr in
                guard let json = encodeToString(tr) else { return false }
                bindText(stmt, 1, tr.apiName)
                bindText(stmt, 2, tr.nameVI)
                sqlite3_bind_int(stmt, 3, tr.isUnique ? 1 : 0)
                bindText(stmt, 4, json)
                return true
            }

            let compSQL = "INSERT OR REPLACE INTO meta_comps (id, title, tier, style, avg_placement, win_rate, top4_rate, pick_rate, sort_order, payload_json) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);"
            try batchInsertIndexedLocked(compSQL, items: snapshot.comps) { stmt, idx, comp in
                guard let json = encodeToString(comp) else { return false }
                bindText(stmt, 1, comp.id)
                bindText(stmt, 2, comp.title)
                bindText(stmt, 3, comp.tier)
                bindText(stmt, 4, comp.style)
                sqlite3_bind_double(stmt, 5, comp.avgPlacement)
                sqlite3_bind_double(stmt, 6, comp.winRate)
                sqlite3_bind_double(stmt, 7, comp.top4Rate)
                sqlite3_bind_double(stmt, 8, comp.pickRate)
                sqlite3_bind_int(stmt, 9, Int32(idx))
                bindText(stmt, 10, json)
                return true
            }
        }
    }

    // MARK: - Curated & User Playbooks API

    public func loadCuratedPlaybooks() -> [UserPlaybook] {
        lock.lock()
        defer { lock.unlock() }
        return queryPayloadsLocked("SELECT payload_json FROM curated_playbooks ORDER BY sort_order ASC;", as: UserPlaybook.self)
    }

    public func saveCuratedPlaybooks(_ playbooks: [UserPlaybook]) throws {
        lock.lock()
        defer { lock.unlock() }
        try upsertCuratedPlaybooksLocked(playbooks)
    }

    private func upsertCuratedPlaybooksLocked(_ playbooks: [UserPlaybook]) throws {
        let nowISO = ISO8601DateFormatter().string(from: Date())
        let sql = "INSERT OR REPLACE INTO curated_playbooks (id, linked_comp_id, title, playstyle, tier, sort_order, payload_json, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?);"
        try inTransactionLocked {
            try batchInsertIndexedLocked(sql, items: playbooks) { stmt, idx, pb in
                guard let json = encodeToString(pb) else { return false }
                bindText(stmt, 1, pb.id)
                bindOptionalText(stmt, 2, pb.linkedCompId)
                bindText(stmt, 3, pb.title)
                bindText(stmt, 4, pb.playstyle.rawValue)
                bindText(stmt, 5, pb.tier)
                sqlite3_bind_int(stmt, 6, Int32(idx))
                bindText(stmt, 7, json)
                bindText(stmt, 8, nowISO)
                return true
            }
        }
    }

    public func loadUserPlaybooks() -> [UserPlaybook] {
        lock.lock()
        defer { lock.unlock() }
        return queryPayloadsLocked("SELECT payload_json FROM user_playbooks ORDER BY sort_order ASC, updated_at DESC;", as: UserPlaybook.self)
    }

    public func saveUserPlaybooks(_ playbooks: [UserPlaybook]) throws {
        lock.lock()
        defer { lock.unlock() }
        let curatedMap = Dictionary(
            uniqueKeysWithValues: queryPayloadsLocked("SELECT payload_json FROM curated_playbooks;", as: UserPlaybook.self).map { ($0.id, $0) }
        )
        let keptIds = Set(playbooks.map(\.id))
        var deletedCurated = Set(loadKVDecodableLocked([String].self, forKey: "deleted_curated_ids") ?? [])
        for curatedId in curatedMap.keys where !keptIds.contains(curatedId) {
            deletedCurated.insert(curatedId)
        }
        for id in keptIds {
            deletedCurated.remove(id)
        }

        try inTransactionLocked {
            try execLocked("DELETE FROM user_playbooks;")
            for (idx, pb) in playbooks.enumerated() {
                let curated = curatedMap[pb.id]
                let isCurated = curated != nil
                let isModified = curated.map { $0.stages != pb.stages || $0.title != pb.title || $0.carries != pb.carries } ?? true
                try upsertUserPlaybookRowLocked(pb, isCuratedSeed: isCurated, isUserModified: isModified, sortOrder: idx)
            }
            if let deletedStr = encodeToString(Array(deletedCurated).sorted()) {
                try saveKVStringLocked(deletedStr, forKey: "deleted_curated_ids")
            }
        }
    }

    private func upsertUserPlaybookRowLocked(
        _ pb: UserPlaybook,
        isCuratedSeed: Bool,
        isUserModified: Bool,
        sortOrder: Int
    ) throws {
        guard let json = encodeToString(pb) else { return }
        let sql = "INSERT OR REPLACE INTO user_playbooks (id, linked_comp_id, title, playstyle, is_curated_seed, is_user_modified, sort_order, payload_json, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);"
        let updatedISO = ISO8601DateFormatter().string(from: pb.updatedAt)
        try executeInsertLocked(sql) { stmt in
            bindText(stmt, 1, pb.id)
            bindOptionalText(stmt, 2, pb.linkedCompId)
            bindText(stmt, 3, pb.title)
            bindText(stmt, 4, pb.playstyle.rawValue)
            sqlite3_bind_int(stmt, 5, isCuratedSeed ? 1 : 0)
            sqlite3_bind_int(stmt, 6, isUserModified ? 1 : 0)
            sqlite3_bind_int(stmt, 7, Int32(sortOrder))
            bindText(stmt, 8, json)
            bindText(stmt, 9, updatedISO)
        }
    }

    private func userPlaybookStatusLocked(id: String) -> (isCuratedSeed: Bool, isUserModified: Bool)? {
        guard let db else { return nil }
        var stmt: OpaquePointer?
        let sql = "SELECT is_curated_seed, is_user_modified FROM user_playbooks WHERE id = ? LIMIT 1;"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, id)
        if sqlite3_step(stmt) == SQLITE_ROW {
            return (sqlite3_column_int(stmt, 0) == 1, sqlite3_column_int(stmt, 1) == 1)
        }
        return nil
    }

    // MARK: - Match History & SQL Analytics

    public func loadMatchHistory(limit: Int = 40) -> [PostGameReport] {
        lock.lock()
        defer { lock.unlock() }
        return queryPayloadsLocked("SELECT payload_json FROM match_history ORDER BY played_at_iso DESC LIMIT \(max(1, limit));", as: PostGameReport.self)
    }

    public func saveMatchHistory(_ reports: [PostGameReport]) throws {
        lock.lock()
        defer { lock.unlock() }
        try saveMatchHistoryLocked(reports)
    }

    private func saveMatchHistoryLocked(_ reports: [PostGameReport]) throws {
        let isoFmt = ISO8601DateFormatter()
        let capped = Array(reports.prefix(40))
        let sql = "INSERT OR REPLACE INTO match_history (id, played_at_iso, placement, gpi_overall, duration_minutes, payload_json) VALUES (?, ?, ?, ?, ?, ?);"
        try inTransactionLocked {
            try execLocked("DELETE FROM match_history;")
            try batchInsertLocked(sql, items: capped) { stmt, r in
                guard let json = encodeToString(r) else { return false }
                bindText(stmt, 1, r.id)
                bindText(stmt, 2, isoFmt.string(from: r.playedAt))
                sqlite3_bind_int(stmt, 3, Int32(r.placement))
                sqlite3_bind_double(stmt, 4, Double(r.gpi?.overall ?? 0))
                sqlite3_bind_int(stmt, 5, Int32(r.durationMinutes))
                bindText(stmt, 6, json)
                return true
            }
        }
    }

    public func matchAnalyticsSummary() -> MatchAnalyticsSummary {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return MatchAnalyticsSummary() }
        var stmt: OpaquePointer?
        let sql = """
            SELECT
                COUNT(*),
                COALESCE(AVG(placement), 0.0),
                COALESCE(AVG(CASE WHEN placement <= 4 THEN 100.0 ELSE 0.0 END), 0.0),
                COALESCE(AVG(CASE WHEN placement = 1 THEN 100.0 ELSE 0.0 END), 0.0),
                COALESCE(AVG(CASE WHEN gpi_overall > 0 THEN gpi_overall ELSE NULL END), 0.0)
            FROM match_history;
        """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return MatchAnalyticsSummary() }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return MatchAnalyticsSummary() }
        return MatchAnalyticsSummary(
            totalGames: Int(sqlite3_column_int(stmt, 0)),
            avgPlacement: (sqlite3_column_double(stmt, 1) * 100).rounded() / 100.0,
            top4Rate: (sqlite3_column_double(stmt, 2) * 10).rounded() / 10.0,
            winRate: (sqlite3_column_double(stmt, 3) * 10).rounded() / 10.0,
            avgGPI: (sqlite3_column_double(stmt, 4) * 10).rounded() / 10.0
        )
    }

    // MARK: - HUD Calibrations API

    public func loadHUDCalibrations() -> [String: HUDCalibrationProfile] {
        lock.lock()
        defer { lock.unlock() }
        let rows = queryPayloadsLocked("SELECT payload_json FROM hud_calibrations ORDER BY is_ota ASC;", as: HUDCalibrationProfile.self)
        var out: [String: HUDCalibrationProfile] = [:]
        for r in rows {
            out[r.resolutionKey] = r
        }
        return out
    }

    public func saveHUDCalibration(_ profile: HUDCalibrationProfile, isOTA: Bool = false) throws {
        lock.lock()
        defer { lock.unlock() }
        try saveHUDCalibrationLocked(profile, isOTA: isOTA)
    }

    private func saveHUDCalibrationLocked(_ profile: HUDCalibrationProfile, isOTA: Bool) throws {
        guard let json = encodeToString(profile) else { return }
        let nowISO = ISO8601DateFormatter().string(from: Date())
        let sql = "INSERT OR REPLACE INTO hud_calibrations (resolution_key, is_ota, payload_json, updated_at) VALUES (?, ?, ?, ?);"
        try executeInsertLocked(sql) { stmt in
            bindText(stmt, 1, profile.resolutionKey)
            sqlite3_bind_int(stmt, 2, isOTA ? 1 : 0)
            bindText(stmt, 3, json)
            bindText(stmt, 4, nowISO)
        }
    }

    // MARK: - Generic KV API (License, Pro Trial Quota, User Preferences)

    public func loadCodableValue<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        lock.lock()
        defer { lock.unlock() }
        return loadKVDecodableLocked(type, forKey: key)
    }

    public func saveCodableValue<T: Encodable>(_ value: T, forKey key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let str = encodeToString(value) else { return }
        try saveKVStringLocked(str, forKey: key)
    }

    public func removeValue(forKey key: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return }
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "DELETE FROM app_kv_store WHERE key = ?;", -1, &stmt, nil) == SQLITE_OK {
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, key)
            sqlite3_step(stmt)
        }
    }

    private func loadKVDecodableLocked<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let raw = loadKVStringLocked(forKey: key), let data = raw.data(using: .utf8) else { return nil }
        return decodeFlex(type, from: data)
    }

    private func loadKVStringLocked(forKey key: String) -> String? {
        guard let db else { return nil }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT value_json FROM app_kv_store WHERE key = ? LIMIT 1;", -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, key)
        if sqlite3_step(stmt) == SQLITE_ROW, let cStr = sqlite3_column_text(stmt, 0) {
            return String(cString: cStr)
        }
        return nil
    }

    private func saveKVStringLocked(_ value: String, forKey key: String) throws {
        let nowISO = ISO8601DateFormatter().string(from: Date())
        try executeInsertLocked("INSERT OR REPLACE INTO app_kv_store (key, value_json, updated_at) VALUES (?, ?, ?);") { stmt in
            bindText(stmt, 1, key)
            bindText(stmt, 2, value)
            bindText(stmt, 3, nowISO)
        }
    }

    // MARK: - Low-Level SQLite Helpers

    private func decodeFlex<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        if let decoded = try? decoder.decode(type, from: data) {
            return decoded
        }
        return try? legacyDecoder.decode(type, from: data)
    }

    private func encodeToString<T: Encodable>(_ value: T) -> String? {
        guard let data = try? encoder.encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func execLocked(_ sql: String) throws {
        guard let db else { return }
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "SQLite error"
            sqlite3_free(errMsg)
            throw NSError(domain: "TFTLocalDatabase", code: 1, userInfo: [NSLocalizedDescriptionKey: msg])
        }
    }

    private func inTransactionLocked(_ body: () throws -> Void) throws {
        try execLocked("BEGIN IMMEDIATE;")
        do {
            try body()
            try execLocked("COMMIT;")
        } catch {
            try? execLocked("ROLLBACK;")
            throw error
        }
    }

    private func executeInsertLocked(_ sql: String, binder: (OpaquePointer?) -> Void) throws {
        guard let db else { return }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw NSError(domain: "TFTLocalDatabase", code: 2, userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
        }
        defer { sqlite3_finalize(stmt) }
        binder(stmt)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw NSError(domain: "TFTLocalDatabase", code: 3, userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
        }
    }

    private func batchInsertLocked<T>(_ sql: String, items: [T], binder: (OpaquePointer?, T) -> Bool) throws {
        guard let db else { return }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw NSError(domain: "TFTLocalDatabase", code: 4, userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
        }
        defer { sqlite3_finalize(stmt) }
        for item in items {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            if binder(stmt, item) {
                if sqlite3_step(stmt) != SQLITE_DONE {
                    throw NSError(domain: "TFTLocalDatabase", code: 5, userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
                }
            }
        }
    }

    private func batchInsertIndexedLocked<T>(_ sql: String, items: [T], binder: (OpaquePointer?, Int, T) -> Bool) throws {
        guard let db else { return }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw NSError(domain: "TFTLocalDatabase", code: 6, userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
        }
        defer { sqlite3_finalize(stmt) }
        for (idx, item) in items.enumerated() {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            if binder(stmt, idx, item) {
                if sqlite3_step(stmt) != SQLITE_DONE {
                    throw NSError(domain: "TFTLocalDatabase", code: 7, userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
                }
            }
        }
    }

    private func scalarIntLocked(_ sql: String) -> Int {
        guard let db else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private func queryMetadataLocked() -> (tftSet: String, syncedAtISO: String, totalMatches: Int)? {
        guard let db else { return nil }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT tft_set, synced_at_iso, total_matches FROM meta_metadata WHERE id = 1 LIMIT 1;", -1, &stmt, nil) == SQLITE_OK else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        let setStr = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? "TFTSet19"
        let synced = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
        let matches = Int(sqlite3_column_int64(stmt, 2))
        return (setStr, synced, matches)
    }

    private func queryPayloadsLocked<T: Decodable>(_ sql: String, as type: T.Type) -> [T] {
        guard let db else { return [] }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var result: [T] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let cStr = sqlite3_column_text(stmt, 0),
               let data = String(cString: cStr).data(using: .utf8),
               let item = decodeFlex(type, from: data) {
                result.append(item)
            }
        }
        return result
    }

    private func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
    }

    private func bindOptionalText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }
}
