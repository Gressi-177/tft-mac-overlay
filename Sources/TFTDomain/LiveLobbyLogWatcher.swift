import Foundation

public struct LiveLogPlayerEntry: Equatable, Sendable {
    public let gameName: String
    public let tagLine: String
    public let puuid: String
    public let cellId: Int

    public var riotId: String {
        tagLine.isEmpty ? gameName : "\(gameName)#\(tagLine)"
    }

    public init(gameName: String, tagLine: String, puuid: String = "", cellId: Int = 0) {
        self.gameName = gameName
        self.tagLine = tagLine
        self.puuid = puuid
        self.cellId = cellId
    }
}

public struct TFTLogLobbySnapshot: Equatable, Sendable {
    public let region: String
    public let selfRiotId: String?
    public let gameId: String?
    public let queueId: Int?
    public let opponents: [LiveLogPlayerEntry]

    public init(
        region: String,
        selfRiotId: String?,
        gameId: String?,
        queueId: Int?,
        opponents: [LiveLogPlayerEntry]
    ) {
        self.region = region
        self.selfRiotId = selfRiotId
        self.gameId = gameId
        self.queueId = queueId
        self.opponents = opponents
    }
}

/// Safely reads the tail of Riot's `TFT.log` without interfering with client memory or FPS
/// to extract the local player's Riot ID, region (`VN2`), and the 7 lobby opponents at game start.
public enum LiveLobbyLogWatcher {
    public static var defaultLogFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/TFT/TFT.log")
    }

    public static func inspectTail(logURL: URL = defaultLogFileURL, maxTailBytes: Int = 3_000_000) -> TFTLogLobbySnapshot? {
        guard FileManager.default.fileExists(atPath: logURL.path),
              let handle = try? FileHandle(forReadingFrom: logURL) else {
            return nil
        }
        defer { try? handle.close() }

        let fileSize = (try? handle.seekToEnd()) ?? 0
        guard fileSize > 0 else { return nil }

        // Read header chunk for `-riotgamesapi-settings` / initial self name if file > tail, plus tail chunk for latest match.
        let headerBytes = min(Int(fileSize), 64_000)
        try? handle.seek(toOffset: 0)
        let headerText = String(data: handle.readData(ofLength: headerBytes), encoding: .utf8) ?? ""

        let tailOffset = fileSize > UInt64(maxTailBytes) ? (fileSize - UInt64(maxTailBytes)) : 0
        try? handle.seek(toOffset: tailOffset)
        let tailText = String(data: handle.readDataToEndOfFile(), encoding: .utf8) ?? ""

        return parse(headerText: headerText, tailText: tailText)
    }

    public static func parse(headerText: String, tailText: String) -> TFTLogLobbySnapshot {
        let region = extractRegion(from: headerText) ?? extractRegion(from: tailText) ?? "VN2"
        let selfId = extractLatestSelfRiotId(from: tailText) ?? extractLatestSelfRiotId(from: headerText)
        let selfNorm = selfId.map { MetaDatabase.normalize($0) }

        var latestGameId: String?
        var latestQueueId: Int?
        var latestOpponents: [LiveLogPlayerEntry] = []

        for line in tailText.split(whereSeparator: \.isNewline).reversed() {
            guard line.contains("tbdGameDtoV1"),
                  line.contains("alliedTeam"),
                  let braceIdx = line.firstIndex(of: "{"),
                  let lastBraceIdx = line.lastIndex(of: "}"),
                  braceIdx <= lastBraceIdx else {
                continue
            }
            let jsonSlice = String(line[braceIdx...lastBraceIdx])
            if let parsed = decodeTeamBuilderMessage(jsonSlice), !parsed.opponents.isEmpty {
                latestGameId = parsed.gameId
                latestQueueId = parsed.queueId
                let filtered = parsed.opponents.filter { entry in
                    guard let selfNorm else { return true }
                    let entryNorm = MetaDatabase.normalize(entry.riotId)
                    let nameOnly = MetaDatabase.normalize(entry.gameName)
                    return entryNorm != selfNorm && nameOnly != selfNorm.split(separator: "#").first.map(String.init)
                }
                latestOpponents = Array(filtered.prefix(7))
                break
            }
        }

        return TFTLogLobbySnapshot(
            region: region,
            selfRiotId: selfId,
            gameId: latestGameId,
            queueId: latestQueueId,
            opponents: latestOpponents
        )
    }

    private static func extractRegion(from text: String) -> String? {
        guard let range = text.range(of: "-riotgamesapi-settings=") else { return nil }
        let rest = text[range.upperBound...]
        let token = String(rest.prefix(while: { !$0.isWhitespace }))
        guard !token.isEmpty else { return nil }

        // Pad base64 if needed
        let rem = token.count % 4
        let padded = rem == 0 ? token : token + String(repeating: "=", count: 4 - rem)
        guard let data = Data(base64Encoded: padded),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let reg = obj["default_region"] as? String,
              !reg.isEmpty else {
            return nil
        }
        return reg.uppercased()
    }

    private static func extractLatestSelfRiotId(from text: String) -> String? {
        let marker = "Player display name update received:"
        var latest: String?
        for line in text.split(whereSeparator: \.isNewline) {
            guard let r = line.range(of: marker) else { continue }
            let val = line[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !val.isEmpty { latest = val }
        }
        return latest
    }

    private static func decodeTeamBuilderMessage(_ outerJsonStr: String) -> (gameId: String?, queueId: Int?, opponents: [LiveLogPlayerEntry])? {
        guard let outerData = outerJsonStr.data(using: .utf8),
              let outer = try? JSONSerialization.jsonObject(with: outerData) as? [String: Any],
              let outerPayload = outer["payload"] as? [String: Any],
              let innerPayloadStr = outerPayload["payload"] as? String,
              let innerData = innerPayloadStr.data(using: .utf8),
              let inner = try? JSONSerialization.jsonObject(with: innerData) as? [String: Any],
              let champSel = inner["championSelectState"] as? [String: Any],
              let cells = champSel["cells"] as? [String: Any],
              let team = cells["alliedTeam"] as? [[String: Any]],
              !team.isEmpty else {
            return nil
        }

        let gameId: String? = {
            if let num = inner["gameId"] as? Int64 { return String(num) }
            if let num = inner["gameId"] as? Int { return String(num) }
            if let ctx = inner["contextId"] as? String, !ctx.isEmpty { return ctx }
            return nil
        }()
        let queueId = inner["queueId"] as? Int

        let players = team.compactMap { member -> LiveLogPlayerEntry? in
            let gName = (member["gameName"] as? String ?? member["summonerName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let tag = (member["tagLine"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !gName.isEmpty else { return nil }
            let puuid = member["puuid"] as? String ?? ""
            let cellId = member["cellId"] as? Int ?? 0
            return LiveLogPlayerEntry(gameName: gName, tagLine: tag, puuid: puuid, cellId: cellId)
        }
        return (gameId, queueId, players)
    }
}

// MARK: - Cloud Web Player API Models & Async Client

public struct CloudTopUnitSummary: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String { apiName }
    public let apiName: String
    public let nameVI: String
    public let cost: Int
    public let iconUrl: String?
    public let games: Int?
    public let avgPlace: Double?
    public let top4Rate: Double?
}

public struct ScoutedLobbyPlayer: Codable, Equatable, Sendable {
    public let found: Bool
    public let riotId: String
    public let gameName: String
    public let tagLine: String
    public let tier: String
    public let rankLabel: String
    public let rankShortBadge: String
    public let games: Int
    public let avgPlace: Double?
    public let top4Rate: Double?
    public let otpCompId: String?
    public let otpCompTitle: String?
    public let topUnits: [CloudTopUnitSummary]
    public let threatLevel: String
}

public struct ScoutedLobbyResponse: Codable, Equatable, Sendable {
    public let region: String
    public let scoutedAt: String
    public let players: [ScoutedLobbyPlayer]
}

public struct CloudPlayerMatchItem: Codable, Equatable, Hashable, Sendable {
    public let apiName: String
    public let nameVI: String
    public let iconUrl: String?
}

public struct CloudPlayerMatchUnit: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(apiName)_\(tier)" }
    public let apiName: String
    public let nameVI: String
    public let cost: Int
    public let tier: Int
    public let iconUrl: String?
    public let items: [CloudPlayerMatchItem]
}

