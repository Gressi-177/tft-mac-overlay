import Foundation

public struct StageCode: Equatable, Hashable, Sendable, Codable {
    public let major: Int
    public let minor: Int

    public init(major: Int, minor: Int) {
        self.major = major
        self.minor = minor
    }

    private static let stageRegex = try! NSRegularExpression(pattern: #"(?:^|\b)([1-7])\s*[-–]\s*([1-7])(?:\b|$)"#)

    public init?(parsing raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = Self.stageRegex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let r1 = Range(match.range(at: 1), in: trimmed),
              let r2 = Range(match.range(at: 2), in: trimmed),
              let maj = Int(trimmed[r1]),
              let min = Int(trimmed[r2]) else {
            return nil
        }
        self.major = maj
        self.minor = min
    }

    public var label: String { "\(major)-\(minor)" }
}

public struct CarryBuild: Codable, Equatable, Hashable, Sendable {
    public let unitApi: String
    public let unitNameVI: String
    public let itemsVI: [String]

    public init(unitApi: String, unitNameVI: String, itemsVI: [String]) {
        self.unitApi = unitApi
        self.unitNameVI = unitNameVI
        self.itemsVI = itemsVI
    }
}

public struct PlacedUnit: Codable, Equatable, Hashable, Sendable {
    public var unitApi: String
    public var row: Int // 0 = Hàng 1 (Đầu), 3 = Hàng 4 (Cuối)
    public var col: Int // 0 ... 6

    public init(unitApi: String, row: Int, col: Int) {
        self.unitApi = unitApi
        self.row = row
        self.col = col
    }

    /// Mirrors horizontal column (`0 <-> 6`) for rapid side swaps against corner threats or Smeech.
    public func mirrored() -> PlacedUnit {
        PlacedUnit(unitApi: unitApi, row: row, col: max(0, min(6, 6 - col)))
    }
}

public struct AltOpenerBoard: Codable, Equatable, Hashable, Sendable {
    public var label: String
    public var unitApis: [String]
    public var positions: [PlacedUnit]

    public init(label: String, unitApis: [String], positions: [PlacedUnit]) {
        self.label = label
        self.unitApis = unitApis
        self.positions = positions
    }
}

public struct ItemHolderAssignment: Codable, Equatable, Hashable, Sendable {
    public var holderApi: String
    public var forCarryNameVI: String? // nil if holder IS the final carry
    public var itemsVI: [String]

    public init(holderApi: String, forCarryNameVI: String?, itemsVI: [String]) {
        self.holderApi = holderApi
        self.forCarryNameVI = forCarryNameVI
        self.itemsVI = itemsVI
    }
}

public struct CompStepPlan: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var targetLevel: Int
    public var title: String
    public var stageHint: String
    public var levelAction: String
    public var rollAction: String
    public var rollTone: String // "hold" | "slow" | "allin"
    public var unitApis: [String]
    public var positions: [PlacedUnit]
    public var altOpeners: [AltOpenerBoard]
    public var benchHoldApis: [String]
    public var itemHolders: [ItemHolderAssignment]
    public var transitionOutApis: [String]
    public var transitionInApis: [String]
    public var checklist: [String]

    public init(
        id: String = UUID().uuidString,
        targetLevel: Int,
        title: String,
        stageHint: String,
        levelAction: String,
        rollAction: String,
        rollTone: String = "hold",
        unitApis: [String],
        positions: [PlacedUnit] = [],
        altOpeners: [AltOpenerBoard] = [],
        benchHoldApis: [String] = [],
        itemHolders: [ItemHolderAssignment] = [],
        transitionOutApis: [String] = [],
        transitionInApis: [String] = [],
        checklist: [String] = []
    ) {
        self.id = id
        self.targetLevel = targetLevel
        self.title = title
        self.stageHint = stageHint
        self.levelAction = levelAction
        self.rollAction = rollAction
        self.rollTone = rollTone
        self.unitApis = unitApis
        self.positions = positions
        self.altOpeners = altOpeners
        self.benchHoldApis = benchHoldApis
        self.itemHolders = itemHolders
        self.transitionOutApis = transitionOutApis
        self.transitionInApis = transitionInApis
        self.checklist = checklist
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        targetLevel = (try? c.decode(Int.self, forKey: .targetLevel)) ?? 8
        title = (try? c.decode(String.self, forKey: .title)) ?? "Cấp \(targetLevel)"
        stageHint = (try? c.decode(String.self, forKey: .stageHint)) ?? ""
        levelAction = (try? c.decode(String.self, forKey: .levelAction)) ?? "Lên Cấp \(targetLevel)"
        rollAction = (try? c.decode(String.self, forKey: .rollAction)) ?? "Giữ lợi tức 50v"
        rollTone = (try? c.decode(String.self, forKey: .rollTone)) ?? "hold"
        unitApis = (try? c.decode([String].self, forKey: .unitApis)) ?? []
        positions = (try? c.decode([PlacedUnit].self, forKey: .positions)) ?? []
        altOpeners = (try? c.decode([AltOpenerBoard].self, forKey: .altOpeners)) ?? []
        benchHoldApis = (try? c.decode([String].self, forKey: .benchHoldApis)) ?? []
        itemHolders = (try? c.decode([ItemHolderAssignment].self, forKey: .itemHolders)) ?? []
        transitionOutApis = (try? c.decode([String].self, forKey: .transitionOutApis)) ?? []
        transitionInApis = (try? c.decode([String].self, forKey: .transitionInApis)) ?? []
        checklist = (try? c.decode([String].self, forKey: .checklist)) ?? []
    }
}

public typealias PlaybookStageBoard = CompStepPlan

public struct UnitItemDelta: Codable, Equatable, Hashable, Sendable {
    public let nameVI: String
    public let avgPlacement: Double
    public let delta: Double
    public let isSlammableEarly: Bool

