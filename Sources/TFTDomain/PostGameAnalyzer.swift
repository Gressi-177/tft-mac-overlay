import Foundation

public struct MatchRoundSample: Codable, Equatable, Sendable {
    public let stageLabel: String
    public let hp: Int?
    public let level: Int?
    public let gold: Int?
    public let timestamp: Date

    public init(stageLabel: String, hp: Int?, level: Int?, gold: Int?, timestamp: Date = Date()) {
        self.stageLabel = stageLabel
        self.hp = hp
        self.level = level
        self.gold = gold
        self.timestamp = timestamp
    }
}

public struct EoGBoardUnit: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(apiName)_\(starLevel)_\(itemCount)_\(itemsVI.joined(separator: ","))" }
    public let apiName: String
    public let nameVI: String
    public let cost: Int
    public let starLevel: Int
    public let itemCount: Int
    public let itemApis: [String]
    public let itemsVI: [String]

    public init(
        apiName: String,
        nameVI: String,
        cost: Int,
        starLevel: Int,
        itemCount: Int,
        itemApis: [String] = [],
        itemsVI: [String] = []
    ) {
        self.apiName = apiName
        self.nameVI = nameVI
        self.cost = cost
        self.starLevel = starLevel
        self.itemCount = itemCount
        self.itemApis = itemApis
        self.itemsVI = itemsVI
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apiName = try c.decode(String.self, forKey: .apiName)
        nameVI = try c.decode(String.self, forKey: .nameVI)
        cost = (try? c.decode(Int.self, forKey: .cost)) ?? 1
        starLevel = (try? c.decode(Int.self, forKey: .starLevel)) ?? 1
        itemCount = (try? c.decode(Int.self, forKey: .itemCount)) ?? 0
        itemApis = (try? c.decodeIfPresent([String].self, forKey: .itemApis)) ?? []
        itemsVI = (try? c.decodeIfPresent([String].self, forKey: .itemsVI)) ?? []
    }
}

public struct PostGameGPIScores: Codable, Equatable, Sendable {
    public let overall: Int
    public let economy: Int
    public let tempo: Int
    public let itemization: Int
    public let upgrade: Int
    public let survivability: Int

    public init(
        overall: Int,
        economy: Int,
        tempo: Int,
        itemization: Int,
        upgrade: Int,
        survivability: Int
    ) {
        self.overall = overall
        self.economy = economy
        self.tempo = tempo
        self.itemization = itemization
        self.upgrade = upgrade
        self.survivability = survivability
    }
}

public struct PostGameReport: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let playedAt: Date
    public let isRanked: Bool
    public let durationMinutes: Int
    public let placement: Int
    public let playerName: String
    public let playbookTitle: String
    public let grade: String
    public let boardUnits: [EoGBoardUnit]
    public let roundTimeline: [MatchRoundSample]
    public let coachInsightsVI: [String]
    public let gpi: PostGameGPIScores?

    public init(
        id: String,
        playedAt: Date,
        isRanked: Bool,
        durationMinutes: Int,
        placement: Int,
        playerName: String,
        playbookTitle: String,
        grade: String,
        boardUnits: [EoGBoardUnit],
        roundTimeline: [MatchRoundSample],
        coachInsightsVI: [String],
        gpi: PostGameGPIScores? = nil
    ) {
        self.id = id
        self.playedAt = playedAt
        self.isRanked = isRanked
        self.durationMinutes = durationMinutes
        self.placement = placement
        self.playerName = playerName
        self.playbookTitle = playbookTitle
        self.grade = grade
        self.boardUnits = boardUnits
        self.roundTimeline = roundTimeline
        self.coachInsightsVI = coachInsightsVI
        self.gpi = gpi
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        playedAt = (try? c.decode(Date.self, forKey: .playedAt)) ?? Date()
        isRanked = (try? c.decode(Bool.self, forKey: .isRanked)) ?? false
        durationMinutes = (try? c.decode(Int.self, forKey: .durationMinutes)) ?? 30
        placement = (try? c.decode(Int.self, forKey: .placement)) ?? 4
        playerName = (try? c.decode(String.self, forKey: .playerName)) ?? "Tactician"
        playbookTitle = (try? c.decode(String.self, forKey: .playbookTitle)) ?? ""
        grade = (try? c.decode(String.self, forKey: .grade)) ?? "B"
        boardUnits = (try? c.decode([EoGBoardUnit].self, forKey: .boardUnits)) ?? []
        roundTimeline = (try? c.decode([MatchRoundSample].self, forKey: .roundTimeline)) ?? []
        coachInsightsVI = (try? c.decode([String].self, forKey: .coachInsightsVI)) ?? []
        gpi = try? c.decodeIfPresent(PostGameGPIScores.self, forKey: .gpi)
    }
}

