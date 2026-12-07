import Foundation

public final class MetaDatabase: Sendable {
    public let snapshot: MetaSnapshot
    private let normalizedAugmentIndex: [(normVI: String, normEN: String, utf8VI: [UInt8], utf8EN: [UInt8], record: AugmentRecord)]
    private let normalizedUnitIndex: [(normVI: String, normEN: String, utf8VI: [UInt8], utf8EN: [UInt8], record: UnitRecord)]
    private let normalizedItemIndex: [(normVI: String, normEN: String, record: ItemRecord)]
    private let exactUnitByNorm: [String: UnitRecord]
    private let exactAugmentByNorm: [String: AugmentRecord]
    private let augmentTrigramIndex: [UInt32: [Int]]
    public let unitsByApi: [String: UnitRecord]
    public let unitsByNameVI: [String: UnitRecord]
    public let itemApiByNameVI: [String: String]
    public let itemByNameVI: [String: ItemRecord]
    public let traitsByNameVI: [String: TraitRecord]
    public let curatedPlaybooks: [UserPlaybook]
    public let curatedPlaybooksByCompId: [String: UserPlaybook]

    // Precomputed normalized search indexes & comp metadata to eliminate SwiftUI per-frame allocations
    public let compSearchHaystackById: [String: String]
    public let compTitleNormById: [String: String]
    public let compActiveTraitsById: [String: [ActiveTraitBadge]]
    public let compDifficultyById: [String: CompDifficulty]
    public let curatedSearchHaystackById: [String: String]
    public let curatedTitleNormById: [String: String]
    public let unitSearchHaystackByApi: [String: String]
    public let unitNameNormByApi: [String: String]
    public let itemSearchHaystackByApi: [String: String]
    public let itemNameNormByApi: [String: String]
    public let augmentSearchHaystackByApi: [String: String]
    public let augmentNameNormByApi: [String: String]

    public struct ActiveTraitBadge: Identifiable, Equatable, Sendable {
        public var id: String { trait.apiName }
        public let trait: TraitRecord
        public let count: Int
        public let activeBp: Int
        public let tierStyle: String // "prismatic" | "gold" | "silver" | "bronze" | "unique"
    }

    public static let componentNameMap: [(api: String, nameVI: String, shortLabel: String)] = [
        ("DA_Component_BFSword", "Kiếm B.F.", "Kiếm"),
        ("DA_Component_RecurveBow", "Cung Gỗ", "Cung"),
        ("DA_Component_NeedlesslyLargeRod", "Gậy Quá Khổ", "Gậy"),
        ("DA_Component_TearOfTheGoddess", "Nước Mắt Nữ Thần", "Nước Mắt"),
        ("DA_Component_ChainVest", "Giáp Lưới", "Giáp"),
        ("DA_Component_NegatronCloak", "Áo Choàng Bạc", "Áo Choàng"),
        ("DA_Component_GiantsBelt", "Đai Khổng Lồ", "Đai"),
        ("DA_Component_SparringGloves", "Găng Đấu Tập", "Găng"),
        ("DA_Component_Spatula", "Xẻng Vàng", "Xẻng"),
        ("DA_Component_FryingPan", "Chảo Vàng", "Chảo")
    ]