    public init(nameVI: String, avgPlacement: Double, delta: Double, isSlammableEarly: Bool = false) {
        self.nameVI = nameVI
        self.avgPlacement = avgPlacement
        self.delta = delta
        self.isSlammableEarly = isSlammableEarly
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nameVI = try c.decode(String.self, forKey: .nameVI)
        avgPlacement = (try? c.decode(Double.self, forKey: .avgPlacement)) ?? 4.5
        delta = (try? c.decode(Double.self, forKey: .delta)) ?? 0.0
        isSlammableEarly = (try? c.decode(Bool.self, forKey: .isSlammableEarly)) ?? false
    }
}

public struct UnitCuratedBIS: Codable, Equatable, Hashable, Sendable {
    public let roleVI: String
    public let coreCraftablesVI: [String]
    public let flexCraftablesVI: [String]
    public let radiantsVI: [String]
    public let artifactsVI: [String]
    public let emblemsVI: [String]

    public init(
        roleVI: String = "",
        coreCraftablesVI: [String] = [],
        flexCraftablesVI: [String] = [],
        radiantsVI: [String] = [],
        artifactsVI: [String] = [],
        emblemsVI: [String] = []
    ) {
        self.roleVI = roleVI
        self.coreCraftablesVI = coreCraftablesVI
        self.flexCraftablesVI = flexCraftablesVI
        self.radiantsVI = radiantsVI
        self.artifactsVI = artifactsVI
        self.emblemsVI = emblemsVI
    }

    public var isEmpty: Bool {
        coreCraftablesVI.isEmpty && flexCraftablesVI.isEmpty && radiantsVI.isEmpty && artifactsVI.isEmpty && emblemsVI.isEmpty
    }
}

public struct CompCapSwap: Codable, Equatable, Hashable, Sendable {
    public let fromUnitApis: [String]
    public let toUnitApi: String
    public let itemsVI: [String]

    public init(fromUnitApis: [String] = [], toUnitApi: String, itemsVI: [String] = []) {
        self.fromUnitApis = fromUnitApis
        self.toUnitApi = toUnitApi
        self.itemsVI = itemsVI
    }
}

public struct CompStageNotes: Codable, Equatable, Hashable, Sendable {
    public let generalVI: String
    public let stage2VI: String
    public let stage3VI: String
    public let stage4VI: String

    public init(generalVI: String = "", stage2VI: String = "", stage3VI: String = "", stage4VI: String = "") {
        self.generalVI = generalVI
        self.stage2VI = stage2VI
        self.stage3VI = stage3VI
        self.stage4VI = stage4VI
    }
}

public enum CompPatchTrend: String, Codable, Equatable, Hashable, Sendable {
    case stable
    case new
    case rising
    case falling
    case situationalPrismatic = "situational_prismatic"
    case situationalGold = "situational_gold"
    case situationalSilver = "situational_silver"

    public var badgeLabelVI: String? {
        switch self {
        case .stable: return nil
        case .new: return "MỚI"
        case .rising: return "TĂNG ↑"
        case .falling: return "GIẢM ↓"
        case .situationalPrismatic: return "ĐK ĐẶC BIỆT"
        case .situationalGold: return "LÕI VÀNG"
        case .situationalSilver: return "LÕI BẠC"
        }
    }

    public var isSituational: Bool {
        switch self {
        case .situationalPrismatic, .situationalGold, .situationalSilver:
            return true
        default:
            return false
        }
    }
}

public enum AugmentCategoryPriority: Sendable {
    public static func labelVI(for code: String) -> String {
        switch code.uppercased() {
        case "ECON": return "Kinh tế"
        case "ITEMS": return "Trang bị"
        case "COMBAT": return "Giao tranh"
        case "EMBLEM": return "Ấn Tộc/Hệ"
        case "HERO": return "Lõi Anh Hùng"
        default: return code
        }
    }

    public static func matchingTagKey(for code: String) -> String {
        switch code.uppercased() {
        case "ECON": return "econ"
        case "ITEMS": return "items"
        case "COMBAT": return "combat"
        case "EMBLEM", "HERO": return "trait"
        default: return code.lowercased()
        }
    }
}

