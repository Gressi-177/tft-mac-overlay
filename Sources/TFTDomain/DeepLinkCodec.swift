import Foundation

public enum DeepLinkAction: Equatable, Sendable {
    case pinComp(id: String)
    case importPlaybook(UserPlaybook)
    case importTeamCode(title: String, code: String, playstyle: PlaystyleKind)
}

/// Parses and encodes `tftoverlay://` deep-link URLs for 1-click Web -> macOS Overlay synchronization.
public enum DeepLinkCodec {
    private struct WireImportPayload: Codable {
        var id: String?
        var t: String?
        var title: String?
        var p: String?
        var playstyle: String?
        var n: String?
        var notes: String?
        var u: [WireCompactSlot]?
        var slots: [WireObjectSlot]?
        var stages: WireStages?
    }

    private struct WireCompactSlot: Codable {
        let row: Int
        let col: Int
        let apiName: String
        let star: Int
        let isCore: Bool
        let items: [String]

        init(row: Int, col: Int, apiName: String, star: Int, isCore: Bool, items: [String]) {
            self.row = row
            self.col = col
            self.apiName = apiName
            self.star = star
            self.isCore = isCore
            self.items = items
        }

        init(from decoder: Decoder) throws {
            var arr = try decoder.unkeyedContainer()
            row = (try? arr.decode(Int.self)) ?? 0
            col = (try? arr.decode(Int.self)) ?? 0
            apiName = (try? arr.decode(String.self)) ?? ""
            star = (try? arr.decode(Int.self)) ?? 1
            let coreInt = (try? arr.decode(Int.self)) ?? 0
            isCore = coreInt != 0
            items = (try? arr.decode([String].self)) ?? []
        }

        func encode(to encoder: Encoder) throws {
            var arr = encoder.unkeyedContainer()
            try arr.encode(row)
            try arr.encode(col)
            try arr.encode(apiName)
            try arr.encode(star)
            try arr.encode(isCore ? 1 : 0)
            try arr.encode(items)
        }
    }

    private struct WireObjectSlot: Codable {
        let row: Int
        let col: Int
        let apiName: String
        let star: Int?
        let isCore: Bool?
        let items: [String]?
    }

    private struct WireStages: Codable {
        let early: [WireObjectSlot]?
        let mid: [WireObjectSlot]?
    }

    public static func parse(_ url: URL, snapshot: MetaSnapshot) -> DeepLinkAction? {
        guard url.scheme?.lowercased() == "tftoverlay" else { return nil }
        let host = (url.host ?? "").lowercased()
        let pathParts = url.pathComponents.filter { $0 != "/" }
        let actionName = host.isEmpty ? (pathParts.first?.lowercased() ?? "") : host
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = comps?.queryItems ?? []

        func param(_ name: String) -> String? {
            queryItems.first(where: { $0.name.lowercased() == name.lowercased() })?.value
        }

        if actionName == "pin" {
            guard let compId = param("comp")?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !compId.isEmpty else {
                return nil
            }
            return .pinComp(id: compId)
        }

        if actionName == "code" {
            guard let rawCode = param("code")?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawCode.isEmpty else {
                return nil
            }
            let title = param("title")?.trimmingCharacters(in: .whitespacesAndNewlines)
            let style = mapPlaystyle(param("style"))
            return .importTeamCode(
                title: (title?.isEmpty == false) ? title! : "Đội Hình Từ Web",
                code: rawCode,
                playstyle: style
            )
        }

        if actionName == "import" {
            guard let rawPayload = param("payload"),
                  let jsonData = decodeBase64Flexible(rawPayload),
                  let wire = try? JSONDecoder().decode(WireImportPayload.self, from: jsonData) else {
                return nil
            }
            return .importPlaybook(buildPlaybook(from: wire, snapshot: snapshot))
        }

        return nil
    }