public struct OpponentScoutEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: Int
    public var name: String
    public var lastFoughtRoundOrder: Int
    public var lastFoughtStage: String?
    public var isEliminated: Bool

    public init(id: Int, name: String, lastFoughtRoundOrder: Int = 0, lastFoughtStage: String? = nil, isEliminated: Bool = false) {
        self.id = id
        self.name = name
        self.lastFoughtRoundOrder = lastFoughtRoundOrder
        self.lastFoughtStage = lastFoughtStage
        self.isEliminated = isEliminated
    }

    public static func defaultLobby() -> [OpponentScoutEntry] {
        (1...7).map { OpponentScoutEntry(id: $0, name: "Nhà \($0)") }
    }

    /// Returns the IDs of the 3 alive opponents who have waited longest since last fighting you (standard TFT matchmaking pool).
    public static func nextLikelyOpponentIds(from entries: [OpponentScoutEntry]) -> Set<Int> {
        let alive = entries.filter { !$0.isEliminated }
        guard !alive.isEmpty else { return [] }
        let sorted = alive.sorted {
            if $0.lastFoughtRoundOrder != $1.lastFoughtRoundOrder {
                return $0.lastFoughtRoundOrder < $1.lastFoughtRoundOrder
            }
            return $0.id < $1.id
        }
        return Set(sorted.prefix(3).map(\.id))
    }
}

// MARK: - TFTEoGStats.json Decoder & 5-Axis GPI Post-Game Forensics

private struct RawEoGRoot: Decodable {
    let gameId: Int64?
    let isRanked: Bool?
    let statsBlock: RawStatsBlock?
}

private struct RawStatsBlock: Decodable {
    let gameLengthSeconds: Double?
    let players: [RawEoGPlayer]?
}

private struct RawEoGPlayer: Decodable {
    let ffaStanding: Int?
    let riotIdGameName: String?
    let riotIdTagLine: String?
    let summonerName: String?
    let boardPieces: [RawBoardPiece]?
}

private struct RawBoardPiece: Decodable {
    let championName: String?
    let itemNames: [String]?
    let price: Int?
    let starLevel: Int?
}