public struct UnitRecord: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let apiName: String
    public let nameVI: String
    public let nameEN: String
    public let cost: Int
    public let code: String
    public let role: String
    public let traitsVI: [String]
    public let unlockVI: String?
    public let unlockLevel: Int?
    public let tier: String
    public let avgPlacement: Double
    public let winRate: Double
    public let top4Rate: Double
    public let pickRate: Double
    public let gamesCount: Int
    public let bestItemsVI: [String]
    public let itemDeltas: [UnitItemDelta]
    public let itemTrios: [[String]]
    public let curatedBIS: UnitCuratedBIS?

    public var id: String { apiName }
    public var isUnlockable: Bool { unlockVI != nil && !(unlockVI?.isEmpty ?? true) }

    public init(
        apiName: String, nameVI: String, nameEN: String, cost: Int, code: String,
        role: String = "caster", traitsVI: [String], unlockVI: String?, unlockLevel: Int?,
        tier: String, avgPlacement: Double, winRate: Double, top4Rate: Double,
        pickRate: Double, gamesCount: Int, bestItemsVI: [String],
        itemDeltas: [UnitItemDelta] = [], itemTrios: [[String]] = [],
        curatedBIS: UnitCuratedBIS? = nil
    ) {
        self.apiName = apiName; self.nameVI = nameVI; self.nameEN = nameEN
        self.cost = cost; self.code = code; self.role = role; self.traitsVI = traitsVI
        self.unlockVI = unlockVI; self.unlockLevel = unlockLevel; self.tier = tier
        self.avgPlacement = avgPlacement; self.winRate = winRate; self.top4Rate = top4Rate
        self.pickRate = pickRate; self.gamesCount = gamesCount; self.bestItemsVI = bestItemsVI
        self.itemDeltas = itemDeltas; self.itemTrios = itemTrios
        self.curatedBIS = curatedBIS
    }

    public func withEnrichedItemData(
        deltas: [UnitItemDelta],
        trios: [[String]],
        curatedBIS: UnitCuratedBIS? = nil
    ) -> UnitRecord {
        UnitRecord(
            apiName: apiName, nameVI: nameVI, nameEN: nameEN, cost: cost, code: code,
            role: role, traitsVI: traitsVI, unlockVI: unlockVI, unlockLevel: unlockLevel,
            tier: tier, avgPlacement: avgPlacement, winRate: winRate, top4Rate: top4Rate,
            pickRate: pickRate, gamesCount: gamesCount, bestItemsVI: bestItemsVI,
            itemDeltas: deltas.isEmpty ? itemDeltas : deltas,
            itemTrios: trios.isEmpty ? itemTrios : trios,
            curatedBIS: curatedBIS ?? self.curatedBIS
        )
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apiName = try c.decode(String.self, forKey: .apiName)
        nameVI = try c.decode(String.self, forKey: .nameVI)
        nameEN = (try? c.decode(String.self, forKey: .nameEN)) ?? ""
        cost = (try? c.decode(Int.self, forKey: .cost)) ?? 1
        code = (try? c.decode(String.self, forKey: .code)) ?? ""
        role = (try? c.decode(String.self, forKey: .role)) ?? "caster"
        traitsVI = (try? c.decode([String].self, forKey: .traitsVI)) ?? []
        unlockVI = try? c.decodeIfPresent(String.self, forKey: .unlockVI)
        unlockLevel = try? c.decodeIfPresent(Int.self, forKey: .unlockLevel)
        tier = (try? c.decode(String.self, forKey: .tier)) ?? "B"
        avgPlacement = (try? c.decode(Double.self, forKey: .avgPlacement)) ?? 4.5
        winRate = (try? c.decode(Double.self, forKey: .winRate)) ?? 12.5
        top4Rate = (try? c.decode(Double.self, forKey: .top4Rate)) ?? 50.0
        pickRate = (try? c.decode(Double.self, forKey: .pickRate)) ?? 1.0
        gamesCount = (try? c.decode(Int.self, forKey: .gamesCount)) ?? 0
        bestItemsVI = (try? c.decode([String].self, forKey: .bestItemsVI)) ?? []
        itemDeltas = (try? c.decodeIfPresent([UnitItemDelta].self, forKey: .itemDeltas)) ?? []
        itemTrios = (try? c.decodeIfPresent([[String]].self, forKey: .itemTrios)) ?? []
        curatedBIS = try? c.decodeIfPresent(UnitCuratedBIS.self, forKey: .curatedBIS)
    }
}

public struct ItemRecord: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let apiName: String
    public let nameVI: String
    public let nameEN: String
    public let category: String
    public let compositionVI: [String]
    public let descVI: String
    public let tier: String
    public let avgPlacement: Double
    public let winRate: Double
    public let top4Rate: Double
    public let gamesCount: Int
    public let topHoldersVI: [String]
    public let proTier: String?

    public var id: String { apiName }

    public init(
        apiName: String, nameVI: String, nameEN: String, category: String,
        compositionVI: [String], descVI: String, tier: String,
        avgPlacement: Double, winRate: Double, top4Rate: Double,
        gamesCount: Int, topHoldersVI: [String], proTier: String? = nil
    ) {
        self.apiName = apiName; self.nameVI = nameVI; self.nameEN = nameEN
        self.category = category; self.compositionVI = compositionVI; self.descVI = descVI
        self.tier = tier; self.avgPlacement = avgPlacement; self.winRate = winRate
        self.top4Rate = top4Rate; self.gamesCount = gamesCount; self.topHoldersVI = topHoldersVI
        self.proTier = proTier
    }

    public func withProTier(_ proTier: String?) -> ItemRecord {
        ItemRecord(
            apiName: apiName, nameVI: nameVI, nameEN: nameEN, category: category,
            compositionVI: compositionVI, descVI: descVI, tier: tier,
            avgPlacement: avgPlacement, winRate: winRate, top4Rate: top4Rate,
            gamesCount: gamesCount, topHoldersVI: topHoldersVI, proTier: proTier ?? self.proTier
        )
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apiName = try c.decode(String.self, forKey: .apiName)
        nameVI = try c.decode(String.self, forKey: .nameVI)
        nameEN = (try? c.decode(String.self, forKey: .nameEN)) ?? ""
        category = (try? c.decode(String.self, forKey: .category)) ?? "Trang Bị Ghép"
        compositionVI = (try? c.decode([String].self, forKey: .compositionVI)) ?? []
        descVI = (try? c.decode(String.self, forKey: .descVI)) ?? ""
        tier = (try? c.decode(String.self, forKey: .tier)) ?? "B"
        avgPlacement = (try? c.decode(Double.self, forKey: .avgPlacement)) ?? 4.5
        winRate = (try? c.decode(Double.self, forKey: .winRate)) ?? 12.5
        top4Rate = (try? c.decode(Double.self, forKey: .top4Rate)) ?? 50.0
        gamesCount = (try? c.decode(Int.self, forKey: .gamesCount)) ?? 0
        topHoldersVI = (try? c.decode([String].self, forKey: .topHoldersVI)) ?? []
        proTier = try? c.decodeIfPresent(String.self, forKey: .proTier)
    }
}