    public init(snapshot: MetaSnapshot, curatedPlaybooks: [UserPlaybook]? = nil) {
        let academyEnriched = TFTAcademyKnowledgeService.shared.enrichSnapshot(snapshot)
        let kb = Set19KnowledgeBase.shared
        var triosByUnit: [String: [[String]]] = [:]
        for comp in academyEnriched.comps {
            for cr in comp.carries where !cr.itemsVI.isEmpty {
                let trio = Array(cr.itemsVI.prefix(3))
                if !(triosByUnit[cr.unitApi] ?? []).contains(trio) {
                    triosByUnit[cr.unitApi, default: []].append(trio)
                }
            }
        }
        let hydratedUnits = academyEnriched.units.map { u in
            let kbDeltas = u.itemDeltas.isEmpty ? (kb.deltasByUnitApi[u.apiName] ?? []) : u.itemDeltas
            let trios = u.itemTrios.isEmpty ? Array((triosByUnit[u.apiName] ?? []).prefix(3)) : u.itemTrios
            if kbDeltas.isEmpty && trios.isEmpty { return u }
            return u.withEnrichedItemData(deltas: kbDeltas, trios: trios)
        }
        let hydratedSnapshot = MetaSnapshot(
            tftSet: academyEnriched.tftSet,
            syncedAtISO: academyEnriched.syncedAtISO,
            totalMatchesAnalyzed: academyEnriched.totalMatchesAnalyzed,
            units: hydratedUnits,
            items: academyEnriched.items,
            augments: academyEnriched.augments,
            traits: academyEnriched.traits,
            comps: academyEnriched.comps
        )
        self.snapshot = hydratedSnapshot
        let compsById = Dictionary(uniqueKeysWithValues: hydratedSnapshot.comps.map { ($0.id, $0) })
        let compsByTitle = Dictionary(hydratedSnapshot.comps.map { ($0.title, $0) }, uniquingKeysWith: { a, _ in a })
        let rawCurated = curatedPlaybooks ?? {
            let dbList = TFTLocalDatabase.shared.loadCuratedPlaybooks()
            return dbList.isEmpty ? TFTLocalDatabase.loadBundledCuratedPlaybooks() : dbList
        }()
        let loadedCurated = rawCurated.map {
            TFTAcademyKnowledgeService.shared.enrichPlaybook($0, compsById: compsById, compsByTitle: compsByTitle)
        }
        self.curatedPlaybooks = loadedCurated
        var curatedMap: [String: UserPlaybook] = [:]
        for pb in loadedCurated {
            if let cid = pb.linkedCompId, !cid.isEmpty, curatedMap[cid] == nil {
                curatedMap[cid] = pb
            }
        }
        self.curatedPlaybooksByCompId = curatedMap
        self.unitsByApi = Dictionary(uniqueKeysWithValues: hydratedUnits.map { ($0.apiName, $0) })
        self.unitsByNameVI = Dictionary(hydratedUnits.map { ($0.nameVI, $0) }, uniquingKeysWith: { a, _ in a })

        var itMap: [String: String] = [:]
        var itRecMap: [String: ItemRecord] = [:]
        for (api, nm, _) in Self.componentNameMap {
            itMap[nm] = api
        }
        // Prefer standard craftable/emblem item over Radiant duplicate names
        for it in hydratedSnapshot.items {
            if itMap[it.nameVI] == nil || !it.apiName.lowercased().contains("radiant") {
                itMap[it.nameVI] = it.apiName
                itRecMap[it.nameVI] = it
            }
        }
        let traitsMap = Dictionary(hydratedSnapshot.traits.map { ($0.nameVI, $0) }, uniquingKeysWith: { a, _ in a })
        let unitsMap = Dictionary(uniqueKeysWithValues: hydratedUnits.map { ($0.apiName, $0) })
        self.itemApiByNameVI = itMap
        self.itemByNameVI = itRecMap
        self.traitsByNameVI = traitsMap

        var exactUnitMap: [String: UnitRecord] = [:]
        var uIdx: [(normVI: String, normEN: String, utf8VI: [UInt8], utf8EN: [UInt8], record: UnitRecord)] = []
        var unitHayMap: [String: String] = [:]
        var unitNameNormMap: [String: String] = [:]
        uIdx.reserveCapacity(hydratedUnits.count)
        unitHayMap.reserveCapacity(hydratedUnits.count)
        unitNameNormMap.reserveCapacity(hydratedUnits.count)
        for u in hydratedUnits {
            let nVI = Self.normalize(u.nameVI)
            let nEN = Self.normalize(u.nameEN)
            if !nVI.isEmpty, exactUnitMap[nVI] == nil { exactUnitMap[nVI] = u }
            if !nEN.isEmpty, exactUnitMap[nEN] == nil { exactUnitMap[nEN] = u }
            uIdx.append((nVI, nEN, Array(nVI.utf8), Array(nEN.utf8), u))
            unitNameNormMap[u.apiName] = nVI
            unitHayMap[u.apiName] = Self.normalize("\(u.nameVI) \(u.nameEN) \(u.traitsVI.joined(separator: " ")) \(u.unlockVI ?? "")")
        }

        var exactAugMap: [String: AugmentRecord] = [:]
        var augIdx: [(normVI: String, normEN: String, utf8VI: [UInt8], utf8EN: [UInt8], record: AugmentRecord)] = []
        var triMap: [UInt32: [Int]] = [:]
        var augHayMap: [String: String] = [:]
        var augNameNormMap: [String: String] = [:]
        augIdx.reserveCapacity(hydratedSnapshot.augments.count)
        augHayMap.reserveCapacity(hydratedSnapshot.augments.count)
        augNameNormMap.reserveCapacity(hydratedSnapshot.augments.count)
        for (idx, a) in hydratedSnapshot.augments.enumerated() {
            let nVI = Self.normalize(a.nameVI)
            let nEN = Self.normalize(a.nameEN)
            if !nVI.isEmpty, exactAugMap[nVI] == nil { exactAugMap[nVI] = a }
            if !nEN.isEmpty, exactAugMap[nEN] == nil { exactAugMap[nEN] = a }
            let u8VI = Array(nVI.utf8)
            let u8EN = Array(nEN.utf8)
            augIdx.append((nVI, nEN, u8VI, u8EN, a))
            for tri in Self.trigrams(u8VI) { triMap[tri, default: []].append(idx) }
            for tri in Self.trigrams(u8EN) { triMap[tri, default: []].append(idx) }
            augNameNormMap[a.apiName] = nVI
            augHayMap[a.apiName] = Self.normalize("\(a.nameVI) \(a.nameEN) \(a.descVI)")
        }

        var normItemIdx: [(normVI: String, normEN: String, record: ItemRecord)] = []
        var itHayMap: [String: String] = [:]
        var itNameNormMap: [String: String] = [:]
        normItemIdx.reserveCapacity(hydratedSnapshot.items.count)
        itHayMap.reserveCapacity(hydratedSnapshot.items.count)
        itNameNormMap.reserveCapacity(hydratedSnapshot.items.count)
        for it in hydratedSnapshot.items {
            let nVI = Self.normalize(it.nameVI)
            let nEN = Self.normalize(it.nameEN)
            normItemIdx.append((nVI, nEN, it))
            itNameNormMap[it.apiName] = nVI
            let isArtifact = it.apiName.lowercased().contains("artifact") || it.category.lowercased().contains("tạo tác")
            itHayMap[it.apiName] = Self.normalize("\(it.nameVI) \(it.nameEN) \(it.category) \(it.descVI) \(it.topHoldersVI.joined(separator: " ")) \(isArtifact ? "ornn tao tac" : "")")
        }

        var cHayMap: [String: String] = [:]
        var cTitleNormMap: [String: String] = [:]
        var cTraitsMap: [String: [ActiveTraitBadge]] = [:]
        var cDiffMap: [String: CompDifficulty] = [:]
        cHayMap.reserveCapacity(hydratedSnapshot.comps.count)
        cTitleNormMap.reserveCapacity(hydratedSnapshot.comps.count)
        cTraitsMap.reserveCapacity(hydratedSnapshot.comps.count)
        cDiffMap.reserveCapacity(hydratedSnapshot.comps.count)
        for c in hydratedSnapshot.comps {
            cTitleNormMap[c.id] = Self.normalize(c.title)
            var hayParts = [c.title, c.style, c.unitsVI.joined(separator: " ")]
            for api in c.unitApis {
                if let u = unitsMap[api] {
                    hayParts.append(u.nameVI)
                    hayParts.append(u.nameEN)
                    hayParts.append(u.traitsVI.joined(separator: " "))
                }
            }
            cHayMap[c.id] = Self.normalize(hayParts.joined(separator: " "))
            cTraitsMap[c.id] = Self.computeActiveTraits(for: c.unitApis, unitsByApi: unitsMap, traitsByNameVI: traitsMap)
            cDiffMap[c.id] = Self.computeCompDifficulty(c, unitsByApi: unitsMap)
        }

        var pbHayMap: [String: String] = [:]
        var pbTitleNormMap: [String: String] = [:]
        pbHayMap.reserveCapacity(loadedCurated.count)
        pbTitleNormMap.reserveCapacity(loadedCurated.count)
        for pb in loadedCurated {
            pbTitleNormMap[pb.id] = Self.normalize(pb.title)
            var parts = [
                pb.title,
                pb.authorTag,
                pb.playstyle.rawValue,
                pb.carries.map(\.unitNameVI).joined(separator: " "),
                pb.unlockSecrets.joined(separator: " ")
            ]
            for api in pb.stages.last?.unitApis ?? [] {
                if let u = unitsMap[api] {
                    parts.append(u.nameVI)
                    parts.append(u.nameEN)
                    parts.append(u.traitsVI.joined(separator: " "))
                }
            }
            pbHayMap[pb.id] = Self.normalize(parts.joined(separator: " "))
        }

        self.exactUnitByNorm = exactUnitMap
        self.exactAugmentByNorm = exactAugMap
        self.augmentTrigramIndex = triMap
        self.normalizedAugmentIndex = augIdx
        self.normalizedUnitIndex = uIdx
        self.normalizedItemIndex = normItemIdx
        self.compSearchHaystackById = cHayMap
        self.compTitleNormById = cTitleNormMap
        self.compActiveTraitsById = cTraitsMap
        self.compDifficultyById = cDiffMap
        self.curatedSearchHaystackById = pbHayMap
        self.curatedTitleNormById = pbTitleNormMap
        self.unitSearchHaystackByApi = unitHayMap
        self.unitNameNormByApi = unitNameNormMap
        self.itemSearchHaystackByApi = itHayMap
        self.itemNameNormByApi = itNameNormMap
        self.augmentSearchHaystackByApi = augHayMap
        self.augmentNameNormByApi = augNameNormMap
    }