public enum PostGameAnalyzer {
    public static var defaultEoGFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/TFT/TFTEoGStats.json")
    }

    public static var historyFileURL: URL {
        MetaDatabase.appSupportDirectory.appendingPathComponent("match_history_v2.json")
    }

    public static func loadHistory() -> [PostGameReport] {
        guard let data = try? Data(contentsOf: historyFileURL),
              let reports = try? JSONDecoder().decode([PostGameReport].self, from: data) else {
            return []
        }
        return reports
    }

    public static func saveHistory(_ reports: [PostGameReport]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(Array(reports.prefix(40))) {
            try? data.write(to: historyFileURL, options: .atomic)
        }
    }

    public static func parseEoGFile(
        data: Data,
        preferredRiotName: String?,
        activePlaybook: UserPlaybook,
        timeline: [MatchRoundSample],
        db: MetaDatabase
    ) -> PostGameReport? {
        guard let raw = try? JSONDecoder().decode(RawEoGRoot.self, from: data),
              let players = raw.statsBlock?.players,
              !players.isEmpty else {
            return nil
        }

        let cleanPref = (preferredRiotName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let targetApis = activePlaybook.allTargetUnitApis

        let chosenPlayer: RawEoGPlayer = {
            if !cleanPref.isEmpty,
               let byName = players.first(where: {
                   let g = ($0.riotIdGameName ?? "").lowercased()
                   let s = ($0.summonerName ?? "").lowercased()
                   return g == cleanPref || s == cleanPref || g.contains(cleanPref)
               }) {
                return byName
            }
            if !targetApis.isEmpty {
                let byOverlap = players.max { a, b in
                    let aHits = Set((a.boardPieces ?? []).compactMap(\.championName)).intersection(targetApis).count
                    let bHits = Set((b.boardPieces ?? []).compactMap(\.championName)).intersection(targetApis).count
                    return aHits < bHits
                }
                if let best = byOverlap,
                   Set((best.boardPieces ?? []).compactMap(\.championName)).intersection(targetApis).count > 0 {
                    return best
                }
            }
            return players.sorted { ($0.ffaStanding ?? 8) < ($1.ffaStanding ?? 8) }.first!
        }()

        let placement = min(8, max(1, chosenPlayer.ffaStanding ?? 4))
        let durationMinutes = max(1, Int(((raw.statsBlock?.gameLengthSeconds ?? 1800) / 60.0).rounded()))
        let playerName: String = {
            let g = chosenPlayer.riotIdGameName ?? ""
            let tag = chosenPlayer.riotIdTagLine ?? ""
            if !g.isEmpty { return tag.isEmpty ? g : "\(g)#\(tag)" }
            return chosenPlayer.summonerName ?? "Tactician"
        }()

        let itemsByNormalizedKey = buildItemLookup(db: db)
        let units: [EoGBoardUnit] = (chosenPlayer.boardPieces ?? []).compactMap { p in
            guard let api = p.championName, !api.isEmpty else { return nil }
            let rec = db.unitsByApi[api] ?? resolveUnitFallback(api: api, db: db)
            let displayName = rec?.nameVI ?? cleanFallbackToken(api)
            let rawItems = p.itemNames ?? []
            let resolvedItemsVI = rawItems.map { resolveItemNameVI(rawApi: $0, byKey: itemsByNormalizedKey, db: db) }
            return EoGBoardUnit(
                apiName: rec?.apiName ?? api,
                nameVI: displayName,
                cost: rec?.cost ?? (p.price ?? 1),
                starLevel: max(1, p.starLevel ?? 1),
                itemCount: rawItems.count,
                itemApis: rawItems,
                itemsVI: resolvedItemsVI
            )
        }
        .sorted { ($0.itemCount, $0.cost, $0.starLevel) > ($1.itemCount, $1.cost, $1.starLevel) }

        let grade: String = {
            switch placement {
            case 1...2: return "S"
            case 3...4: return "A"
            case 5...6: return "B"
            default: return "C"
            }
        }()

        let (gpi, insights) = analyzeGPIAndForensics(
            placement: placement,
            durationMinutes: durationMinutes,
            units: units,
            timeline: timeline,
            playbook: activePlaybook,
            db: db
        )

        return PostGameReport(
            id: raw.gameId.map(String.init) ?? UUID().uuidString,
            playedAt: Date(),
            isRanked: raw.isRanked ?? false,
            durationMinutes: durationMinutes,
            placement: placement,
            playerName: playerName,
            playbookTitle: activePlaybook.title,
            grade: grade,
            boardUnits: units,
            roundTimeline: timeline,
            coachInsightsVI: insights,
            gpi: gpi
        )
    }

    private static func normalizeItemToken(_ raw: String) -> String {
        raw.replacingOccurrences(of: "TFT_Item_", with: "")
            .replacingOccurrences(of: "TFT19_Item_", with: "")
            .replacingOccurrences(of: "DA_", with: "")
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
    }

    private static func buildItemLookup(db: MetaDatabase) -> [String: ItemRecord] {
        var map: [String: ItemRecord] = [:]
        for it in db.snapshot.items {
            let k = normalizeItemToken(it.apiName)
            if map[k] == nil || !it.apiName.lowercased().contains("radiant") {
                map[k] = it
            }
        }
        return map
    }

    private static func resolveUnitFallback(api: String, db: MetaDatabase) -> UnitRecord? {
        let stripped = api.replacingOccurrences(of: "TFT19_", with: "").replacingOccurrences(of: "DA_", with: "").replacingOccurrences(of: "19", with: "").lowercased()
        return db.snapshot.units.first { u in
            let cand = u.apiName.replacingOccurrences(of: "DA_", with: "").replacingOccurrences(of: "19", with: "").replacingOccurrences(of: "_", with: "").lowercased()
            return cand == stripped || u.nameEN.lowercased() == stripped
        }
    }

    private static func resolveItemNameVI(rawApi: String, byKey: [String: ItemRecord], db: MetaDatabase) -> String {
        if let rec = db.snapshot.items.first(where: { $0.apiName == rawApi }) {
            return rec.nameVI
        }
        let k = normalizeItemToken(rawApi)
        if let hit = byKey[k] {
            return hit.nameVI
        }
        return cleanFallbackToken(rawApi)
    }

    private static func cleanFallbackToken(_ api: String) -> String {
        api.replacingOccurrences(of: "TFT_Item_", with: "")
            .replacingOccurrences(of: "TFT19_Item_", with: "")
            .replacingOccurrences(of: "TFT19_", with: "")
            .replacingOccurrences(of: "DA_", with: "")
            .replacingOccurrences(of: "19", with: "")
    }

    private static func analyzeGPIAndForensics(
        placement: Int,
        durationMinutes: Int,
        units: [EoGBoardUnit],
        timeline: [MatchRoundSample],
        playbook: UserPlaybook,
        db: MetaDatabase
    ) -> (PostGameGPIScores, [String]) {
        var insights: [String] = []
        if placement <= 4 {
            insights.append("🏆 Top #\(placement) sau \(durationMinutes) phút • Khung \(units.count) tướng vận hành ổn định.")
        } else {
            insights.append("⚠️ Kết thúc Top #\(placement) (\(durationMinutes) phút) — cần kiểm soát rò rỉ vàng Stage 3 và nhịp lên Cấp Stage 4.")
        }

        // 1. Economy & Interest Leak Forensics
        var nearBracketSamples: [MatchRoundSample] = []
        for s in timeline where s.stageLabel.hasPrefix("2-") || s.stageLabel.hasPrefix("3-") {
            if let g = s.gold, (18...49).contains(g), (g % 10) >= 7 {
                nearBracketSamples.append(s)
            }
        }
        let stage42Gold = timeline.first(where: { $0.stageLabel.hasPrefix("4-2") })?.gold
        var econScore = max(42, 92 - (placement - 1) * 6)
        if !nearBracketSamples.isEmpty {
            let lostInterest = nearBracketSamples.count
            econScore = max(35, econScore - lostInterest * 6)
            let example = nearBracketSamples[0]
            insights.append("💰 Rò rỉ lãi kép (~\(lostInterest)v+): Ở \(example.stageLabel) giữ \(example.gold ?? 0)v thiếu 1–2v chạm mốc lợi tức — nên bán tướng thừa hàng chờ sớm.")
        }
        if let g42 = stage42Gold, g42 < 25 {
            econScore = max(30, econScore - 18)
            insights.append("📉 Hụt vốn roll 4-2: Chỉ còn \(g42)v khi lên cấp — cần giữ chuỗi tích ≥ 40v qua Stage 3.")
        }

        // 2. Itemization Audit using ACTUAL itemNames from TFTEoGStats.json
        var totalBiSHits = 0
        var totalAuditItems = 0
        var mismatchedCarryNote: String? = nil
        let playbookCarryMap = Dictionary(playbook.carries.map { ($0.unitApi, $0.itemsVI) }, uniquingKeysWith: { a, _ in a })

        for u in units where !u.itemsVI.isEmpty {
            let idealItems = playbookCarryMap[u.apiName] ?? db.unitsByApi[u.apiName]?.bestItemsVI ?? []
            guard !idealItems.isEmpty else { continue }
            let idealNorms = Set(idealItems.prefix(4).map { MetaDatabase.normalize($0) })
            var hitsForUnit = 0
            for itName in u.itemsVI {
                totalAuditItems += 1
                if idealNorms.contains(MetaDatabase.normalize(itName)) {
                    totalBiSHits += 1
                    hitsForUnit += 1
                }
            }
            if u.itemCount >= 2 && hitsForUnit == 0 && mismatchedCarryNote == nil {
                let actualList = u.itemsVI.prefix(3).joined(separator: ", ")
                let bisList = idealItems.prefix(3).joined(separator: ", ")
                mismatchedCarryNote = "⚔️ Đồ \(u.nameVI) (\(actualList)) lệch chuẩn meta (\(bisList)) — ưu tiên ghép đúng công thức hoặc đổi tướng cầm đồ."
            }
        }

        let itemScore: Int = {
            if totalAuditItems == 0 {
                return max(48, 86 - (placement - 1) * 5)
            }
            let ratio = Double(totalBiSHits) / Double(totalAuditItems)
            return min(98, max(38, Int((46.0 + ratio * 52.0).rounded())))
        }()
        if let mismatch = mismatchedCarryNote {
            insights.append(mismatch)
        } else if totalAuditItems >= 3 && totalBiSHits * 3 >= totalAuditItems * 2 {
            insights.append("✅ Độ chuẩn trang bị cao (\(totalBiSHits)/\(totalAuditItems) món khớp đồ chuẩn MetaTFT).")
        }

        // 3. Upgrade Audit (1★ Carry Trap)
        let oneStarCarries = units.filter { $0.itemCount >= 2 && $0.starLevel == 1 }
        let upgradedCount = units.filter { $0.starLevel >= 2 }.count
        let upgradeRatio = Double(upgradedCount) / Double(max(1, units.count))
        var upgradeScore = min(98, max(35, Int((42.0 + upgradeRatio * 56.0).rounded())))
        if !oneStarCarries.isEmpty {
            upgradeScore = max(25, upgradeScore - 22)
            let names = oneStarCarries.map(\.nameVI).joined(separator: ", ")
            insights.append("⭐ Bẫy chủ lực 1★: \(names) cầm \(oneStarCarries[0].itemCount) đồ nhưng vẫn 1★ cuối trận — cần roll sớm 1–2 vòng hoặc kiểm tra bể tướng bị tranh!")
        } else if upgradedCount >= 5 && placement <= 4 {
            insights.append("✅ Nâng cấp bàn cờ hiệu quả (\(upgradedCount)/\(max(1, units.count)) tướng đạt 2★+).")
        }

        // 4. Survivability & Tempo Scores
        var survScore = max(35, 96 - (placement - 1) * 8)
        if let stage3Low = timeline.first(where: { $0.stageLabel.hasPrefix("3-") && ($0.hp ?? 100) < 55 }) {
            survScore = max(30, survScore - 16)
            insights.append("🩸 Mất máu sâu Stage 3: Tụt xuống \(stage3Low.hp ?? 0) HP ở \(stage3Low.stageLabel) — hãy Slam đồ giữ máu ngay đầu Stage 2.")
        }
        let tempoScore = min(98, max(38, 94 - (placement - 1) * 7))
        let overall = (econScore + tempoScore + itemScore + upgradeScore + survScore) / 5

        let gpi = PostGameGPIScores(
            overall: overall,
            economy: econScore,
            tempo: tempoScore,
            itemization: itemScore,
            upgrade: upgradeScore,
            survivability: survScore
        )
        return (gpi, insights)
    }
}