public struct AugmentRecord: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let apiName: String
    public let nameVI: String
    public let nameEN: String
    public let rarity: String
    public let tier: String
    public let rounds: [String]
    public let descVI: String
    public let tags: [String]
    public let stageTiers: [String: String]

    public var id: String { apiName }

    public init(
        apiName: String, nameVI: String, nameEN: String, rarity: String,
        tier: String, rounds: [String], descVI: String, tags: [String],
        stageTiers: [String: String] = [:]
    ) {
        self.apiName = apiName; self.nameVI = nameVI; self.nameEN = nameEN
        self.rarity = rarity; self.tier = tier; self.rounds = rounds
        self.descVI = descVI; self.tags = tags; self.stageTiers = stageTiers
    }

    public func effectiveTier(forStage stageLabel: String?) -> String {
        if let s = stageLabel, let t = stageTiers[s], !t.isEmpty {
            return t
        }
        if let all = stageTiers["All"], !all.isEmpty {
            return all
        }
        return tier
    }

    public func withStageTiers(_ stageTiers: [String: String]) -> AugmentRecord {
        AugmentRecord(
            apiName: apiName, nameVI: nameVI, nameEN: nameEN, rarity: rarity,
            tier: tier, rounds: rounds, descVI: descVI, tags: tags,
            stageTiers: stageTiers.isEmpty ? self.stageTiers : stageTiers
        )
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apiName = try c.decode(String.self, forKey: .apiName)
        nameVI = try c.decode(String.self, forKey: .nameVI)
        nameEN = (try? c.decode(String.self, forKey: .nameEN)) ?? ""
        rarity = (try? c.decode(String.self, forKey: .rarity)) ?? "Gold"
        tier = (try? c.decode(String.self, forKey: .tier)) ?? "B"
        rounds = (try? c.decode([String].self, forKey: .rounds)) ?? []
        descVI = (try? c.decode(String.self, forKey: .descVI)) ?? ""
        tags = (try? c.decode([String].self, forKey: .tags)) ?? []
        stageTiers = (try? c.decodeIfPresent([String: String].self, forKey: .stageTiers)) ?? [:]
    }
}

public struct TraitRecord: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let apiName: String
    public let nameVI: String
    public let descVI: String
    public let breakpoints: [Int]
    public let isUnique: Bool

    public var id: String { apiName }
}

public struct MetaCompRecord: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let tier: String
    public let avgPlacement: Double
    public let winRate: Double
    public let top4Rate: Double
    public let pickRate: Double
    public let gamesCount: Int
    public let style: String
    public let unitsVI: [String]
    public let unitApis: [String]
    public let carries: [CarryBuild]
    public let teamCode: String
    public let steps: [CompStepPlan]
    public let proTier: String?
    public let patchTrend: CompPatchTrend
    public let augmentPriority: [String]
    public let recommendedAugmentApis: [String]
    public let carouselPriorityApis: [String]
    public let maxCapSwaps: [CompCapSwap]
    public let altBuilds: [CarryBuild]
    public let stageNotes: CompStageNotes?

    public init(
        id: String, title: String, tier: String, avgPlacement: Double, winRate: Double,
        top4Rate: Double, pickRate: Double, gamesCount: Int, style: String,
        unitsVI: [String], unitApis: [String], carries: [CarryBuild], teamCode: String,
        steps: [CompStepPlan] = [],
        proTier: String? = nil,
        patchTrend: CompPatchTrend = .stable,
        augmentPriority: [String] = [],
        recommendedAugmentApis: [String] = [],
        carouselPriorityApis: [String] = [],
        maxCapSwaps: [CompCapSwap] = [],
        altBuilds: [CarryBuild] = [],
        stageNotes: CompStageNotes? = nil
    ) {
        self.id = id; self.title = title; self.tier = tier; self.avgPlacement = avgPlacement
        self.winRate = winRate; self.top4Rate = top4Rate; self.pickRate = pickRate
        self.gamesCount = gamesCount; self.style = style; self.unitsVI = unitsVI
        self.unitApis = unitApis; self.carries = carries; self.teamCode = teamCode
        self.steps = steps
        self.proTier = proTier
        self.patchTrend = patchTrend
        self.augmentPriority = augmentPriority
        self.recommendedAugmentApis = recommendedAugmentApis
        self.carouselPriorityApis = carouselPriorityApis
        self.maxCapSwaps = maxCapSwaps
        self.altBuilds = altBuilds
        self.stageNotes = stageNotes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        tier = (try? c.decode(String.self, forKey: .tier)) ?? "A"
        avgPlacement = (try? c.decode(Double.self, forKey: .avgPlacement)) ?? 4.2
        winRate = (try? c.decode(Double.self, forKey: .winRate)) ?? 14.0
        top4Rate = (try? c.decode(Double.self, forKey: .top4Rate)) ?? 55.0
        pickRate = (try? c.decode(Double.self, forKey: .pickRate)) ?? 1.0
        gamesCount = (try? c.decode(Int.self, forKey: .gamesCount)) ?? 0
        style = (try? c.decode(String.self, forKey: .style)) ?? "Fast 8"
        unitsVI = (try? c.decode([String].self, forKey: .unitsVI)) ?? []
        unitApis = (try? c.decode([String].self, forKey: .unitApis)) ?? []
        carries = (try? c.decode([CarryBuild].self, forKey: .carries)) ?? []
        teamCode = (try? c.decode(String.self, forKey: .teamCode)) ?? ""
        steps = (try? c.decode([CompStepPlan].self, forKey: .steps)) ?? []
        proTier = try? c.decodeIfPresent(String.self, forKey: .proTier)
        patchTrend = (try? c.decodeIfPresent(CompPatchTrend.self, forKey: .patchTrend)) ?? .stable
        augmentPriority = (try? c.decodeIfPresent([String].self, forKey: .augmentPriority)) ?? []
        recommendedAugmentApis = (try? c.decodeIfPresent([String].self, forKey: .recommendedAugmentApis)) ?? []
        carouselPriorityApis = (try? c.decodeIfPresent([String].self, forKey: .carouselPriorityApis)) ?? []
        maxCapSwaps = (try? c.decodeIfPresent([CompCapSwap].self, forKey: .maxCapSwaps)) ?? []
        altBuilds = (try? c.decodeIfPresent([CarryBuild].self, forKey: .altBuilds)) ?? []
        stageNotes = try? c.decodeIfPresent(CompStageNotes.self, forKey: .stageNotes)
    }
}