    public func itemIconURL(forNameVI name: String) -> URL? {
        if let api = itemApiByNameVI[name] {
            return Self.cdnItemURL(apiName: api)
        }
        // Fuzzy match for shortened item names like "Sterak" -> "Móng Vuốt Sterak"
        let q = Self.normalize(name)
        if q.count >= 4, let hit = normalizedItemIndex.first(where: { $0.normVI.contains(q) && !$0.record.apiName.lowercased().contains("radiant") }) {
            return Self.cdnItemURL(apiName: hit.record.apiName)
        }
        return nil
    }

    public static func cdnUnitURL(apiName: String) -> URL? {
        URL(string: "https://cdn.metatft.com/file/metatft/champions/\(apiName.lowercased()).png")
    }

    public static func cdnUnitSplashURL(apiName: String, width: Int = 480) -> URL? {
        URL(string: "https://cdn.metatft.com/cdn-cgi/image/width=\(width),quality=80/https://cdn.metatft.com/file/metatft/championsplashes/\(apiName.lowercased()).png")
    }

    public static func cdnTraitURL(apiName: String) -> URL? {
        URL(string: "https://cdn.metatft.com/file/metatft/traits/\(apiName.lowercased()).png")
    }

    public func activeTraits(for unitApis: [String]) -> [ActiveTraitBadge] {
        Self.computeActiveTraits(for: unitApis, unitsByApi: unitsByApi, traitsByNameVI: traitsByNameVI)
    }