public struct CloudPlayerMatch: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let placement: Int
    public let level: Int
    public let lastRound: Int
    public let stageLabel: String?
    public let lpDiff: Int?
    public let queueLabelVI: String?
    public let compTitle: String
    public let compId: String?
    public let teamCode: String?
    public let deepLink: String?
    public let boardGold: Int?
    public let units: [CloudPlayerMatchUnit]

    public init(
        id: String,
        placement: Int,
        level: Int,
        lastRound: Int,
        stageLabel: String? = nil,
        lpDiff: Int? = nil,
        queueLabelVI: String? = nil,
        compTitle: String,
        compId: String? = nil,
        teamCode: String? = nil,
        deepLink: String? = nil,
        boardGold: Int? = nil,
        units: [CloudPlayerMatchUnit]
    ) {
        self.id = id
        self.placement = placement
        self.level = level
        self.lastRound = lastRound
        self.stageLabel = stageLabel
        self.lpDiff = lpDiff
        self.queueLabelVI = queueLabelVI
        self.compTitle = compTitle
        self.compId = compId
        self.teamCode = teamCode
        self.deepLink = deepLink
        self.boardGold = boardGold
        self.units = units
    }
}

public struct CloudPlayerSeasonStats: Codable, Equatable, Sendable {
    public let games: Int
    public let avgPlace: Double
    public let top4Rate: Double
    public let winRate: Double

    enum CodingKeys: String, CodingKey {
        case games, sampleSize, avgPlace, top4Rate, winRate
    }

    public init(games: Int, avgPlace: Double, top4Rate: Double, winRate: Double) {
        self.games = games
        self.avgPlace = avgPlace
        self.top4Rate = top4Rate
        self.winRate = winRate
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let g = try c.decodeIfPresent(Int.self, forKey: .games) {
            self.games = g
        } else {
            self.games = (try c.decodeIfPresent(Int.self, forKey: .sampleSize)) ?? 0
        }
        self.avgPlace = (try c.decodeIfPresent(Double.self, forKey: .avgPlace)) ?? 4.5
        self.top4Rate = (try c.decodeIfPresent(Double.self, forKey: .top4Rate)) ?? 0
        self.winRate = (try c.decodeIfPresent(Double.self, forKey: .winRate)) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(games, forKey: .games)
        try c.encode(avgPlace, forKey: .avgPlace)
        try c.encode(top4Rate, forKey: .top4Rate)
        try c.encode(winRate, forKey: .winRate)
    }
}

public struct CloudRankStanding: Codable, Equatable, Sendable {
    public let rank: Int
    public let topPct: Double

    public init(rank: Int, topPct: Double) {
        self.rank = rank
        self.topPct = topPct
    }
}

public struct CloudPastSetRank: Codable, Equatable, Sendable, Identifiable {
    public var id: Int { setCode }
    public let setCode: Int
    public let setLabel: String
    public let tier: String
    public let lp: Int
    public let shortBadge: String
    public let emblemUrl: String?
    public let miniCrestUrl: String?

    public init(
        setCode: Int,
        setLabel: String,
        tier: String,
        lp: Int,
        shortBadge: String,
        emblemUrl: String? = nil,
        miniCrestUrl: String? = nil
    ) {
        self.setCode = setCode
        self.setLabel = setLabel
        self.tier = tier
        self.lp = lp
        self.shortBadge = shortBadge
        self.emblemUrl = emblemUrl
        self.miniCrestUrl = miniCrestUrl
    }
}

public struct CloudPlayerOTPComp: Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let games: Int
    public let pctOfRecent: Int
    public let avgPlace: Double

    public init(id: String, title: String, games: Int, pctOfRecent: Int, avgPlace: Double) {
        self.id = id
        self.title = title
        self.games = games
        self.pctOfRecent = pctOfRecent
        self.avgPlace = avgPlace
    }
}

public struct CloudPlayerProfile: Codable, Equatable, Sendable {
    public let schemaVer: Int?
    public let region: String
    public let source: String
    public let riotId: String
    public let gameName: String
    public let tagLine: String
    public let summonerIconUrl: String?
    public let tier: String
    public let lp: Int
    public let rankLabel: String
    public let rankShortBadge: String
    public let tierEmblemUrl: String?
    public let localRank: CloudRankStanding?
    public let pastSetRanks: [CloudPastSetRank]?
    public let seasonStats: CloudPlayerSeasonStats
    public let recentStats: CloudPlayerSeasonStats
    public let placementDist: [Int]?
    public let topUnits: [CloudTopUnitSummary]
    public let otpComp: CloudPlayerOTPComp?
    public let gpi: PostGameGPIScores?
    public let insightsVI: [String]
    public let matches: [CloudPlayerMatch]