public struct MetaSnapshot: Codable, Sendable {
    public let tftSet: String
    public let syncedAtISO: String
    public let totalMatchesAnalyzed: Int
    public let units: [UnitRecord]
    public let items: [ItemRecord]
    public let augments: [AugmentRecord]
    public let traits: [TraitRecord]
    public let comps: [MetaCompRecord]

    public init(
        tftSet: String, syncedAtISO: String, totalMatchesAnalyzed: Int,
        units: [UnitRecord], items: [ItemRecord], augments: [AugmentRecord],
        traits: [TraitRecord], comps: [MetaCompRecord]
    ) {
        self.tftSet = tftSet; self.syncedAtISO = syncedAtISO
        self.totalMatchesAnalyzed = totalMatchesAnalyzed; self.units = units
        self.items = items; self.augments = augments; self.traits = traits; self.comps = comps
    }
}

public enum PlaystyleKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case fast9 = "Fast 9 / 10"
    case fast8 = "Fast 8 Chuẩn"
    case reroll6 = "Reroll Cấp 6"
    case reroll7 = "Reroll Cấp 7"
    case flex = "Linh Hoạt (Flex)"

    public var id: String { rawValue }
}

public struct MatchAnalyticsSummary: Equatable, Sendable {
    public let totalGames: Int
    public let avgPlacement: Double
    public let top4Rate: Double
    public let winRate: Double
    public let avgGPI: Double

    public init(totalGames: Int = 0, avgPlacement: Double = 0, top4Rate: Double = 0, winRate: Double = 0, avgGPI: Double = 0) {
        self.totalGames = totalGames
        self.avgPlacement = avgPlacement
        self.top4Rate = top4Rate
        self.winRate = winRate
        self.avgGPI = avgGPI
    }
}