    private static func computeCompDifficulty(_ comp: MetaCompRecord, unitsByApi: [String: UnitRecord]) -> CompDifficulty {
        let sevenCostUnlocks = comp.unitApis.filter {
            guard let u = unitsByApi[$0] else { return false }
            return u.isUnlockable && u.cost >= 5
        }.count
        if comp.style.contains("Fast 9") || sevenCostUnlocks >= 2 {
            return .hard
        }
        let unlockCount = comp.unitApis.filter { unitsByApi[$0]?.isUnlockable == true }.count
        if comp.title.contains("Lõi Anh Hùng") || unlockCount >= 3 {
            return .medium
        }
        return .easy
    }

    private static func computeActiveTraits(
        for unitApis: [String],
        unitsByApi: [String: UnitRecord],
        traitsByNameVI: [String: TraitRecord]
    ) -> [ActiveTraitBadge] {
        var seenApis = Set<String>()
        var counts: [String: Int] = [:]
        for api in unitApis {
            guard !seenApis.contains(api), let u = unitsByApi[api] else { continue }
            seenApis.insert(api)
            for trName in u.traitsVI {
                counts[trName, default: 0] += 1
            }
        }
        var badges: [(order: Int, badge: ActiveTraitBadge)] = []
        for (trName, count) in counts {
            guard let tr = traitsByNameVI[trName] else { continue }
            let bps = tr.breakpoints.isEmpty ? [2] : tr.breakpoints
            guard count >= bps[0] else { continue }
            let style: String
            let order: Int
            let activeBp: Int
            if tr.isUnique {
                style = "unique"; order = 1; activeBp = 1
            } else {
                var bpIdx = 0
                for (i, bp) in bps.enumerated() where count >= bp { bpIdx = i }
                activeBp = bps[bpIdx]
                if bps.count == 1 {
                    style = "gold"; order = 2
                } else if bpIdx == bps.count - 1 {
                    style = activeBp >= 7 ? "prismatic" : "gold"
                    order = style == "prismatic" ? 0 : 2
                } else if bpIdx == 0 {
                    style = "bronze"; order = 4
                } else if bpIdx == 1 && bps.count >= 3 {
                    style = "silver"; order = 3
                } else {
                    style = "gold"; order = 2
                }
            }
            badges.append((order, ActiveTraitBadge(trait: tr, count: count, activeBp: activeBp, tierStyle: style)))
        }
        return badges
            .sorted {
                if $0.order != $1.order { return $0.order < $1.order }
                if $0.badge.count != $1.badge.count { return $0.badge.count > $1.badge.count }
                return $0.badge.trait.nameVI < $1.badge.trait.nameVI
            }
            .map(\.badge)
    }