    public static func encodePlaybookURL(_ playbook: UserPlaybook) -> URL? {
        let finalStep = playbook.stages.last
        let holderMap = Dictionary((finalStep?.itemHolders ?? []).map { ($0.holderApi, $0.itemsVI) }, uniquingKeysWith: { a, _ in a })
        let carryMap = Dictionary(playbook.carries.map { ($0.unitApi, $0.itemsVI) }, uniquingKeysWith: { a, _ in a })

        let finalPositions: [PlacedUnit] = {
            if let pos = finalStep?.positions, !pos.isEmpty { return pos }
            return (finalStep?.unitApis ?? []).enumerated().map { idx, api in
                PlacedUnit(unitApi: api, row: idx < 4 ? 0 : 3, col: idx % 7)
            }
        }()
        let compactSlots: [WireCompactSlot] = finalPositions.map { p in
            let items = holderMap[p.unitApi] ?? carryMap[p.unitApi] ?? []
            return WireCompactSlot(
                row: p.row,
                col: p.col,
                apiName: p.unitApi,
                star: 2,
                isCore: carryMap[p.unitApi] != nil,
                items: items
            )
        }
        guard !compactSlots.isEmpty else { return nil }

        let wire = WireImportPayload(
            id: playbook.id,
            t: playbook.title,
            title: nil,
            p: playbook.playstyle.rawValue,
            playstyle: nil,
            n: playbook.generalNote,
            notes: nil,
            u: compactSlots,
            slots: nil,
            stages: nil
        )
        guard let data = try? JSONEncoder().encode(wire) else { return nil }
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        var comps = URLComponents()
        comps.scheme = "tftoverlay"
        comps.host = "import"
        comps.queryItems = [URLQueryItem(name: "payload", value: b64)]
        return comps.url
    }