public struct UserPlaybook: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var linkedCompId: String?
    public var title: String
    public var authorTag: String
    public var tier: String
    public var playstyle: PlaystyleKind
    public var patch: String
    public var sources: [String]
    public var commitWhen: [String]
    public var avoidWhen: [String]
    public var unlockSecrets: [String]
    public var positioningTips: [String]
    public var pivotRoutes: [String]
    public var carries: [CarryBuild]
    public var carryItemsSummary: String
    public var generalNote: String
    public var stages: [CompStepPlan]
    public var updatedAt: Date
    public var proTier: String?
    public var patchTrend: CompPatchTrend
    public var augmentPriority: [String]
    public var recommendedAugmentApis: [String]
    public var carouselPriorityApis: [String]
    public var maxCapSwaps: [CompCapSwap]
    public var altBuilds: [CarryBuild]
    public var stageNotes: CompStageNotes?

    public init(
        id: String = UUID().uuidString,
        linkedCompId: String? = nil,
        title: String,
        authorTag: String = "Cá nhân",
        tier: String = "S",
        playstyle: PlaystyleKind = .fast8,
        patch: String = "19.1",
        sources: [String] = [],
        commitWhen: [String] = [],
        avoidWhen: [String] = [],
        unlockSecrets: [String] = [],
        positioningTips: [String] = [],
        pivotRoutes: [String] = [],
        carries: [CarryBuild] = [],
        carryItemsSummary: String = "",
        generalNote: String = "",
        stages: [CompStepPlan],
        updatedAt: Date = Date(),
        proTier: String? = nil,
        patchTrend: CompPatchTrend = .stable,
        augmentPriority: [String] = [],
        recommendedAugmentApis: [String] = [],
        carouselPriorityApis: [String] = [],
        maxCapSwaps: [CompCapSwap] = [],
        altBuilds: [CarryBuild] = [],
        stageNotes: CompStageNotes? = nil
    ) {
        self.id = id; self.linkedCompId = linkedCompId; self.title = title; self.authorTag = authorTag
        self.tier = tier; self.playstyle = playstyle; self.patch = patch
        self.sources = sources; self.commitWhen = commitWhen; self.avoidWhen = avoidWhen
        self.unlockSecrets = unlockSecrets; self.positioningTips = positioningTips; self.pivotRoutes = pivotRoutes
        self.carries = carries; self.carryItemsSummary = carryItemsSummary; self.generalNote = generalNote
        self.stages = stages; self.updatedAt = updatedAt
        self.proTier = proTier; self.patchTrend = patchTrend
        self.augmentPriority = augmentPriority; self.recommendedAugmentApis = recommendedAugmentApis
        self.carouselPriorityApis = carouselPriorityApis; self.maxCapSwaps = maxCapSwaps
        self.altBuilds = altBuilds; self.stageNotes = stageNotes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        linkedCompId = try? c.decodeIfPresent(String.self, forKey: .linkedCompId)
        title = try c.decode(String.self, forKey: .title)
        authorTag = (try? c.decode(String.self, forKey: .authorTag)) ?? "Cá nhân"
        tier = (try? c.decode(String.self, forKey: .tier)) ?? "S"
        playstyle = (try? c.decode(PlaystyleKind.self, forKey: .playstyle)) ?? .fast8
        patch = (try? c.decode(String.self, forKey: .patch)) ?? "19.1"
        sources = (try? c.decode([String].self, forKey: .sources)) ?? []
        commitWhen = (try? c.decode([String].self, forKey: .commitWhen)) ?? []
        avoidWhen = (try? c.decode([String].self, forKey: .avoidWhen)) ?? []
        unlockSecrets = (try? c.decode([String].self, forKey: .unlockSecrets)) ?? []
        positioningTips = (try? c.decode([String].self, forKey: .positioningTips)) ?? []
        pivotRoutes = (try? c.decode([String].self, forKey: .pivotRoutes)) ?? []
        carries = (try? c.decode([CarryBuild].self, forKey: .carries)) ?? []
        carryItemsSummary = (try? c.decode(String.self, forKey: .carryItemsSummary)) ?? ""
        generalNote = (try? c.decode(String.self, forKey: .generalNote)) ?? ""
        stages = (try? c.decode([CompStepPlan].self, forKey: .stages)) ?? []
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date()
        proTier = try? c.decodeIfPresent(String.self, forKey: .proTier)
        patchTrend = (try? c.decodeIfPresent(CompPatchTrend.self, forKey: .patchTrend)) ?? .stable
        augmentPriority = (try? c.decodeIfPresent([String].self, forKey: .augmentPriority)) ?? []
        recommendedAugmentApis = (try? c.decodeIfPresent([String].self, forKey: .recommendedAugmentApis)) ?? []
        carouselPriorityApis = (try? c.decodeIfPresent([String].self, forKey: .carouselPriorityApis)) ?? []
        maxCapSwaps = (try? c.decodeIfPresent([CompCapSwap].self, forKey: .maxCapSwaps)) ?? []
        altBuilds = (try? c.decodeIfPresent([CarryBuild].self, forKey: .altBuilds)) ?? []
        stageNotes = try? c.decodeIfPresent(CompStageNotes.self, forKey: .stageNotes)
    }

    public var allTargetUnitApis: Set<String> {
        var s = Set(stages.flatMap(\.unitApis))
        stages.forEach { stg in stg.benchHoldApis.forEach { s.insert($0) } }
        return s
    }

    public func resolvedItems(for unitApi: String, on stageUnits: [String], db: MetaDatabase) -> [String] {
        if let explicit = carries.first(where: { $0.unitApi == unitApi }), !explicit.itemsVI.isEmpty {
            return Array(explicit.itemsVI.prefix(3))
        }
        let topUnitApis = stageUnits
            .compactMap { db.unitsByApi[$0] }
            .filter { !$0.bestItemsVI.isEmpty }
            .sorted { ($0.cost, $0.pickRate) > ($1.cost, $1.pickRate) }
            .prefix(3)
            .map(\.apiName)
        if topUnitApis.contains(unitApi), let u = db.unitsByApi[unitApi] {
            return Array(u.bestItemsVI.prefix(3))
        }
        return []
    }

    /// Computes automatic layout positions if a custom stage has empty `positions`.
    public static func autoPositions(for unitApis: [String], db: MetaDatabase) -> [PlacedUnit] {
        var occupied = Set<Int>()
        var result: [PlacedUnit] = []
        for api in unitApis {
            guard let u = db.unitsByApi[api] else { continue }
            let prefs: [(Int, Int)]
            switch u.role {
            case "tank": prefs = [(0,3),(0,2),(0,4),(0,1),(0,5),(0,0),(0,6),(1,3)]
            case "fighter": prefs = [(0,0),(0,6),(1,1),(1,5),(0,2),(0,4)]
            case "marksman": prefs = [(3,6),(3,0),(3,5),(3,1),(3,4)]
            default: prefs = [(3,0),(3,6),(3,1),(3,5),(3,2),(3,4),(2,0)]
            }
            var chosen = (0, 0)
            var found = false
            for (r, c) in prefs where !occupied.contains(r * 7 + c) {
                chosen = (r, c); found = true; break
            }
            if !found {
                outer: for r in 0..<4 {
                    for c in 0..<7 where !occupied.contains(r * 7 + c) {
                        chosen = (r, c); break outer
                    }
                }
            }
            occupied.insert(chosen.0 * 7 + chosen.1)
            result.append(PlacedUnit(unitApi: api, row: chosen.0, col: chosen.1))
        }
        return result
    }
}

public enum CompDifficulty: String, Codable, Equatable, Sendable {
    case easy = "Dễ leo rank"
    case medium = "Trung bình"
    case hard = "Khó (Cần lõi tiền)"

    public var shortBadge: String {
        switch self {
        case .easy: return "Dễ"
        case .medium: return "Vừa"
        case .hard: return "Khó"
        }
    }
}

public extension MetaCompRecord {
    func difficulty(db: MetaDatabase) -> CompDifficulty {
        let sevenCostUnlocks = unitApis.filter {
            guard let u = db.unitsByApi[$0] else { return false }
            return u.isUnlockable && u.cost >= 5
        }.count
        if style.contains("Fast 9") || sevenCostUnlocks >= 2 {
            return .hard
        }
        let unlockCount = unitApis.filter { db.unitsByApi[$0]?.isUnlockable == true }.count
        if title.contains("Lõi Anh Hùng") || unlockCount >= 3 {
            return .medium
        }
        return .easy
    }
}

public extension UserPlaybook {
    func difficulty(db: MetaDatabase) -> CompDifficulty {
        let finalUnits = stages.last?.unitApis ?? Array(allTargetUnitApis)
        let sevenCostUnlocks = finalUnits.filter {
            guard let u = db.unitsByApi[$0] else { return false }
            return u.isUnlockable && u.cost >= 5
        }.count
        if playstyle == .fast9 || sevenCostUnlocks >= 2 {
            return .hard
        }
        let unlockCount = finalUnits.filter { db.unitsByApi[$0]?.isUnlockable == true }.count
        if title.contains("Lõi Anh Hùng") || unlockCount >= 3 {
            return .medium
        }
        return .easy
    }
}

public struct NormalizedPoint: Codable, Equatable, Hashable, Sendable {
    public let x: Double
    public let yTop: Double

    public init(x: Double, yTop: Double) {
        self.x = x
        self.yTop = yTop
    }
}