    public init(
        schemaVer: Int? = 4,
        region: String,
        source: String,
        riotId: String,
        gameName: String,
        tagLine: String,
        summonerIconUrl: String? = nil,
        tier: String,
        lp: Int,
        rankLabel: String,
        rankShortBadge: String,
        tierEmblemUrl: String? = nil,
        localRank: CloudRankStanding? = nil,
        pastSetRanks: [CloudPastSetRank]? = nil,
        seasonStats: CloudPlayerSeasonStats,
        recentStats: CloudPlayerSeasonStats,
        placementDist: [Int]? = nil,
        topUnits: [CloudTopUnitSummary],
        otpComp: CloudPlayerOTPComp?,
        gpi: PostGameGPIScores?,
        insightsVI: [String],
        matches: [CloudPlayerMatch]
    ) {
        self.schemaVer = schemaVer
        self.region = region
        self.source = source
        self.riotId = riotId
        self.gameName = gameName
        self.tagLine = tagLine
        self.summonerIconUrl = summonerIconUrl
        self.tier = tier
        self.lp = lp
        self.rankLabel = rankLabel
        self.rankShortBadge = rankShortBadge
        self.tierEmblemUrl = tierEmblemUrl
        self.localRank = localRank
        self.pastSetRanks = pastSetRanks
        self.seasonStats = seasonStats
        self.recentStats = recentStats
        self.placementDist = placementDist
        self.topUnits = topUnits
        self.otpComp = otpComp
        self.gpi = gpi
        self.insightsVI = insightsVI
        self.matches = matches
    }
}

public struct CloudLeaderboardEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(rankNum)_\(riotId)" }
    public let rankNum: Int
    public let region: String
    public let gameName: String
    public let tagLine: String
    public let riotId: String
    public let tier: String
    public let lp: Int
    public let rankLabel: String
    public let rankShortBadge: String?
    public let rankEmblemUrl: String?
    public let games: Int
    public let top4Rate: Double
    public let winRate: Double
    public let patchGames: Int?
    public let patchTop4Rate: Double?
    public let patchWinRate: Double?
    public let topUnits: [CloudTopUnitSummary]

    public init(
        rankNum: Int,
        region: String,
        gameName: String,
        tagLine: String,
        riotId: String,
        tier: String,
        lp: Int,
        rankLabel: String,
        rankShortBadge: String? = nil,
        rankEmblemUrl: String? = nil,
        games: Int,
        top4Rate: Double,
        winRate: Double,
        patchGames: Int? = nil,
        patchTop4Rate: Double? = nil,
        patchWinRate: Double? = nil,
        topUnits: [CloudTopUnitSummary]
    ) {
        self.rankNum = rankNum
        self.region = region
        self.gameName = gameName
        self.tagLine = tagLine
        self.riotId = riotId
        self.tier = tier
        self.lp = lp
        self.rankLabel = rankLabel
        self.rankShortBadge = rankShortBadge
        self.rankEmblemUrl = rankEmblemUrl
        self.games = games
        self.top4Rate = top4Rate
        self.winRate = winRate
        self.patchGames = patchGames
        self.patchTop4Rate = patchTop4Rate
        self.patchWinRate = patchWinRate
        self.topUnits = topUnits
    }
}

public struct CloudLeaderboardResponse: Codable, Equatable, Sendable {
    public let schemaVer: Int?
    public let region: String
    public let source: String
    public let thresholds: [Int]?
    public let entries: [CloudLeaderboardEntry]

    public init(
        schemaVer: Int? = 4,
        region: String,
        source: String,
        thresholds: [Int]? = nil,
        entries: [CloudLeaderboardEntry]
    ) {
        self.schemaVer = schemaVer
        self.region = region
        self.source = source
        self.thresholds = thresholds
        self.entries = entries
    }
}

public enum LivePlayerCloudClient {
    private struct RegionInfo {
        let region: String
        let platform: String
        let trackerSlug: String
        let defaultTag: String
    }

    private static let regionInfos: [String: RegionInfo] = [
        "VN2": RegionInfo(region: "VN2", platform: "vn2", trackerSlug: "vn", defaultTag: "VN2"),
        "KR": RegionInfo(region: "KR", platform: "kr", trackerSlug: "kr", defaultTag: "KR1"),
        "TW2": RegionInfo(region: "TW2", platform: "tw2", trackerSlug: "tw", defaultTag: "TW2"),
        "SG2": RegionInfo(region: "SG2", platform: "sg2", trackerSlug: "sg", defaultTag: "SG2"),
        "NA1": RegionInfo(region: "NA1", platform: "na1", trackerSlug: "na", defaultTag: "NA1"),
        "EUW1": RegionInfo(region: "EUW1", platform: "euw1", trackerSlug: "euw", defaultTag: "EUW"),
        "JP1": RegionInfo(region: "JP1", platform: "jp1", trackerSlug: "jp", defaultTag: "JP1"),
        "OC1": RegionInfo(region: "OC1", platform: "oc1", trackerSlug: "oce", defaultTag: "OCE")
    ]

    private static func resolveRegion(_ raw: String) -> RegionInfo {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let hit = regionInfos[key] { return hit }
        switch key {
        case "VN", "SEA": return regionInfos["VN2"]!
        case "TW": return regionInfos["TW2"]!
        case "SG": return regionInfos["SG2"]!
        case "NA": return regionInfos["NA1"]!
        case "EUW": return regionInfos["EUW1"]!
        case "JP": return regionInfos["JP1"]!
        case "OCE": return regionInfos["OC1"]!
        default: return regionInfos["VN2"]!
        }
    }

    private static func roundToStageLabel(_ lastRound: Int) -> String {
        let r = max(1, lastRound)
        if r <= 4 { return "Stage 1-\(r)" }
        let stage = (r - 5) / 7 + 2
        let round = (r - 5) % 7 + 1
        return "Stage \(stage)-\(round)"
    }

    private static func splitRankedTier(_ rawTierAndDiv: String) -> (tier: String, rankDiv: String) {
        let raw = rawTierAndDiv.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if raw.isEmpty { return ("UNRANKED", "") }
        let parts = raw.split(whereSeparator: \.isWhitespace).map(String.init)
        let tier = parts.first ?? "UNRANKED"
        let isApex = (tier == "CHALLENGER" || tier == "GRANDMASTER" || tier == "MASTER")
        return (tier, isApex ? "" : (parts.dropFirst().first ?? ""))
    }

    private static func formatRankBadge(tier rawTier: String, rankDiv: String, lp: Int) -> (label: String, shortBadge: String) {
        let t = rawTier.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if t.isEmpty || t == "UNRANKED" {
            return ("Chưa xếp hạng", "UR")
        }
        let tierVI: [String: String] = [
            "CHALLENGER": "Thách Đấu", "GRANDMASTER": "Đại Cao Thủ", "MASTER": "Cao Thủ",
            "DIAMOND": "Kim Cương", "EMERALD": "Lục Bảo", "PLATINUM": "Bạch Kim",
            "GOLD": "Vàng", "SILVER": "Bạc", "BRONZE": "Đồng", "IRON": "Sắt"
        ]
        let shortMap: [String: String] = [
            "CHALLENGER": "TĐ", "GRANDMASTER": "ĐCT", "MASTER": "CT",
            "DIAMOND": "KC", "EMERALD": "LB", "PLATINUM": "BK",
            "GOLD": "V", "SILVER": "B", "BRONZE": "Đ", "IRON": "S"
        ]
        let isApex = (t == "CHALLENGER" || t == "GRANDMASTER" || t == "MASTER")
        let baseName = tierVI[t] ?? t
        let divStr = (!isApex && !rankDiv.isEmpty) ? " \(rankDiv)" : ""
        let label = "\(baseName)\(divStr) · \(lp) LP"
        let short = "\(shortMap[t] ?? String(t.prefix(2)))\(isApex ? "" : rankDiv) \(lp)"
            .trimmingCharacters(in: .whitespaces)
        return (label, short)
    }

