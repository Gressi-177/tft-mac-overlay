import Foundation

public final class MetaDatabase: Sendable {
    public let snapshot: MetaSnapshot
    private let normalizedAugmentIndex: [(normVI: String, normEN: String, record: AugmentRecord)]
    private let normalizedUnitIndex: [(normVI: String, normEN: String, record: UnitRecord)]
    private let normalizedItemIndex: [(normVI: String, normEN: String, record: ItemRecord)]
    public let unitsByApi: [String: UnitRecord]
    public let unitsByNameVI: [String: UnitRecord]
    public let itemApiByNameVI: [String: String]
    public let itemByNameVI: [String: ItemRecord]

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

    public init(snapshot: MetaSnapshot) {
        self.snapshot = snapshot
        self.unitsByApi = Dictionary(uniqueKeysWithValues: snapshot.units.map { ($0.apiName, $0) })
        self.unitsByNameVI = Dictionary(snapshot.units.map { ($0.nameVI, $0) }, uniquingKeysWith: { a, _ in a })

        var itMap: [String: String] = [:]
        var itRecMap: [String: ItemRecord] = [:]
        for (api, nm, _) in Self.componentNameMap {
            itMap[nm] = api
        }
        // Prefer standard craftable/emblem item over Radiant duplicate names
        for it in snapshot.items {
            if itMap[it.nameVI] == nil || !it.apiName.lowercased().contains("radiant") {
                itMap[it.nameVI] = it.apiName
                itRecMap[it.nameVI] = it
            }
        }
        self.itemApiByNameVI = itMap
        self.itemByNameVI = itRecMap

        self.normalizedAugmentIndex = snapshot.augments.map { (Self.normalize($0.nameVI), Self.normalize($0.nameEN), $0) }
        self.normalizedUnitIndex = snapshot.units.map { (Self.normalize($0.nameVI), Self.normalize($0.nameEN), $0) }
        self.normalizedItemIndex = snapshot.items.map { (Self.normalize($0.nameVI), Self.normalize($0.nameEN), $0) }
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

    /// Loads cached snapshot from Application Support if present and valid (with v5 step-by-step plans); otherwise loads embedded `seed_snapshot.json`.
    public static func loadBestAvailable() throws -> MetaDatabase {
        if FileManager.default.fileExists(atPath: cachedSnapshotURL.path),
           let cachedData = try? Data(contentsOf: cachedSnapshotURL),
           let cached = try? JSONDecoder().decode(MetaSnapshot.self, from: cachedData),
           !cached.units.isEmpty,
           !(cached.comps.first?.steps.isEmpty ?? true) {
            return MetaDatabase(snapshot: cached)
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
        return MetaDatabase(snapshot: decoded)
    }

    public static func saveCache(_ snapshot: MetaSnapshot) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(snapshot)
        try data.write(to: cachedSnapshotURL, options: .atomic)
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

        for entry in normalizedAugmentIndex {
            if norm == entry.normVI || (!entry.normEN.isEmpty && norm == entry.normEN) {
                return entry.record
            }
        }

        var best: (score: Double, record: AugmentRecord)?
        for entry in normalizedAugmentIndex {
            for target in [entry.normVI, entry.normEN] where target.count >= 5 {
                if norm.contains(target) || (norm.count >= 6 && target.contains(norm)) {
                    let ratio = Double(min(norm.count, target.count)) / Double(max(norm.count, target.count))
                    if ratio >= 0.80 && (best == nil || ratio > best!.score) {
                        best = (ratio, entry.record)
                    }
                } else if abs(norm.count - target.count) <= 2 {
                    let dist = Self.levenshtein(norm, target)
                    let sim = 1.0 - Double(dist) / Double(max(norm.count, target.count))
                    if sim >= 0.84 && (best == nil || sim > best!.score) {
                        best = (sim, entry.record)
                    }
                }
            }
        }
        return best?.record
    }

    public func matchShopUnit(from rawLine: String) -> UnitRecord? {
        let norm = Self.normalize(rawLine)
        guard norm.count >= 3 && norm.count <= 22 else { return nil }
        for entry in normalizedUnitIndex {
            if norm == entry.normVI || (!entry.normEN.isEmpty && norm == entry.normEN) {
                return entry.record
            }
        }
        for entry in normalizedUnitIndex {
            for target in [entry.normVI, entry.normEN] where target.count >= 4 {
                if abs(norm.count - target.count) <= 2 && Self.levenshtein(norm, target) <= 1 {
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

    private static func levenshtein(_ aStr: String, _ bStr: String) -> Int {
        let a = Array(aStr)
        let b = Array(bStr)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var curr = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            curr[0] = i
            for j in 1...b.count {
                let cost = (a[i - 1] == b[j - 1]) ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &curr)
        }
        return prev[b.count]
    }
}