public struct NormalizedRect: Codable, Equatable, Hashable, Sendable {
    public var x: Double      // Center X in [0, 1]
    public var yTop: Double   // Center Y from top in [0, 1]
    public var width: Double  // Normalized width in [0, 1]
    public var height: Double // Normalized height in [0, 1]

    public var minX: Double { x - width * 0.5 }
    public var maxX: Double { x + width * 0.5 }
    public var minYTop: Double { yTop - height * 0.5 }
    public var maxYTop: Double { yTop + height * 0.5 }

    public init(x: Double, yTop: Double, width: Double, height: Double) {
        self.x = x
        self.yTop = yTop
        self.width = width
        self.height = height
    }
}

public struct DetectedShopGridBounds: Codable, Equatable, Sendable {
    public let firstSlotCenterNormX: Double
    public let slotStrideNormX: Double
    public let cardWidthNorm: Double
    public let cardTopNormY: Double
    public let cardBottomNormY: Double
    public let confidence: Double

    public init(
        firstSlotCenterNormX: Double,
        slotStrideNormX: Double,
        cardWidthNorm: Double,
        cardTopNormY: Double,
        cardBottomNormY: Double,
        confidence: Double
    ) {
        self.firstSlotCenterNormX = firstSlotCenterNormX
        self.slotStrideNormX = slotStrideNormX
        self.cardWidthNorm = cardWidthNorm
        self.cardTopNormY = cardTopNormY
        self.cardBottomNormY = cardBottomNormY
        self.confidence = confidence
    }
}

public struct LocatedShopSlot: Identifiable, Equatable, Sendable {
    public let id: String
    public let unit: UnitRecord
    public let normX: Double
    public let normYTop: Double
    public let normWidth: Double
    public let normHeight: Double

    public init(unit: UnitRecord, normX: Double, normYTop: Double, normWidth: Double, normHeight: Double) {
        self.id = "\(unit.apiName)_\(Int((normX * 1000).rounded()))"
        self.unit = unit
        self.normX = normX
        self.normYTop = normYTop
        self.normWidth = normWidth
        self.normHeight = normHeight
    }
}

public struct LocatedAugmentCard: Identifiable, Equatable, Sendable {
    public var id: String { augment.apiName }
    public let augment: AugmentRecord
    public let normX: Double
    public let normYTop: Double

    public init(augment: AugmentRecord, normX: Double, normYTop: Double) {
        self.augment = augment
        self.normX = normX
        self.normYTop = normYTop
    }
}

public enum SpatialShopBuyRole: String, Equatable, Sendable {
    case boardNow = "Vào sân"
    case itemHolder = "Cầm hộ"
    case coreCarry = "Chủ lực"
    case benchHold = "Hàng chờ"

    public var symbolName: String {
        switch self {
        case .boardNow: return "arrow.up.forward.square.fill"
        case .itemHolder: return "shippingbox.fill"
        case .coreCarry: return "star.fill"
        case .benchHold: return "tray.and.arrow.down.fill"
        }
    }
}

public enum SpatialMarkerPayload: Equatable, Sendable {
    case shopCard(unit: UnitRecord, role: SpatialShopBuyRole, itemsVI: [String], copiesHint: String?)
    case augmentCard(augment: AugmentRecord, rank: Int, totalCount: Int, synergyNote: String?, statLine: String?, isTrap: Bool)
}

public struct SpatialHUDMarker: Identifiable, Equatable, Sendable {
    public let id: String
    public let normX: Double
    public let normYTop: Double
    public let payload: SpatialMarkerPayload

    public init(id: String, normX: Double, normYTop: Double, payload: SpatialMarkerPayload) {
        self.id = id
        self.normX = normX
        self.normYTop = normYTop
        self.payload = payload
    }
}

public struct RecognizedTextObservation: Equatable, Sendable {
    public let text: String
    public let normX: Double
    public let normYTop: Double
    public let width: Double
    public let height: Double

    public init(text: String, normX: Double, normYTop: Double, width: Double = 0.1, height: Double = 0.04) {
        self.text = text; self.normX = normX; self.normYTop = normYTop
        self.width = width; self.height = height
    }
}

public struct MatchedAugmentAdvice: Identifiable, Equatable, Sendable {
    public let record: AugmentRecord
    public let synergyNote: String?
    public let estimatedDelta: Double
    public let statLineVI: String
    public let isTrap: Bool
    public var id: String { record.apiName }

    public init(
        record: AugmentRecord,
        synergyNote: String?,
        estimatedDelta: Double = 0.0,
        statLineVI: String = "",
        isTrap: Bool = false
    ) {
        self.record = record
        self.synergyNote = synergyNote
        self.estimatedDelta = estimatedDelta
        self.statLineVI = statLineVI
        self.isTrap = isTrap
    }
}

public struct GameTelemetry: Equatable, Sendable {
    public var sourceName: String
    public var stage: StageCode?
    public var playerHP: Int?
    public var level: Int?
    public var gold: Int?
    public var matchedAugments: [AugmentRecord]
    public var shopUnits: [UnitRecord]
    public var locatedShopSlots: [LocatedShopSlot]
    public var locatedAugments: [LocatedAugmentCard]
    public var levelAnchor: NormalizedPoint?
    public var detectedShopBounds: DetectedShopGridBounds?
    public var rawLines: [String]
    public var updatedAt: Date