    private static func parseRiotId(_ rawInput: String, defaultTag: String) -> (gameName: String, tagLine: String) {
        let clean = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hash = clean.lastIndex(of: "#"), hash > clean.startIndex, hash < clean.index(before: clean.endIndex) {
            let name = String(clean[..<hash]).trimmingCharacters(in: .whitespacesAndNewlines)
            let tag = String(clean[clean.index(after: hash)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            return (name, tag.isEmpty ? defaultTag : tag)
        }
        return (clean.replacingOccurrences(of: "#", with: "").trimmingCharacters(in: .whitespacesAndNewlines), defaultTag)
    }

    private static func cleanFallbackApiName(_ apiName: String) -> String {
        var s = apiName
        for prefix in ["DA_19_", "DA_18_", "DA_17_", "DA_", "TFT19_", "TFT_"] {
            if s.hasPrefix(prefix) { s = String(s.dropFirst(prefix.count)); break }
        }
        if s.hasSuffix("19") || s.hasSuffix("18") { s = String(s.dropLast(2)) }
        s = s.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? apiName : s
    }

    private static func isLikelySet19Api(_ apiName: String) -> Bool {
        let low = apiName.lowercased()
        return low.hasSuffix("19") || low.contains("_19_")
    }

    private static func browserRequest(url: URL, accept: String, timeout: TimeInterval) -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        req.setValue(accept, forHTTPHeaderField: "Accept")
        return req
    }

    private static func rankEmblemUrl(tier: String) -> String? {
        let low = tier.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let valid: Set<String> = ["iron", "bronze", "silver", "gold", "platinum", "emerald", "diamond", "master", "grandmaster", "challenger"]
        guard valid.contains(low) else { return nil }
        return "https://cdn.metatft.com/file/metatft/ranks/\(low).png"
    }

    private static func rankMiniCrestUrl(tier: String) -> String? {
        let low = tier.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let valid: Set<String> = ["iron", "bronze", "silver", "gold", "platinum", "emerald", "diamond", "master", "grandmaster", "challenger"]
        guard valid.contains(low) else { return nil }
        return "https://raw.communitydragon.org/latest/plugins/rcp-fe-lol-static-assets/global/default/images/ranked-mini-crests/\(low).svg"
    }

    private static func formatSetLabelVI(_ setCode: Int) -> String {
        guard setCode > 0 else { return "Mùa cũ" }
        if setCode % 10 == 5 { return "Mùa \(setCode / 10).5" }
        return "Mùa \(Int((Double(setCode) / 10.0).rounded()))"
    }

    public static func parseDirectSet19Stats2Payload(
        jsonData: Data,
        region: String,
        defaultGameName: String,
        defaultTagLine: String,
        isPureSet19: Bool = true,
        db: MetaDatabase? = nil
    ) throws -> CloudPlayerProfile {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        let initObj: [String: Any] = {
            if let props = root["props"] as? [String: Any],
               let pp = props["pageProps"] as? [String: Any],
               let initData = pp["initialData"] as? [String: Any] {
                return initData
            }
            return root
        }()

        guard let pInfo = initObj["playerInfo"] as? [String: Any],
              pInfo["puuid"] != nil else {
            throw NSError(domain: "TFTOverlayPlayer", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Không tìm thấy người chơi này trên máy chủ \(region)."
            ])
        }

        let regInfo = resolveRegion(region)
        let gameName = (pInfo["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? defaultGameName
        let tagLine = (pInfo["tag"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? defaultTagLine
        let profileIconId = (pInfo["profileIconId"] as? NSNumber)?.intValue ?? 29
        let summonerIconUrl = "https://raw.communitydragon.org/latest/plugins/rcp-be-lol-game-data/global/default/v1/profile-icons/\(profileIconId).jpg"

        let rankedArr = pInfo["rankedLeague"] as? [Any] ?? []
        let rankedStr = rankedArr.first as? String ?? ""
        let lp = (rankedArr.dropFirst().first as? NSNumber)?.intValue ?? 0
        let (tier, rankDiv) = splitRankedTier(rankedStr)
        let rankFmt = formatRankBadge(tier: tier, rankDiv: rankDiv, lp: lp)

        var unitByLower: [String: UnitRecord] = [:]
        var itemByLower: [String: (api: String, nameVI: String)] = [:]
        if let db {
            for u in db.snapshot.units { unitByLower[u.apiName.lowercased()] = u }
            for it in db.snapshot.items { itemByLower[it.apiName.lowercased()] = (it.apiName, it.nameVI) }
        }
        for comp in MetaDatabase.componentNameMap {
            if itemByLower[comp.api.lowercased()] == nil {
                itemByLower[comp.api.lowercased()] = (comp.api, comp.nameVI)
            }
        }

        let queueMap = initObj["queueSeasonStats"] as? [String: Any]
        let sStat = (queueMap?["1100"] as? [String: Any]) ?? (initObj["seasonStats"] as? [String: Any]) ?? [:]
        let playedS19: Bool = {
            if isPureSet19 { return true }
            if let setsRanks = pInfo["setsRanks"] as? [[String: Any]] {
                return setsRanks.contains { ($0["set"] as? NSNumber)?.intValue == 190 && (($0["played"] as? Bool) ?? false) }
            }
            return true
        }()
        let seasonGames = playedS19 ? ((sStat["games"] as? NSNumber)?.intValue ?? 0) : 0
        let seasonAvg = playedS19 && seasonGames > 0 ? ((sStat["avgPlace"] as? NSNumber)?.doubleValue ?? 4.5) : 0.0
        let seasonTop4 = playedS19 && seasonGames > 0 ? ((((sStat["top4"] as? NSNumber)?.doubleValue ?? 0) / Double(seasonGames)) * 1000.0).rounded() / 10.0 : 0.0
        let seasonWin = playedS19 && seasonGames > 0 ? ((((sStat["win"] as? NSNumber)?.doubleValue ?? 0) / Double(seasonGames)) * 1000.0).rounded() / 10.0 : 0.0

        let rawMatches = (initObj["matches"] as? [[String: Any]]) ?? []
        var placementDist = [0, 0, 0, 0, 0, 0, 0, 0]
        var unitStatsMap: [String: (summary: CloudTopUnitSummary, games: Int, top4: Int, placeSum: Int)] = [:]
        var compMatchCounts: [String: (comp: MetaCompRecord, games: Int, placeSum: Int)] = [:]
        var parsedMatches: [CloudPlayerMatch] = []

        var totalPlace = 0
        var top4Count = 0
        var winCount = 0
        var totalLevel = 0.0
        var lv8Count = 0.0
        var totalRound = 0.0
        var twoStarSum = 0.0
        var fullItemCarries = 0.0

        let queueLabelsVI: [Int: String] = [1100: "Xếp Hạng", 1160: "Cặp Đôi", 1090: "Đấu Thường", 1130: "Xúc Xắc"]

        for raw in rawMatches {
            let info = (raw["info"] as? [String: Any]) ?? [:]
            let rawUnits = (info["units"] as? [[String: Any]]) ?? []
            let patchVal = (raw["patch"] as? NSNumber)?.intValue ?? 0

            var mappedUnits: [CloudPlayerMatchUnit] = []
            var hasSet19Unit = false
            for ru in rawUnits {
                let rawApi = (ru["id"] as? String) ?? (ru["character_id"] as? String) ?? (ru["apiName"] as? String) ?? ""
                guard !rawApi.isEmpty else { continue }
                let low = rawApi.lowercased()
                let rec = unitByLower[low]
                if rec != nil || isLikelySet19Api(rawApi) { hasSet19Unit = true }

                let rawItems = (ru["items2"] as? [String]).flatMap { $0.isEmpty ? nil : $0 } ?? (ru["items"] as? [String]) ?? []
                let mappedItems: [CloudPlayerMatchItem] = rawItems.map { itApi in
                    let itLow = itApi.lowercased()
                    let itName = itemByLower[itLow]?.nameVI ?? cleanFallbackApiName(itApi)
                    return CloudPlayerMatchItem(
                        apiName: itemByLower[itLow]?.api ?? itApi,
                        nameVI: itName,
                        iconUrl: "https://cdn.metatft.com/file/metatft/items/\(itLow).png"
                    )
                }

                mappedUnits.append(CloudPlayerMatchUnit(
                    apiName: rec?.apiName ?? rawApi,
                    nameVI: rec?.nameVI ?? cleanFallbackApiName(rawApi),
                    cost: rec?.cost ?? 1,
                    tier: (ru["tier"] as? NSNumber)?.intValue ?? 1,
                    iconUrl: "https://cdn.metatft.com/file/metatft/champions/\((rec?.apiName ?? rawApi).lowercased()).png",
                    items: mappedItems
                ))
            }

            let isSet19 = patchVal >= 16240 || hasSet19Unit
            guard isSet19 else { continue }
            if parsedMatches.count >= 200 { break }

            mappedUnits.sort { lhs, rhs in
                if lhs.items.count != rhs.items.count { return lhs.items.count > rhs.items.count }
                if lhs.tier != rhs.tier { return lhs.tier > rhs.tier }
                return lhs.cost > rhs.cost
            }

            let placement = min(8, max(1, (info["placement"] as? NSNumber)?.intValue ?? 4))
            placementDist[placement - 1] += 1
            totalPlace += placement
            if placement <= 4 { top4Count += 1 }
            if placement == 1 { winCount += 1 }

            let matchBoardGold = mappedUnits.reduce(0) { sum, u in
                let mult = u.tier >= 3 ? 9 : (u.tier == 2 ? 3 : 1)
                return sum + max(1, u.cost) * mult
            }

            let level = (info["level"] as? NSNumber)?.intValue ?? 8
            totalLevel += Double(level)
            if level >= 8 { lv8Count += 1.0 }
            let lastRound = (info["lastRound"] as? NSNumber)?.intValue ?? 30
            totalRound += Double(lastRound)

            var matchStars = 0
            var maxItemsOnUnit = 0
            var boardUnitLowers: Set<String> = []
            for mu in mappedUnits {
                if mu.tier >= 2 { matchStars += 1 }
                if mu.items.count > maxItemsOnUnit { maxItemsOnUnit = mu.items.count }
                let low = mu.apiName.lowercased()
                boardUnitLowers.insert(low)
                if unitByLower[low] != nil || isLikelySet19Api(mu.apiName) {
                    var prev = unitStatsMap[low] ?? (
                        CloudTopUnitSummary(apiName: mu.apiName, nameVI: mu.nameVI, cost: mu.cost, iconUrl: mu.iconUrl, games: 0, avgPlace: 4.5, top4Rate: 50.0),
                        0, 0, 0
                    )
                    prev.games += 1
                    prev.placeSum += placement
                    if placement <= 4 { prev.top4 += 1 }
                    unitStatsMap[low] = prev
                }
            }
            twoStarSum += Double(matchStars)
            if maxItemsOnUnit >= 3 { fullItemCarries += 1.0 }

            var matchedComp: MetaCompRecord? = nil
            var bestScore = 0.0
            if let comps = db?.snapshot.comps {
                for comp in comps where !comp.unitApis.isEmpty {
                    let overlap = comp.unitApis.reduce(0) { $0 + (boardUnitLowers.contains($1.lowercased()) ? 1 : 0) }
                    let ratio = Double(overlap) / Double(max(4, comp.unitApis.count))
                    let sc = Double(overlap) * 10.0 + ratio * 15.0
                    if overlap >= 4 && sc > bestScore {
                        bestScore = sc
                        matchedComp = comp
                    }
                }
            }
            if let mc = matchedComp {
                var prevC = compMatchCounts[mc.id] ?? (mc, 0, 0)
                prevC.games += 1
                prevC.placeSum += placement
                compMatchCounts[mc.id] = prevC
            }

            let plannerUnits = mappedUnits.compactMap { unitByLower[$0.apiName.lowercased()] }.filter { !$0.code.isEmpty }
            let teamCode: String? = (db != nil && !plannerUnits.isEmpty)
                ? TeamCodeCodec.encode(unitApis: Array(plannerUnits.prefix(10)).map(\.apiName), snapshot: db!.snapshot)
                : nil
            let compTitle = matchedComp?.title ?? (mappedUnits.first.map { "Bài \($0.nameVI)" } ?? "Đội hình linh hoạt")
            let deepLink: String? = matchedComp.map { "tftoverlay://pin?comp=\($0.id)" } ?? teamCode.map { "tftoverlay://code?code=\($0)" }
            let qId = (raw["queueId"] as? NSNumber)?.intValue ?? 1100
            let lpDiff = (raw["lpDiff"] as? NSNumber)?.intValue

            parsedMatches.append(CloudPlayerMatch(
                id: (raw["id"] as? String) ?? UUID().uuidString,
                placement: placement,
                level: level,
                lastRound: lastRound,
                stageLabel: roundToStageLabel(lastRound),
                lpDiff: lpDiff,
                queueLabelVI: queueLabelsVI[qId] ?? "ĐTCL",
                compTitle: compTitle,
                compId: matchedComp?.id,
                teamCode: teamCode,
                deepLink: deepLink,
                boardGold: matchBoardGold,
                units: mappedUnits
            ))
        }

        let sample = Double(max(1, parsedMatches.count))
        let allParsedAvg = parsedMatches.isEmpty ? 0.0 : ((Double(totalPlace) / sample) * 100.0).rounded() / 100.0
        let allParsedTop4 = parsedMatches.isEmpty ? 0.0 : ((Double(top4Count) / sample) * 1000.0).rounded() / 10.0
        let allParsedWin = parsedMatches.isEmpty ? 0.0 : ((Double(winCount) / sample) * 1000.0).rounded() / 10.0

        let recentSlice = Array(parsedMatches.prefix(20))
        let recentDenom = Double(max(1, recentSlice.count))
        let recentAvg = recentSlice.isEmpty ? seasonAvg : ((Double(recentSlice.reduce(0) { $0 + $1.placement }) / recentDenom) * 100.0).rounded() / 100.0
        let recentTop4 = recentSlice.isEmpty ? seasonTop4 : ((Double(recentSlice.filter { $0.placement <= 4 }.count) / recentDenom) * 1000.0).rounded() / 10.0
        let recentWin = recentSlice.isEmpty ? seasonWin : ((Double(recentSlice.filter { $0.placement == 1 }.count) / recentDenom) * 1000.0).rounded() / 10.0

        let effectiveSeasonGames = seasonGames > 0 ? seasonGames : parsedMatches.count
        let effectiveSeasonAvg = seasonAvg > 0 ? ((seasonAvg * 100.0).rounded() / 100.0) : allParsedAvg
        let effectiveSeasonTop4 = seasonGames > 0 ? seasonTop4 : allParsedTop4
        let effectiveSeasonWin = seasonGames > 0 ? seasonWin : allParsedWin

        let localRank: CloudRankStanding? = {
            guard let lr = pInfo["localRank"] as? [Any],
                  let rankNum = (lr.first as? NSNumber)?.intValue, rankNum > 0 else { return nil }
            let pctRaw = (lr.dropFirst().first as? NSNumber)?.doubleValue ?? 0
            let pctVal = pctRaw > 0 ? ((pctRaw * 100.0 * 1000.0).rounded() / 1000.0) : 0.0
            return CloudRankStanding(rank: rankNum, topPct: pctVal)
        }()

        let pastSetRanks: [CloudPastSetRank] = ((pInfo["setsRanks"] as? [[String: Any]]) ?? [])
            .compactMap { s in
                if let played = s["played"] as? Bool, !played { return nil }
                guard let ranked = s["ranked"] as? [Any], !ranked.isEmpty else { return nil }
                let startsWithTs = (ranked.first as? NSNumber) != nil || ((ranked.first as? String).flatMap(Int.init) ?? 0) > 10_000_000
                guard let rawTier = (startsWithTs ? ranked.dropFirst().first : ranked.first) as? String,
                      !rawTier.isEmpty else { return nil }
                let setCode = (s["set"] as? NSNumber)?.intValue ?? 0
                let (sTier, sDiv) = splitRankedTier(rawTier)
                let sLp = ((startsWithTs ? ranked.dropFirst(2).first : ranked.dropFirst().first) as? NSNumber)?.intValue ?? 0
                let fmt = formatRankBadge(tier: sTier, rankDiv: sDiv, lp: sLp)
                return CloudPastSetRank(
                    setCode: setCode,
                    setLabel: formatSetLabelVI(setCode),
                    tier: sTier,
                    lp: sLp,
                    shortBadge: fmt.shortBadge,
                    emblemUrl: rankEmblemUrl(tier: sTier),
                    miniCrestUrl: rankMiniCrestUrl(tier: sTier)
                )
            }
            .sorted { $0.setCode > $1.setCode }
            .prefix(8)
            .map { $0 }

        let topUnits = unitStatsMap.values
            .sorted { lhs, rhs in
                if lhs.games != rhs.games { return lhs.games > rhs.games }
                return (Double(lhs.placeSum) / Double(lhs.games)) < (Double(rhs.placeSum) / Double(rhs.games))
            }
            .prefix(15)
            .map { entry in
                let avg = ((Double(entry.placeSum) / Double(entry.games)) * 100.0).rounded() / 100.0
                let t4 = ((Double(entry.top4) / Double(entry.games)) * 1000.0).rounded() / 10.0
                return CloudTopUnitSummary(
                    apiName: entry.summary.apiName,
                    nameVI: entry.summary.nameVI,
                    cost: entry.summary.cost,
                    iconUrl: entry.summary.iconUrl,
                    games: entry.games,
                    avgPlace: avg,
                    top4Rate: t4
                )
            }

        let sortedComps = compMatchCounts.values.sorted { $0.games > $1.games }
        let otpComp: CloudPlayerOTPComp? = sortedComps.first.flatMap { best in
            let pct = Int((Double(best.games) / sample * 100.0).rounded())
            guard best.games >= 3 || pct >= 30 else { return nil }
            let avg = ((Double(best.placeSum) / Double(best.games)) * 100.0).rounded() / 100.0
            return CloudPlayerOTPComp(id: best.comp.id, title: best.comp.title, games: best.games, pctOfRecent: pct, avgPlace: avg)
        }

        func clamp(_ v: Double) -> Int { max(20, min(99, Int(v.rounded()))) }
        let econ = clamp(45 + (lv8Count / sample) * 42 + max(0, (totalLevel / sample) - 7.5) * 10)
        let tempo = clamp(40 + (effectiveSeasonTop4 / 100.0) * 48 + (effectiveSeasonWin / 100.0) * 12)
        let item = clamp(42 + (fullItemCarries / sample) * 45 + (5.2 - min(5.2, effectiveSeasonAvg > 0 ? effectiveSeasonAvg : 4.5)) * 8)
        let upg = clamp(38 + min(8, twoStarSum / sample) * 6.5 + (effectiveSeasonWin / 100.0) * 14)
        let surv = clamp(35 + min(38, totalRound / sample) * 1.15 + (effectiveSeasonTop4 / 100.0) * 20)
        let gpi = PostGameGPIScores(
            overall: (econ + tempo + item + upg + surv) / 5,
            economy: econ,
            tempo: tempo,
            itemization: item,
            upgrade: upg,
            survivability: surv
        )

        var insights: [String] = []
        if let otp = otpComp {
            insights.append("🎯 Hay đánh tủ bài \"\(otp.title)\" (\(otp.games)/\(parsedMatches.count) trận Mùa 19 · TB #\(String(format: "%.2f", otp.avgPlace))).")
        }
        if !parsedMatches.isEmpty {
            insights.append("📊 Cả Mùa 19 (\(effectiveSeasonGames)T): TB #\(String(format: "%.2f", effectiveSeasonAvg)) · Top 4 \(String(format: "%.1f", effectiveSeasonTop4))% · Thắng \(String(format: "%.1f", effectiveSeasonWin))%.")
        } else {
            insights.append("ℹ️ Tài khoản này chưa có trận ĐTCL Mùa 19 nào được ghi nhận gần đây.")
        }

        return CloudPlayerProfile(
            schemaVer: 4,
            region: regInfo.region,
            source: "Set 19 Live Tracker (On-Device)",
            riotId: "\(gameName)#\(tagLine)",
            gameName: gameName,
            tagLine: tagLine,
            summonerIconUrl: summonerIconUrl,
            tier: tier,
            lp: lp,
            rankLabel: rankFmt.label,
            rankShortBadge: rankFmt.shortBadge,
            tierEmblemUrl: rankEmblemUrl(tier: tier),
            localRank: localRank,
            pastSetRanks: pastSetRanks,
            seasonStats: CloudPlayerSeasonStats(games: effectiveSeasonGames, avgPlace: effectiveSeasonAvg, top4Rate: effectiveSeasonTop4, winRate: effectiveSeasonWin),
            recentStats: CloudPlayerSeasonStats(games: recentSlice.count, avgPlace: recentAvg, top4Rate: recentTop4, winRate: recentWin),
            placementDist: placementDist,
            topUnits: Array(topUnits),
            otpComp: otpComp,
            gpi: gpi,
            insightsVI: insights,
            matches: parsedMatches
        )
    }

    public static func parseDirectLeaderboardNextData(
        htmlData: Data,
        region: String,
        limit: Int = 80,
        db: MetaDatabase? = nil
    ) throws -> CloudLeaderboardResponse {
        guard let html = String(data: htmlData, encoding: .utf8),
              let markerRange = html.range(of: #"<script id="__NEXT_DATA__"[^>]*>"#, options: .regularExpression),
              let closeRange = html[markerRange.upperBound...].range(of: "</script>") else {
            throw URLError(.cannotParseResponse)
        }
        let jsonStr = String(html[markerRange.upperBound..<closeRange.lowerBound])
        guard let jsonData = jsonStr.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let props = root["props"] as? [String: Any],
              let pp = props["pageProps"] as? [String: Any],
              let dataObj = pp["data"] as? [String: Any],
              let rawEntries = dataObj["entries"] as? [[String: Any]] else {
            throw URLError(.cannotParseResponse)
        }

        let regInfo = resolveRegion(region)
        var unitByLower: [String: UnitRecord] = [:]
        if let db {
            for u in db.snapshot.units { unitByLower[u.apiName.lowercased()] = u }
        }

        let rawThresholds = (dataObj["thresholds"] as? [NSNumber])?.map(\.intValue)
        let entries: [CloudLeaderboardEntry] = rawEntries.prefix(max(10, min(200, limit))).enumerated().map { idx, e in
            let gName = (e["playerName"] as? String) ?? ""
            let tag = (e["tag"] as? String) ?? regInfo.defaultTag
            let rArr = e["rank"] as? [Any] ?? []
            let (tier, div) = splitRankedTier(rArr.first as? String ?? "")
            let lp = (rArr.dropFirst().first as? NSNumber)?.intValue ?? 0
            let fmt = formatRankBadge(tier: tier, rankDiv: div, lp: lp)
            let games = (e["games"] as? NSNumber)?.intValue ?? 0
            let top4 = (e["top4"] as? NSNumber)?.intValue ?? 0
            let won = (e["won"] as? NSNumber)?.intValue ?? 0
            let t4Rate = games > 0 ? ((Double(top4) / Double(games)) * 1000.0).rounded() / 10.0 : 0.0
            let wRate = games > 0 ? ((Double(won) / Double(games)) * 1000.0).rounded() / 10.0 : 0.0
            let pGames = (e["patchGames"] as? NSNumber)?.intValue ?? 0
            let pTop4 = (e["patchTop4"] as? NSNumber)?.intValue ?? 0
            let pWon = (e["patchWon"] as? NSNumber)?.intValue ?? 0
            let pT4Rate = pGames > 0 ? ((Double(pTop4) / Double(pGames)) * 1000.0).rounded() / 10.0 : 0.0
            let pWRate = pGames > 0 ? ((Double(pWon) / Double(pGames)) * 1000.0).rounded() / 10.0 : 0.0
            let rawUnits = (e["mostPlayedUnits"] as? [String]) ?? (e["patchMostPlayedUnits"] as? [String]) ?? []
            let topUnits: [CloudTopUnitSummary] = rawUnits.prefix(4).map { rawApi in
                let rec = unitByLower[rawApi.lowercased()]
                return CloudTopUnitSummary(
                    apiName: rec?.apiName ?? rawApi,
                    nameVI: rec?.nameVI ?? cleanFallbackApiName(rawApi),
                    cost: rec?.cost ?? 1,
                    iconUrl: "https://cdn.metatft.com/file/metatft/champions/\((rec?.apiName ?? rawApi).lowercased()).png",
                    games: nil, avgPlace: nil, top4Rate: nil
                )
            }
            return CloudLeaderboardEntry(
                rankNum: ((e["num"] as? NSNumber)?.intValue ?? idx) + 1,
                region: regInfo.region,
                gameName: gName,
                tagLine: tag,
                riotId: "\(gName)#\(tag)",
                tier: tier,
                lp: lp,
                rankLabel: fmt.label,
                rankShortBadge: fmt.shortBadge,
                rankEmblemUrl: rankEmblemUrl(tier: tier),
                games: games,
                top4Rate: t4Rate,
                winRate: wRate,
                patchGames: pGames,
                patchTop4Rate: pT4Rate,
                patchWinRate: pWRate,
                topUnits: topUnits
            )
        }

        return CloudLeaderboardResponse(
            schemaVer: 4,
            region: regInfo.region,
            source: "Live Tracker Engine (On-Device)",
            thresholds: rawThresholds,
            entries: entries
        )
    }

    public static func scoutLobby(
        region: String,
        players: [LiveLogPlayerEntry],
        serverURL: String,
        db: MetaDatabase? = nil
    ) async throws -> ScoutedLobbyResponse {
        let base = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if let url = URL(string: "\(base)/api/players/lobby-scout") {
            struct ReqBody: Encodable {
                struct Item: Encodable { let gameName: String; let tagLine: String }
                let region: String
                let players: [Item]
            }
            var req = URLRequest(url: url, timeoutInterval: 6)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONEncoder().encode(ReqBody(
                region: region,
                players: players.map { ReqBody.Item(gameName: $0.gameName, tagLine: $0.tagLine) }
            ))
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let decoded = try? JSONDecoder().decode(ScoutedLobbyResponse.self, from: data) {
                return decoded
            }
        }

        // Direct on-device parallel fallback
        var results: [ScoutedLobbyPlayer] = []
        await withTaskGroup(of: (Int, ScoutedLobbyPlayer).self) { group in
            for (idx, p) in players.prefix(8).enumerated() {
                group.addTask {
                    if let prof = try? await lookupPlayer(region: region, riotId: p.riotId, serverURL: "", db: db) {
                        let avgP = prof.recentStats.avgPlace
                        let top4 = prof.recentStats.top4Rate
                        let threat = (prof.otpComp != nil || (prof.recentStats.games > 0 && (avgP <= 3.75 || top4 >= 62))) ? "high" : (avgP <= 4.3 ? "medium" : "normal")
                        return (idx, ScoutedLobbyPlayer(
                            found: true, riotId: prof.riotId, gameName: prof.gameName, tagLine: prof.tagLine,
                            tier: prof.tier, rankLabel: prof.rankLabel, rankShortBadge: prof.rankShortBadge,
                            games: prof.seasonStats.games, avgPlace: avgP, top4Rate: top4,
                            otpCompId: prof.otpComp?.id, otpCompTitle: prof.otpComp?.title,
                            topUnits: Array(prof.topUnits.prefix(3)), threatLevel: threat
                        ))
                    }
                    return (idx, ScoutedLobbyPlayer(
                        found: false, riotId: p.riotId, gameName: p.gameName, tagLine: p.tagLine,
                        tier: "UNRANKED", rankLabel: "Chưa có dữ liệu", rankShortBadge: "—",
                        games: 0, avgPlace: nil, top4Rate: nil, otpCompId: nil, otpCompTitle: nil,
                        topUnits: [], threatLevel: "normal"
                    ))
                }
            }
            var indexed: [(Int, ScoutedLobbyPlayer)] = []
            for await item in group { indexed.append(item) }
            results = indexed.sorted { $0.0 < $1.0 }.map(\.1)
        }
        return ScoutedLobbyResponse(region: region.uppercased(), scoutedAt: ISO8601DateFormatter().string(from: Date()), players: results)
    }

    public static func lookupPlayer(
        region: String,
        riotId: String,
        serverURL: String,
        forceRefresh: Bool = false,
        db: MetaDatabase? = nil
    ) async throws -> CloudPlayerProfile {
        let base = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if !base.isEmpty {
            var comps = URLComponents(string: "\(base)/api/players/lookup")
            comps?.queryItems = [
                URLQueryItem(name: "region", value: region),
                URLQueryItem(name: "riotId", value: riotId),
                URLQueryItem(name: "refresh", value: forceRefresh ? "1" : "0")
            ]
            if let url = comps?.url {
                let req = URLRequest(url: url, timeoutInterval: 5.5)
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse {
                    if (200...299).contains(http.statusCode),
                       let decoded = try? JSONDecoder().decode(CloudPlayerProfile.self, from: data),
                       (decoded.schemaVer ?? 0) >= 4 {
                        return decoded
                    }
                    if http.statusCode == 404 {
                        let errObj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
                        throw NSError(domain: "TFTOverlayPlayer", code: 404, userInfo: [
                            NSLocalizedDescriptionKey: errObj ?? "Không tìm thấy người chơi này."
                        ])
                    }
                }
            }
        }

        // Direct Set 19 Engine on-device (prevents Set 18 pollution even when remote server is outdated or offline)
        let reg = resolveRegion(region)
        let parsed = parseRiotId(riotId, defaultTag: reg.defaultTag)
        guard !parsed.gameName.isEmpty else {
            throw NSError(domain: "TFTOverlayPlayer", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Vui lòng nhập Tên Riot ID (VD: SSC Inusaki#giang)."
            ])
        }

        let encName = parsed.gameName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? parsed.gameName
        let encTag = parsed.tagLine.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? parsed.tagLine

        if let s19Url = URL(string: "https://ap.tft.tools/player/stats2/\(reg.platform)/\(encName)/\(encTag)/190/1000"),
           let (s19Data, s19Resp) = try? await URLSession.shared.data(for: browserRequest(url: s19Url, accept: "application/json", timeout: 14)),
           let s19Http = s19Resp as? HTTPURLResponse {
            if s19Http.statusCode == 200,
               let profile = try? parseDirectSet19Stats2Payload(
                   jsonData: s19Data, region: reg.region, defaultGameName: parsed.gameName, defaultTagLine: parsed.tagLine, isPureSet19: true, db: db
               ) {
                return profile
            }
            if s19Http.statusCode == 404,
               let errJson = try? JSONSerialization.jsonObject(with: s19Data) as? [String: Any],
               (errJson["status"] as? NSNumber)?.intValue == 404 {
                throw NSError(domain: "TFTOverlayPlayer", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "Không tìm thấy người chơi \"\(parsed.gameName)#\(parsed.tagLine)\" trên máy chủ \(reg.region)."
                ])
            }
        }

        // SSR fallback (extract __NEXT_DATA__ and still strictly filter to Set 19 matches)
        guard let ssrUrl = URL(string: "https://tactics.tools/player/\(reg.trackerSlug)/\(encName)/\(encTag)") else {
            throw URLError(.badURL)
        }
        let (ssrData, ssrResp) = try await URLSession.shared.data(for: browserRequest(url: ssrUrl, accept: "text/html,application/xhtml+xml", timeout: 12))
        if let http = ssrResp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        guard let html = String(data: ssrData, encoding: .utf8),
              let markerRange = html.range(of: #"<script id="__NEXT_DATA__"[^>]*>"#, options: .regularExpression),
              let closeRange = html[markerRange.upperBound...].range(of: "</script>"),
              let nextData = String(html[markerRange.upperBound..<closeRange.lowerBound]).data(using: .utf8) else {
            throw URLError(.cannotParseResponse)
        }
        return try parseDirectSet19Stats2Payload(
            jsonData: nextData, region: reg.region, defaultGameName: parsed.gameName, defaultTagLine: parsed.tagLine, isPureSet19: false, db: db
        )
    }

    public static func fetchLeaderboard(
        region: String = "VN2",
        limit: Int = 80,
        serverURL: String,
        forceRefresh: Bool = false,
        db: MetaDatabase? = nil
    ) async throws -> CloudLeaderboardResponse {
        let base = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if !base.isEmpty {
            var comps = URLComponents(string: "\(base)/api/players/leaderboard")
            comps?.queryItems = [
                URLQueryItem(name: "region", value: region),
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "refresh", value: forceRefresh ? "1" : "0")
            ]
            if let url = comps?.url {
                let req = URLRequest(url: url, timeoutInterval: 5.5)
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse,
                   (200...299).contains(http.statusCode),
                   let decoded = try? JSONDecoder().decode(CloudLeaderboardResponse.self, from: data),
                   (decoded.schemaVer ?? 0) >= 4 {
                    return decoded
                }
            }
        }

        // Direct on-device BXH fallback
        let reg = resolveRegion(region)
        guard let url = URL(string: "https://tactics.tools/leaderboards/\(reg.trackerSlug)") else {
            throw URLError(.badURL)
        }
        let (data, resp) = try await URLSession.shared.data(for: browserRequest(url: url, accept: "text/html,application/xhtml+xml", timeout: 12))
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try parseDirectLeaderboardNextData(htmlData: data, region: reg.region, limit: limit, db: db)
    }
}
