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
    public let compTitle: String
    public let compId: String?
    public let teamCode: String?
    public let deepLink: String?
    public let units: [CloudPlayerMatchUnit]
}

public struct CloudPlayerSeasonStats: Codable, Equatable, Sendable {
    public let games: Int
    public let avgPlace: Double
    public let top4Rate: Double
    public let winRate: Double
}

public struct CloudPlayerOTPComp: Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let games: Int
    public let pctOfRecent: Int
    public let avgPlace: Double
}

public struct CloudPlayerProfile: Codable, Equatable, Sendable {
    public let region: String
    public let source: String
    public let riotId: String
    public let gameName: String
    public let tagLine: String
    public let tier: String
    public let lp: Int
    public let rankLabel: String
    public let rankShortBadge: String
    public let seasonStats: CloudPlayerSeasonStats
    public let recentStats: CloudPlayerSeasonStats
    public let topUnits: [CloudTopUnitSummary]
    public let otpComp: CloudPlayerOTPComp?
    public let gpi: PostGameGPIScores?
    public let insightsVI: [String]
    public let matches: [CloudPlayerMatch]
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
    public let games: Int
    public let top4Rate: Double
    public let winRate: Double
    public let topUnits: [CloudTopUnitSummary]
}

public struct CloudLeaderboardResponse: Codable, Equatable, Sendable {
    public let region: String
    public let source: String
    public let entries: [CloudLeaderboardEntry]
}

public enum LivePlayerCloudClient {
    public static func scoutLobby(
        region: String,
        players: [LiveLogPlayerEntry],
        serverURL: String
    ) async throws -> ScoutedLobbyResponse {
        let base = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(base)/api/players/lobby-scout") else {
            throw URLError(.badURL)
        }
        struct ReqBody: Encodable {
            struct Item: Encodable { let gameName: String; let tagLine: String }
            let region: String
            let players: [Item]
        }
        var req = URLRequest(url: url, timeoutInterval: 18)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(ReqBody(
            region: region,
            players: players.map { ReqBody.Item(gameName: $0.gameName, tagLine: $0.tagLine) }
        ))
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(ScoutedLobbyResponse.self, from: data)
    }

    public static func lookupPlayer(
        region: String,
        riotId: String,
        serverURL: String,
        forceRefresh: Bool = false
    ) async throws -> CloudPlayerProfile {
        let base = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        var comps = URLComponents(string: "\(base)/api/players/lookup")
        comps?.queryItems = [
            URLQueryItem(name: "region", value: region),
            URLQueryItem(name: "riotId", value: riotId),
            URLQueryItem(name: "refresh", value: forceRefresh ? "1" : "0")
        ]
        guard let url = comps?.url else { throw URLError(.badURL) }
        let (data, resp) = try await URLSession.shared.data(from: url)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let errObj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw NSError(domain: "TFTOverlayPlayer", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: errObj ?? "Không tìm thấy người chơi này."
            ])
        }
        return try JSONDecoder().decode(CloudPlayerProfile.self, from: data)
    }

    public static func fetchLeaderboard(
        region: String = "VN2",
        limit: Int = 40,
        serverURL: String
    ) async throws -> CloudLeaderboardResponse {
        let base = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        var comps = URLComponents(string: "\(base)/api/players/leaderboard")
        comps?.queryItems = [
            URLQueryItem(name: "region", value: region),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        guard let url = comps?.url else { throw URLError(.badURL) }
        let (data, resp) = try await URLSession.shared.data(from: url)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(CloudLeaderboardResponse.self, from: data)
    }
}