    public init(
        sourceName: String = "Đang chờ cửa sổ ĐTCL...",
        stage: StageCode? = nil, playerHP: Int? = nil, level: Int? = nil, gold: Int? = nil,
        matchedAugments: [AugmentRecord] = [], shopUnits: [UnitRecord] = [],
        locatedShopSlots: [LocatedShopSlot] = [], locatedAugments: [LocatedAugmentCard] = [],
        levelAnchor: NormalizedPoint? = nil,
        detectedShopBounds: DetectedShopGridBounds? = nil,
        rawLines: [String] = [], updatedAt: Date = Date()
    ) {
        self.sourceName = sourceName; self.stage = stage; self.playerHP = playerHP
        self.level = level; self.gold = gold; self.matchedAugments = matchedAugments
        self.shopUnits = shopUnits
        self.locatedShopSlots = locatedShopSlots
        self.locatedAugments = locatedAugments
        self.levelAnchor = levelAnchor
        self.detectedShopBounds = detectedShopBounds
        self.rawLines = rawLines; self.updatedAt = updatedAt
    }

    public func isSemanticallyEqual(to other: GameTelemetry) -> Bool {
        stage == other.stage
            && playerHP == other.playerHP
            && level == other.level
            && gold == other.gold
            && shopUnits == other.shopUnits
            && matchedAugments == other.matchedAugments
            && locatedShopSlots.map(\.id) == other.locatedShopSlots.map(\.id)
            && locatedAugments.map(\.id) == other.locatedAugments.map(\.id)
    }
}

public enum TempoSignal: String, Equatable, Sendable {
    case green = "ĐÈN XANH"
    case yellow = "ĐÈN VÀNG"
    case red = "ĐÈN ĐỎ"
    case neutral = "THEO TIẾN ĐỘ"
}

public struct UnlockQuestTask: Identifiable, Equatable, Sendable {
    public let unitApi: String
    public let unitNameVI: String
    public let cost: Int
    public let requiredLevel: Int?
    public let conditionVI: String
    public var id: String { unitApi }
}

public struct CoachRecommendation: Equatable, Sendable {
    public let phaseTitle: String
    public let tempoSignal: TempoSignal
    public let tempoHeadline: String
    public let actionBullets: [String]
    public let recommendedStageIndex: Int
    public let highlightedShopUnits: [UnitRecord]
    public let augmentAdvices: [MatchedAugmentAdvice]
    public let unlockTasks: [UnlockQuestTask]
    public let spatialMarkers: [SpatialHUDMarker]
    public let bailoutWarning: String?
    public let rolldownMathSummary: String?
    public let rolldownEstimate: RolldownEstimate?
    public let economyProjection: EconomyProjection?

    public init(
        phaseTitle: String,
        tempoSignal: TempoSignal,
        tempoHeadline: String,
        actionBullets: [String],
        recommendedStageIndex: Int,
        highlightedShopUnits: [UnitRecord],
        augmentAdvices: [MatchedAugmentAdvice],
        unlockTasks: [UnlockQuestTask],
        spatialMarkers: [SpatialHUDMarker],
        bailoutWarning: String?,
        rolldownMathSummary: String? = nil,
        rolldownEstimate: RolldownEstimate? = nil,
        economyProjection: EconomyProjection? = nil
    ) {
        self.phaseTitle = phaseTitle
        self.tempoSignal = tempoSignal
        self.tempoHeadline = tempoHeadline
        self.actionBullets = actionBullets
        self.recommendedStageIndex = recommendedStageIndex
        self.highlightedShopUnits = highlightedShopUnits
        self.augmentAdvices = augmentAdvices
        self.unlockTasks = unlockTasks
        self.spatialMarkers = spatialMarkers
        self.bailoutWarning = bailoutWarning
        self.rolldownMathSummary = rolldownMathSummary
        self.rolldownEstimate = rolldownEstimate
        self.economyProjection = economyProjection
    }
}

public enum UnitTrackRole: Equatable, Sendable {
    case nextLevelAdd(level: Int, traitHint: String?)
    case flexSplash(reason: String)
    case benchHold(targetLevel: Int, isCarry: Bool, isUnlockable: Bool)
}

public struct TrackedBuyUnit: Identifiable, Equatable, Sendable {
    public var id: String { unit.apiName }
    public let unit: UnitRecord
    public let role: UnitTrackRole
    public let badgeText: String
    public let tooltipVI: String
    public let isInLiveShop: Bool
    public let holdOnlyAbove50Gold: Bool

    public init(
        unit: UnitRecord,
        role: UnitTrackRole,
        badgeText: String,
        tooltipVI: String,
        isInLiveShop: Bool,
        holdOnlyAbove50Gold: Bool = false
    ) {
        self.unit = unit
        self.role = role
        self.badgeText = badgeText
        self.tooltipVI = tooltipVI
        self.isInLiveShop = isInLiveShop
        self.holdOnlyAbove50Gold = holdOnlyAbove50Gold
    }
}

public struct StageBuyPlan: Equatable, Sendable {
    public let temporaryBoardHolders: [String: String]
    public let splashUnits: [TrackedBuyUnit]
    public let holdUnits: [TrackedBuyUnit]
    public let smartPlannerUnitApis: [String]

    public static let empty = StageBuyPlan(
        temporaryBoardHolders: [:],
        splashUnits: [],
        holdUnits: [],
        smartPlannerUnitApis: []
    )

    public init(
        temporaryBoardHolders: [String: String],
        splashUnits: [TrackedBuyUnit],
        holdUnits: [TrackedBuyUnit],
        smartPlannerUnitApis: [String]
    ) {
        self.temporaryBoardHolders = temporaryBoardHolders
        self.splashUnits = splashUnits
        self.holdUnits = holdUnits
        self.smartPlannerUnitApis = smartPlannerUnitApis
    }
}

public enum QuickSearchEntry: Identifiable, Equatable, Sendable {
    case unit(UnitRecord)
    case item(ItemRecord)
    case augment(AugmentRecord)

    public var id: String {
        switch self {
        case .unit(let u): return "u_\(u.apiName)"
        case .item(let i): return "i_\(i.apiName)"
        case .augment(let a): return "a_\(a.apiName)"
        }
    }
}
