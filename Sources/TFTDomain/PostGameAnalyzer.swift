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
    public var id: String { "\(apiName)_\(starLevel)_\(itemCount)" }
    public let apiName: String
    public let nameVI: String
    public let cost: Int
    public let starLevel: Int
    public let itemCount: Int

    public init(apiName: String, nameVI: String, cost: Int, starLevel: Int, itemCount: Int) {
        self.apiName = apiName
        self.nameVI = nameVI
        self.cost = cost
        self.starLevel = starLevel
        self.itemCount = itemCount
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
        coachInsightsVI: [String]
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

// MARK: - TFTEoGStats.json Decoder & Post-Game Coaching Engine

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

        let units: [EoGBoardUnit] = (chosenPlayer.boardPieces ?? []).compactMap { p in
            guard let api = p.championName, !api.isEmpty else { return nil }
            let rec = db.unitsByApi[api]
            let displayName = rec?.nameVI ?? api.replacingOccurrences(of: "DA_", with: "").replacingOccurrences(of: "19", with: "")
            return EoGBoardUnit(
                apiName: api,
                nameVI: displayName,
                cost: rec?.cost ?? (p.price ?? 1),
                starLevel: max(1, p.starLevel ?? 1),
                itemCount: (p.itemNames ?? []).count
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

        let insights = buildInsights(
            placement: placement,
            durationMinutes: durationMinutes,
            units: units,
            timeline: timeline,
            playbook: activePlaybook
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
            coachInsightsVI: insights
        )
    }

    private static func buildInsights(
        placement: Int,
        durationMinutes: Int,
        units: [EoGBoardUnit],
        timeline: [MatchRoundSample],
        playbook: UserPlaybook
    ) -> [String] {
        var out: [String] = []
        if placement <= 4 {
            out.append("Chúc mừng Top \(placement) sau \(durationMinutes) phút! Khung đội hình \(units.count) tướng vận hành hiệu quả.")
        } else {
            out.append("Kết thúc ở Top \(placement) (\(durationMinutes) phút) — cần tối ưu giữ máu Stage 3 và nhịp xả vàng Stage 4.")
        }

        let oneStarCarries = units.filter { $0.itemCount >= 2 && $0.starLevel == 1 }
        if !oneStarCarries.isEmpty {
            let names = oneStarCarries.map(\.nameVI).joined(separator: ", ")
            out.append("⚠️ Chủ lực cầm đồ (\(names)) mới chỉ đạt 1★ khi hết trận — nên roll sớm hơn 1–2 vòng hoặc dùng tướng 4v dễ 2★ giữ máu.")
        }

        let twoOrThreeStar = units.filter { $0.starLevel >= 2 }.count
        if twoOrThreeStar >= 5 && placement <= 4 {
            out.append("✅ Tỷ lệ nâng cấp đội hình tốt (\(twoOrThreeStar)/\(max(1, units.count)) quân đạt 2★+).")
        }

        if let stage3Low = timeline.first(where: { $0.stageLabel.hasPrefix("3-") && ($0.hp ?? 100) < 55 }) {
            out.append("📉 Ở vòng \(stage3Low.stageLabel), máu tụt xuống \(stage3Low.hp ?? 0) HP — cần ghép đồ sớm ở Stage 2 và hạn chế tham lên 9 (\(playbook.playstyle.rawValue)).")
        }

        if let stage4Gold = timeline.first(where: { $0.stageLabel.hasPrefix("4-2") && ($0.gold ?? 0) < 25 }) {
            out.append("💰 Vòng 4-2 chỉ còn \(stage4Gold.gold ?? 0) vàng khi lên cấp — tích lợi tức Stage 3 chặt hơn để có ≥ 40v roll khung.")
        }

        if out.count < 2 {
            out.append("💡 Tiếp tục giữ chuỗi chụp OCR trận đấu để hệ thống vẽ biểu đồ HP/Vàng chi tiết từng vòng.")
        }
        return out
    }
}