    public static func cdnItemURL(apiName: String) -> URL? {
        URL(string: "https://cdn.metatft.com/file/metatft/items/\(apiName.lowercased()).png")
    }

    public static func cdnAugmentURL(apiName: String) -> URL? {
        URL(string: "https://cdn.metatft.com/file/metatft/augments/\(apiName.lowercased()).png")
    }

    public static var appSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("TFTOverlay", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static var cachedSnapshotURL: URL {
        appSupportDirectory.appendingPathComponent("meta_cache.json")
    }

    /// Loads seasonal snapshot & curated Challenger guides from local SQLite (`tft_local.sqlite`), falling back to bundled `seed_snapshot.json`.
    public static func loadBestAvailable() throws -> MetaDatabase {
        let localDb = TFTLocalDatabase.shared
        if let cached = localDb.loadSnapshot(),
           !cached.units.isEmpty,
           !(cached.comps.first?.steps.isEmpty ?? true) {
            return MetaDatabase(snapshot: cached, curatedPlaybooks: localDb.loadCuratedPlaybooks())
        }

        let seedCandidates: [URL?] = [
            Bundle.main.url(forResource: "seed_snapshot", withExtension: "json"),
            Bundle.module.url(forResource: "seed_snapshot", withExtension: "json")
        ]
        guard let url = seedCandidates.compactMap({ $0 }).first else {
            throw NSError(domain: "MetaDatabase", code: 404, userInfo: [NSLocalizedDescriptionKey: "Không tìm thấy seed_snapshot.json"])
        }
        let data = try Data(contentsOf: url)
        let decoded = try JSONDecoder().decode(MetaSnapshot.self, from: data)
        try? localDb.saveSnapshot(decoded)
        return MetaDatabase(snapshot: decoded, curatedPlaybooks: localDb.loadCuratedPlaybooks())
    }

    public static func saveCache(_ snapshot: MetaSnapshot) throws {
        try TFTLocalDatabase.shared.saveSnapshot(snapshot)
    }

    public static func normalize(_ input: String) -> String {
        let replaced = input
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
        let folded = replaced.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let allowed = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(allowed)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .lowercased()
    }

    public func matchAugment(from rawLine: String) -> AugmentRecord? {
        let norm = Self.normalize(rawLine)
        guard norm.count >= 4 else { return nil }
        let ignoredHeaders: Set<String> = ["chon mot nang cap", "choose an augment", "select an augment", "mo phong man hinh dtcl"]
        if ignoredHeaders.contains(norm) { return nil }

        // O(1) exact dictionary hit
        if let exact = exactAugmentByNorm[norm] {
            return exact
        }

        let normU8 = Array(norm.utf8)
        let normTris = Self.trigrams(normU8)
        var candidateCounts: [Int: Int] = [:]
        for tri in normTris {
            if let posting = augmentTrigramIndex[tri] {
                for idx in posting {
                    candidateCounts[idx, default: 0] += 1
                }
            }
        }

        // Gather candidates from trigram hits; if none/very few (short string with middle typos), scan bounded-length items
        var candidateIndices: [Int]
        if !candidateCounts.isEmpty {
            candidateIndices = candidateCounts.sorted { $0.value > $1.value }.prefix(48).map(\.key)
        } else {
            candidateIndices = Array(normalizedAugmentIndex.indices)
        }

        var best: (score: Double, record: AugmentRecord)?
        let evaluateCandidate: (Int) -> Void = { idx in
            let entry = self.normalizedAugmentIndex[idx]
            for (targetStr, targetU8) in [(entry.normVI, entry.utf8VI), (entry.normEN, entry.utf8EN)] where targetStr.count >= 5 {
                if norm.contains(targetStr) || (norm.count >= 6 && targetStr.contains(norm)) {
                    let ratio = Double(min(norm.count, targetStr.count)) / Double(max(norm.count, targetStr.count))
                    if ratio >= 0.80 && (best == nil || ratio > best!.score) {
                        best = (ratio, entry.record)
                    }
                } else if abs(normU8.count - targetU8.count) <= 2,
                          let dist = Self.boundedUTF8Distance(normU8, targetU8, maxDistance: 2) {
                    let sim = 1.0 - Double(dist) / Double(max(normU8.count, targetU8.count))
                    if sim >= 0.84 && (best == nil || sim > best!.score) {
                        best = (sim, entry.record)
                    }
                }
            }
        }

        for idx in candidateIndices {
            evaluateCandidate(idx)
        }

        if best == nil && !candidateCounts.isEmpty {
            for idx in normalizedAugmentIndex.indices where abs(normalizedAugmentIndex[idx].utf8VI.count - normU8.count) <= 2 || abs(normalizedAugmentIndex[idx].utf8EN.count - normU8.count) <= 2 {
                evaluateCandidate(idx)
            }
        }

        return best?.record
    }

    public func matchShopUnit(from rawLine: String) -> UnitRecord? {
        let norm = Self.normalize(rawLine)
        guard norm.count >= 3 && norm.count <= 22 else { return nil }

        // O(1) exact dictionary hit
        if let exact = exactUnitByNorm[norm] {
            return exact
        }

        let normU8 = Array(norm.utf8)
        for entry in normalizedUnitIndex {
            for targetU8 in [entry.utf8VI, entry.utf8EN] where targetU8.count >= 4 {
                if abs(normU8.count - targetU8.count) <= 2,
                   Self.boundedUTF8Distance(normU8, targetU8, maxDistance: 1) != nil {
                    return entry.record
                }
            }
        }
        return nil
    }

    /// Instant search across Units, Items, and Augments for the In-Overlay Quick Lookup bar.
    public func quickSearch(_ query: String, limit: Int = 12) -> [QuickSearchEntry] {
        let q = Self.normalize(query)
        guard !q.isEmpty else { return [] }
        var out: [QuickSearchEntry] = []

        for u in normalizedUnitIndex where u.normVI.contains(q) || u.normEN.contains(q) {
            out.append(.unit(u.record))
            if out.count >= limit { return out }
        }
        for it in normalizedItemIndex where it.normVI.contains(q) || it.normEN.contains(q) {
            out.append(.item(it.record))
            if out.count >= limit { return out }
        }
        for aug in normalizedAugmentIndex where aug.normVI.contains(q) || aug.normEN.contains(q) {
            out.append(.augment(aug.record))
            if out.count >= limit { return out }
        }
        return out
    }

    private static func trigrams(_ bytes: [UInt8]) -> [UInt32] {
        guard bytes.count >= 3 else { return [] }
        var out: [UInt32] = []
        out.reserveCapacity(bytes.count - 2)
        for i in 0...(bytes.count - 3) {
            let tri = (UInt32(bytes[i]) << 16) | (UInt32(bytes[i + 1]) << 8) | UInt32(bytes[i + 2])
            out.append(tri)
        }
        return out
    }

    private static func boundedUTF8Distance(_ a: [UInt8], _ b: [UInt8], maxDistance: Int) -> Int? {
        if a.isEmpty { return b.count <= maxDistance ? b.count : nil }
        if b.isEmpty { return a.count <= maxDistance ? a.count : nil }
        if abs(a.count - b.count) > maxDistance { return nil }
        var prev = Array(0...b.count)
        var curr = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            curr[0] = i
            var rowMin = i
            let ai = a[i - 1]
            for j in 1...b.count {
                let cost = (ai == b[j - 1]) ? 0 : 1
                let val = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
                curr[j] = val
                if val < rowMin { rowMin = val }
            }
            if rowMin > maxDistance {
                return nil
            }
            swap(&prev, &curr)
        }
        let dist = prev[b.count]
        return dist <= maxDistance ? dist : nil
    }
}