    private static func buildPlaybook(from wire: WireImportPayload, snapshot: MetaSnapshot) -> UserPlaybook {
        let byApi = Dictionary(snapshot.units.map { ($0.apiName, $0) }, uniquingKeysWith: { a, _ in a })
        let title = (wire.t ?? wire.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = title.isEmpty ? "Đội Hình Từ Web" : String(title.prefix(80))
        let style = mapPlaystyle(wire.p ?? wire.playstyle)
        let notes = (wire.n ?? wire.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let normalizedFinal: [WireObjectSlot] = {
            if let objs = wire.slots, !objs.isEmpty {
                return objs.filter { !$0.apiName.isEmpty }
            }
            if let compacts = wire.u, !compacts.isEmpty {
                return compacts.filter { !$0.apiName.isEmpty }.map {
                    WireObjectSlot(row: $0.row, col: $0.col, apiName: $0.apiName, star: $0.star, isCore: $0.isCore, items: $0.items)
                }
            }
            return []
        }()

        func makeStep(
            targetLevel: Int,
            title stepTitle: String,
            stageHint: String,
            levelAction: String,
            rollAction: String,
            rollTone: String,
            rawSlots: [WireObjectSlot]
        ) -> CompStepPlan {
            let uniqueApis = Array(NSOrderedSet(array: rawSlots.map(\.apiName)).compactMap { $0 as? String })
            let placed = rawSlots.map {
                PlacedUnit(unitApi: $0.apiName, row: max(0, min(3, $0.row)), col: max(0, min(6, $0.col)))
            }
            let holders: [ItemHolderAssignment] = rawSlots.compactMap { slot in
                let items = (slot.items ?? []).filter { !$0.isEmpty }
                guard !items.isEmpty else { return nil }
                return ItemHolderAssignment(holderApi: slot.apiName, forCarryNameVI: nil, itemsVI: Array(items.prefix(3)))
            }
            return CompStepPlan(
                targetLevel: targetLevel,
                title: stepTitle,
                stageHint: stageHint,
                levelAction: levelAction,
                rollAction: rollAction,
                rollTone: rollTone,
                unitApis: uniqueApis,
                positions: placed,
                itemHolders: holders,
                checklist: notes.isEmpty ? ["Đồng bộ trực tiếp từ Web Team Builder."] : [notes]
            )
        }

        var stages: [CompStepPlan] = []
        if let early = wire.stages?.early, !early.isEmpty {
            stages.append(makeStep(
                targetLevel: max(4, min(6, early.count)),
                title: "Đầu trận",
                stageHint: "2-1 → 2-6",
                levelAction: "Lên Cấp 4–5 giữ máu",
                rollAction: "Tích 50v lợi tức",
                rollTone: "hold",
                rawSlots: early
            ))
        }
        if let mid = wire.stages?.mid, !mid.isEmpty {
            stages.append(makeStep(
                targetLevel: max(6, min(8, mid.count)),
                title: "Giữa trận",
                stageHint: "3-2 → 3-7",
                levelAction: "Đẩy Cấp 6–7 ổn định khung",
                rollAction: style == .reroll6 ? "Slow-roll 50v" : "Giữ vốn lên Cấp 8",
                rollTone: style == .reroll6 ? "slow" : "hold",
                rawSlots: mid
            ))
        }

        let finalLevel = max(7, min(10, normalizedFinal.count))
        let finalStep = makeStep(
            targetLevel: finalLevel,
            title: "Cấp \(finalLevel)",
            stageHint: "4-2+",
            levelAction: "Hoàn thiện khung Cấp \(finalLevel)",
            rollAction: "Xả vàng roll 2★ chủ lực",
            rollTone: "allin",
            rawSlots: normalizedFinal
        )
        stages.append(finalStep)

        var carries: [CarryBuild] = normalizedFinal
            .filter { ($0.isCore == true) || !(($0.items ?? []).isEmpty) }
            .prefix(3)
            .compactMap { s in
                let u = byApi[s.apiName]
                return CarryBuild(
                    unitApi: s.apiName,
                    unitNameVI: u?.nameVI ?? s.apiName,
                    itemsVI: Array((s.items ?? []).prefix(3))
                )
            }
        if carries.isEmpty {
            carries = normalizedFinal
                .compactMap { s -> (UnitRecord, [String])? in
                    guard let u = byApi[s.apiName] else { return nil }
                    return (u, Array(u.bestItemsVI.prefix(3)))
                }
                .sorted { $0.0.cost > $1.0.cost }
                .prefix(2)
                .map { CarryBuild(unitApi: $0.0.apiName, unitNameVI: $0.0.nameVI, itemsVI: $0.1) }
        }

        let pbId: String = {
            if let wid = wire.id?.trimmingCharacters(in: .whitespacesAndNewlines), !wid.isEmpty {
                return wid
            }
            return "web_\(abs(resolvedTitle.hashValue))"
        }()

        return UserPlaybook(
            id: pbId,
            title: resolvedTitle,
            authorTag: "Đồng bộ từ Web",
            tier: "S",
            playstyle: style,
            carries: carries,
            carryItemsSummary: carries.map { "\($0.unitNameVI): \($0.itemsVI.joined(separator: ", "))" }.joined(separator: " • "),
            generalNote: notes.isEmpty ? "Đồng bộ 1-chạm từ Web TFTOverlay." : notes,
            stages: stages
        )
    }

    private static func mapPlaystyle(_ raw: String?) -> PlaystyleKind {
        let low = (raw ?? "").lowercased()
        if low.contains("fast 9") || low.contains("9") { return .fast9 }
        if low.contains("reroll") && low.contains("7") { return .reroll7 }
        if low.contains("reroll") { return .reroll6 }
        if low.contains("flex") || low.contains("linh") { return .flex }
        return .fast8
    }

    private static func decodeBase64Flexible(_ raw: String) -> Data? {
        var b64 = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 {
            b64 += String(repeating: "=", count: 4 - rem)
        }
        return Data(base64Encoded: b64)
    }
}
