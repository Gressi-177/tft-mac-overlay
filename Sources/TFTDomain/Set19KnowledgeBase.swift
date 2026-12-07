import Foundation

public struct CashoutTierRecord: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String { label }
    public let label: String
    public let approxGold: String
    public let rewards: [String]

    public init(label: String, approxGold: String, rewards: [String]) {
        self.label = label
        self.approxGold = approxGold
        self.rewards = rewards
    }
}

public struct CashoutTableRecord: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let tiers: [CashoutTierRecord]

    public init(id: String, title: String, subtitle: String, tiers: [CashoutTierRecord]) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.tiers = tiers
    }
}

public struct EncounterRecord: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String { apiName }
    public let apiName: String
    public let nameVI: String
    public let nameEN: String
    public let descVI: String
    public let tags: [String]

    public init(apiName: String, nameVI: String, nameEN: String, descVI: String, tags: [String] = []) {
        self.apiName = apiName
        self.nameVI = nameVI
        self.nameEN = nameEN
        self.descVI = descVI
        self.tags = tags
    }
}

public enum QuickSearchCategory: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case all = "all"
    case comp = "comp"
    case cashout = "cashout"
    case unit = "unit"
    case item = "item"
    case artifact = "artifact"
    case augment = "augment"
    case encounter = "encounter"

    public var labelVI: String {
        switch self {
        case .all: return "Tất cả"
        case .comp: return "Đội hình"
        case .cashout: return "Nổ hũ"
        case .unit: return "Tướng & Δ"
        case .item: return "Trang bị"
        case .artifact: return "Đồ Ornn"
        case .augment: return "Lõi"
        case .encounter: return "Kỳ ngộ"
        }
    }
}

public struct QuickSearchHit: Identifiable, Equatable, Sendable {
    public let id: String
    public let category: QuickSearchCategory
    public let title: String
    public let subtitle: String
    public let badge: String
    public let detailLines: [String]
    public let compIdToPin: String?
    public let teamCode: String?
    public let unitApi: String?
    public let itemApi: String?
    public let playerLookupQuery: String?
    public let score: Int

    public init(
        id: String,
        category: QuickSearchCategory,
        title: String,
        subtitle: String,
        badge: String,
        detailLines: [String],
        compIdToPin: String?,
        teamCode: String?,
        unitApi: String?,
        itemApi: String?,
        playerLookupQuery: String? = nil,
        score: Int
    ) {
        self.id = id
        self.category = category
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
        self.detailLines = detailLines
        self.compIdToPin = compIdToPin
        self.teamCode = teamCode
        self.unitApi = unitApi
        self.itemApi = itemApi
        self.playerLookupQuery = playerLookupQuery
        self.score = score
    }
}

private struct RawSet19ExtrasFile: Decodable {
    let encounters: [EncounterRecord]?
    let unitAltItemsByComp: [String: [String: [RawUnitAltDelta]]]?
}

private struct RawUnitAltDelta: Decodable {
    let nameVI: String
    let avg: Double?
    let delta: Double?
}

public struct PrecomputedTextSearch: Sendable {
    public let titleNorm: String
    public let hayNorm: String

    public init(titleNorm: String, hayNorm: String) {
        self.titleNorm = titleNorm
        self.hayNorm = hayNorm
    }
}

/// Offline knowledge base bundling Set 19 cashout tables (Heartsteel, True Damage, 8-Bit, Hyperpop, TF, Crab Rave),
/// 25 Set 19 Encounters, and per-unit conditional item deltas extracted from `set19_extras.json`.
public final class Set19KnowledgeBase: Sendable {
    public static let shared = Set19KnowledgeBase()

    public let cashoutTables: [CashoutTableRecord]
    public let encounters: [EncounterRecord]
    public let deltasByUnitApi: [String: [UnitItemDelta]]
    public let cashoutSearchById: [String: PrecomputedTextSearch]
    public let encounterSearchByApi: [String: PrecomputedTextSearch]

    public static let earlySlamItemNamesNorm: Set<String> = [
        "giap mau warmog",
        "thu tuong thach giap",
        "ao choang lua",
        "ngon giao shojin",
        "bua do",
        "vo cuc kiem",
        "mong vuot sterak",
        "quyen nang khong lo",
        "no set",
        "giap tam linh",
        "loi the ho ve",
        "dao dien statikk",
        "bua xanh",
        "gang bao thach",
        "kiem sung hextech",
        "cung xanh",
        "cuong dao guinsoo",
        "vuong mien hoang gia"
    ]

    public init(extrasData: Data? = nil) {
        let cashouts = Self.defaultCashoutTables
        self.cashoutTables = cashouts

        var cashSearch: [String: PrecomputedTextSearch] = [:]
        cashSearch.reserveCapacity(cashouts.count)
        for t in cashouts {
            let titleNorm = MetaDatabase.normalize(t.title)
            let hayNorm = MetaDatabase.normalize("\(t.title) \(t.subtitle) \(t.tiers.map(\.label).joined(separator: " ")) \(t.tiers.flatMap(\.rewards).joined(separator: " ")) no hu cashout")
            cashSearch[t.id] = PrecomputedTextSearch(titleNorm: titleNorm, hayNorm: hayNorm)
        }
        self.cashoutSearchById = cashSearch

        let resolvedData: Data? = extrasData ?? {
            let candidates: [URL?] = [
                Bundle.main.url(forResource: "set19_extras", withExtension: "json"),
                Bundle.module.url(forResource: "set19_extras", withExtension: "json")
            ]
            for urlOpt in candidates {
                if let url = urlOpt, let d = try? Data(contentsOf: url) {
                    return d
                }
            }
            return nil
        }()

        guard let data = resolvedData,
              let parsed = try? JSONDecoder().decode(RawSet19ExtrasFile.self, from: data) else {
            self.encounters = []
            self.encounterSearchByApi = [:]
            self.deltasByUnitApi = [:]
            return
        }

        let loadedEncounters = parsed.encounters ?? []
        self.encounters = loadedEncounters
        var encSearch: [String: PrecomputedTextSearch] = [:]
        encSearch.reserveCapacity(loadedEncounters.count)
        for enc in loadedEncounters {
            encSearch[enc.apiName] = PrecomputedTextSearch(
                titleNorm: MetaDatabase.normalize(enc.nameVI),
                hayNorm: MetaDatabase.normalize("\(enc.nameVI) \(enc.nameEN) \(enc.descVI) ky ngo")
            )
        }
        self.encounterSearchByApi = encSearch

        // Aggregate per-(unitApi, itemNameVI) deltas across comps
        var accum: [String: [String: (sumAvg: Double, sumDelta: Double, count: Int)]] = [:]
        if let byComp = parsed.unitAltItemsByComp {
            for (_, unitMap) in byComp {
                for (unitApi, entries) in unitMap {
                    for entry in entries {
                        let existing = accum[unitApi]?[entry.nameVI] ?? (0, 0, 0)
                        accum[unitApi, default: [:]][entry.nameVI] = (
                            existing.sumAvg + (entry.avg ?? 4.2),
                            existing.sumDelta + (entry.delta ?? 0.0),
                            existing.count + 1
                        )
                    }
                }
            }
        }

        var finalDeltas: [String: [UnitItemDelta]] = [:]
        for (unitApi, itemDict) in accum {
            var rows: [UnitItemDelta] = []
            rows.reserveCapacity(itemDict.count)
            for (itemName, agg) in itemDict where agg.count > 0 {
                let n = Double(agg.count)
                let avgP = ((agg.sumAvg / n) * 100.0).rounded() / 100.0
                let dVal = ((agg.sumDelta / n) * 100.0).rounded() / 100.0
                let isSlam = Self.earlySlamItemNamesNorm.contains(MetaDatabase.normalize(itemName))
                rows.append(UnitItemDelta(nameVI: itemName, avgPlacement: avgP, delta: dVal, isSlammableEarly: isSlam))
            }
            rows.sort {
                if $0.delta != $1.delta { return $0.delta < $1.delta }
                return $0.avgPlacement < $1.avgPlacement
            }
            finalDeltas[unitApi] = Array(rows.prefix(8))
        }
        self.deltasByUnitApi = finalDeltas
    }

    public static func isSlammableEarlyItem(_ nameVI: String) -> Bool {
        earlySlamItemNamesNorm.contains(MetaDatabase.normalize(nameVI))
    }

    public static let defaultCashoutTables: [CashoutTableRecord] = [
        CashoutTableRecord(
            id: "truedamage_bling",
            title: "True Damage · Đổi Bling",
            subtitle: "Chọn Mặt A (tích khi thắng) hoặc Mặt B (tích khi thua). Cứ 4 vòng mở hũ hoặc giữ tiếp để nâng bậc.",
            tiers: [
                CashoutTierRecord(label: "Bậc 0 (0+ Bling)", approxGold: "≈ 1v", rewards: ["50% Nam Châm Ma Thuật", "50% Búa Rèn"]),
                CashoutTierRecord(label: "Bậc 1 (30+ Bling)", approxGold: "≈ 2v", rewards: ["33% ×2 Vàng", "33% Tướng 2 vàng", "33% Qiyana / Senna"]),
                CashoutTierRecord(label: "Bậc 2 (60+ Bling)", approxGold: "≈ 5v", rewards: ["33% Tướng 3v + 2v", "33% ×5 Vàng", "33% Máy Sao Chép Cỡ Nhỏ"]),
                CashoutTierRecord(label: "Bậc 3 (100+ Bling)", approxGold: "≈ 8v", rewards: ["25% Mảnh Đồ", "25% ×9 Vàng", "25% ×3 Tướng 3v"]),
                CashoutTierRecord(label: "Bậc 4 (150+ Bling)", approxGold: "≈ 12v", rewards: ["25% ×2 Tướng 3v + 6v", "25% Mảnh Đồ + 6v", "25% Qiyana / Ekko + Vàng"]),
                CashoutTierRecord(label: "Bậc 5 (220+ Bling)", approxGold: "≈ 22v", rewards: ["40% Đồ Hoàn Chỉnh + 8v", "30% Gói Tạo Tác Ornn", "30% Máy Sao Chép + 10v"]),
                CashoutTierRecord(label: "Bậc 6 (320+ Bling)", approxGold: "≈ 45v+", rewards: ["40% Trang Bị Ánh Sáng + 18v", "30% Vương Miện Chiến Thuật + 12v", "30% Ấn + 2 Tướng 5v"])
            ]
        ),
        CashoutTableRecord(
            id: "8bit_highscore",
            title: "8-Bit · Phá Kỷ Lục",
            subtitle: "Tích tổng sát thương gây ra của cả đội qua các giao tranh để mở khóa mốc máy thùng.",
            tiers: [
                CashoutTierRecord(label: "Mốc 1–3 (Khởi động)", approxGold: "≈ 4v", rewards: ["Sát thương cộng thêm 8-Bit", "Hộp vàng nhỏ + Mảnh đồ"]),
                CashoutTierRecord(label: "Mốc 4–6 (Tăng tốc)", approxGold: "≈ 14v", rewards: ["1–2 Trang Bị Thành Phần", "Tướng 4v (Caitlyn / Corki / Ezreal)"]),
                CashoutTierRecord(label: "Mốc 7–9 (Nổ thưởng)", approxGold: "≈ 32v", rewards: ["Gói Tạo Tác + Máy Sao Chép Tướng", "16–24 Vàng trực tiếp"]),
                CashoutTierRecord(label: "Grand Jackpot (345.678)", approxGold: "≈ 120v+", rewards: ["Máy Quay Vô Tận: Rớt liên tục Vàng, Đồ Ánh Sáng & Xẻng mỗi vòng!"])
            ]
        ),
        CashoutTableRecord(
            id: "hyperpop_hype",
            title: "Hyperpop · Cấp Phấn Khích",
            subtitle: "Tăng Tốc Độ Đánh & Mana khi đồng minh hạ gục hoặc thi triển, mở hũ khi đạt mốc Phấn Khích.",
            tiers: [
                CashoutTierRecord(label: "Bậc 10–25 Hype", approxGold: "≈ 3v", rewards: ["+8% Tốc đánh & 6 Mana cho Hyperpop", "Vàng rớt sau giao tranh"]),
                CashoutTierRecord(label: "Bậc 50 Hype", approxGold: "≈ 11v", rewards: ["Mảnh Trang Bị tự chọn", "Tướng Hyperpop ngẫu nhiên"]),
                CashoutTierRecord(label: "Bậc 80–100 Hype", approxGold: "≈ 28v", rewards: ["Đồ Hoàn Chỉnh + Ấn Hyperpop", "Máy Sao Chép Tướng"])
            ]
        ),
        CashoutTableRecord(
            id: "tf_draw",
            title: "Twisted Fate · Rút Bài Định Mệnh",
            subtitle: "Khi kích hoạt Twisted Fate, rút Bài Xanh / Bài Đỏ / Bài Vàng hoặc Bộ Bài Hoàng Kim cuối trận.",
            tiers: [
                CashoutTierRecord(label: "Bài Xanh (Blue Card)", approxGold: "Mana & Vàng", rewards: ["Hồi năng lượng cho toàn đội + Tặng Vàng đầu vòng"]),
                CashoutTierRecord(label: "Bài Đỏ (Red Card)", approxGold: "Sát thương lan", rewards: ["Đòn đánh nổ lan + Có tỷ lệ rớt Hộp Mảnh Trang Bị"]),
                CashoutTierRecord(label: "Bài Vàng (Gold Card)", approxGold: "Choáng & Vàng", rewards: ["Làm choáng mục tiêu + Tỉ lệ cao rớt 4–6 Vàng / Sao Chép"]),
                CashoutTierRecord(label: "Bộ Đặc Biệt: BỐN! / Lucky 7s", approxGold: "Hiếm · Kim Cương", rewards: ["44 Vàng / 4 Trang Bị Thành Phần / Hoặc nâng 1 tướng 3★ tức thì"])
            ]
        ),
        CashoutTableRecord(
            id: "heartsteel_cashout",
            title: "Heartsteel · Rút Tim Đặt Cược",
            subtitle: "Tích Trái Tim khi hạ gục hoặc khi thua. Mỗi 4 vòng tự nổ hoặc bấm Nâng Cược để nhân đôi rủi ro.",
            tiers: [
                CashoutTierRecord(label: "20–59 Tim", approxGold: "≈ 5v", rewards: ["2–5 Vàng", "Hoặc 1 Mảnh Trang Bị ngẫu nhiên"]),
                CashoutTierRecord(label: "60–129 Tim", approxGold: "≈ 14v", rewards: ["2 Mảnh Trang Bị + 4 Vàng", "Hoặc Tướng Heartsteel 4v + Vàng"]),
                CashoutTierRecord(label: "130–249 Tim", approxGold: "≈ 28v", rewards: ["1 Đồ Hoàn Chỉnh + 10v + Ấn Heartsteel", "Hoặc Gói Tạo Tác Ornn + 8v"]),
                CashoutTierRecord(label: "250–499 Tim", approxGold: "≈ 52v", rewards: ["Đồ Ánh Sáng + Máy Sao Chép + 20v", "Vương Miện Chiến Thuật + 15v"]),
                CashoutTierRecord(label: "500+ Tim (Nổ Hũ Cực Đại)", approxGold: "≈ 110v+", rewards: ["×2 Đồ Ánh Sáng + Vương Miện + Tướng 5v 2★ + 35 Vàng!"])
            ]
        ),
        CashoutTableRecord(
            id: "scuttle_treasure",
            title: "Kho Báu Khai Quật & Tiệc Cua",
            subtitle: "Cơ chế Kỳ Ngộ vòng quái đặc biệt Set 19 cho lượng vàng và trang bị vượt trội.",
            tiers: [
                CashoutTierRecord(label: "Kho Báu Vòng Quái (3-7 / 4-7)", approxGold: "≈ 18v", rewards: ["2 Gói Mảnh Đồ + Búa Rèn + Nam Châm Ma Thuật", "Tỷ lệ xuất hiện Ấn Tộc Hệ hiếm"]),
                CashoutTierRecord(label: "Tiệc Cua Kỳ Ngộ (Crab Rave)", approxGold: "≈ 35v+", rewards: ["Cua Nhảy bổ sung ở Vòng 5-7/6-7 rất mạnh nhưng rớt Đồ Ánh Sáng + 15+ Vàng"])
            ]
        )
    ]
}

/// Fast diacritic-insensitive In-Game Command Palette search engine (inspired by HexKey Desktop).
public enum QuickSearchEngine {
    public static func search(
        query rawQuery: String,
        category: QuickSearchCategory = .all,
        db: MetaDatabase,
        playbooks: [UserPlaybook],
        knowledge: Set19KnowledgeBase = .shared,
        limit: Int = 14
    ) -> [QuickSearchHit] {
        let q = MetaDatabase.normalize(rawQuery)
        let isCashoutIntent = q == "no hu" || q == "cashout" || q == "tim" || q == "bling" || q == "8bit" || q == "cua"
        let isUnlockIntent = q == "mo khoa" || q == "unlock"

        var hits: [QuickSearchHit] = []

        let trimmedRaw = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedRaw.contains("#"), trimmedRaw.count >= 3, category == .all {
            hits.append(QuickSearchHit(
                id: "player_lookup_\(trimmedRaw)",
                category: .all,
                title: "Tra cứu hồ sơ: \(trimmedRaw)",
                subtitle: "Bấm Enter để mở Meta Hub ➔ Tra cứu & BXH (20 trận, Rank, GPI)",
                badge: "HỒ SƠ",
                detailLines: [
                    "Xem Bậc Rank, LP, Hạng trung bình và 20 ván đấu gần nhất của \(trimmedRaw).",
                    "Có thể ghim thẳng đội hình của người chơi này lên Overlay hoặc mở trên Web."
                ],
                compIdToPin: nil,
                teamCode: nil,
                unitApi: nil,
                itemApi: nil,
                playerLookupQuery: trimmedRaw,
                score: 300
            ))
        }

        if q.isEmpty {
            if category == .all || category == .comp {
                for pb in playbooks.prefix(4) {
                    let finalStep = pb.stages.last
                    let code = finalStep.map { TeamCodeCodec.encode(unitApis: $0.unitApis, snapshot: db.snapshot) }
                    var lines = pb.unlockSecrets.prefix(2).map { "🔓 Mở khóa: \($0)" }
                    lines.append(contentsOf: pb.commitWhen.prefix(2).map { "✓ Chốt khi: \($0)" })
                    hits.append(QuickSearchHit(
                        id: "pb_\(pb.id)",
                        category: .comp,
                        title: pb.title,
                        subtitle: "\(pb.tier) • \(pb.playstyle.rawValue) • Giáo án cá nhân/Cao thủ",
                        badge: "GHIM",
                        detailLines: lines.isEmpty ? ["Nhập Enter để ghim đội hình này lên Overlay & chép mã."] : lines,
                        compIdToPin: pb.linkedCompId ?? pb.id,
                        teamCode: code,
                        unitApi: pb.carries.first?.unitApi,
                        itemApi: nil,
                        score: 200
                    ))
                }
            }
            if category == .all || category == .cashout {
                for table in knowledge.cashoutTables.prefix(4) {
                    hits.append(QuickSearchHit(
                        id: "cash_\(table.id)",
                        category: .cashout,
                        title: table.title,
                        subtitle: table.subtitle,
                        badge: "NỔ HŨ",
                        detailLines: table.tiers.map { "• \($0.label) (\($0.approxGold)): \($0.rewards.joined(separator: " / "))" },
                        compIdToPin: nil,
                        teamCode: nil,
                        unitApi: nil,
                        itemApi: nil,
                        score: 180
                    ))
                }
            }
            return Array(hits.prefix(limit))
        }

        let qU8 = Array(q.utf8)
        let qTokensU8: [[UInt8]] = q.split(separator: " ").filter { !$0.isEmpty }.map { Array($0.utf8) }

        // 1. Playbooks & Meta Comps
        if category == .all || category == .comp {
            var seenTitles = Set<String>()
            for pb in playbooks {
                let hay = db.curatedSearchHaystackById[pb.id]
                    ?? MetaDatabase.normalize("\(pb.title) \(pb.playstyle.rawValue) \(pb.carries.map(\.unitNameVI).joined(separator: " ")) \(pb.unlockSecrets.joined(separator: " "))")
                let titleNorm = db.curatedTitleNormById[pb.id] ?? MetaDatabase.normalize(pb.title)
                if let sc = scoreMatch(qU8: qU8, qTokensU8: qTokensU8, titleNorm: titleNorm, hayNorm: hay, baseBoost: 45) {
                    seenTitles.insert(pb.title)
                    let finalStep = pb.stages.last
                    let code = finalStep.map { TeamCodeCodec.encode(unitApis: $0.unitApis, snapshot: db.snapshot) }
                    var details = pb.unlockSecrets.map { "🔓 \($0)" }
                    details.append(contentsOf: pb.commitWhen.prefix(2).map { "✓ Chốt: \($0)" })
                    details.append(contentsOf: pb.carries.prefix(2).map { "⚔️ \($0.unitNameVI): \($0.itemsVI.joined(separator: " + "))" })
                    hits.append(QuickSearchHit(
                        id: "pb_\(pb.id)",
                        category: .comp,
                        title: pb.title,
                        subtitle: "Hạng \(pb.tier) • \(pb.playstyle.rawValue) • Giáo án",
                        badge: "GIÁO ÁN",
                        detailLines: details,
                        compIdToPin: pb.linkedCompId ?? pb.id,
                        teamCode: code,
                        unitApi: pb.carries.first?.unitApi,
                        itemApi: nil,
                        score: sc
                    ))
                }
            }
            for c in db.snapshot.comps where !seenTitles.contains(c.title) {
                let hay = db.compSearchHaystackById[c.id] ?? ""
                let titleNorm = db.compTitleNormById[c.id] ?? ""
                if let sc = scoreMatch(qU8: qU8, qTokensU8: qTokensU8, titleNorm: titleNorm, hayNorm: hay, baseBoost: 30) {
                    var details = c.carries.prefix(3).map { "⚔️ \($0.unitNameVI): \($0.itemsVI.joined(separator: " + "))" }
                    details.append("TB #\(String(format: "%.2f", c.avgPlacement)) • Top4 \(Int(c.top4Rate.rounded()))% • Thắng \(String(format: "%.1f", c.winRate))%")
                    if !c.augmentPriority.isEmpty {
                        let prioText = c.augmentPriority.map { AugmentCategoryPriority.labelVI(for: $0) }.joined(separator: " › ")
                        details.append("✨ Ưu tiên Lõi: \(prioText)")
                    }
                    if let trend = c.patchTrend.badgeLabelVI {
                        details.append("📈 Xu hướng Patch: \(trend)\(c.proTier.map { " (Hạng Pro \($0))" } ?? "")")
                    }
                    hits.append(QuickSearchHit(
                        id: "comp_\(c.id)",
                        category: .comp,
                        title: c.title,
                        subtitle: "Hạng \(c.proTier ?? c.tier) • \(c.style) • TB #\(String(format: "%.2f", c.avgPlacement))",
                        badge: c.proTier ?? c.tier,
                        detailLines: details,
                        compIdToPin: c.id,
                        teamCode: c.teamCode,
                        unitApi: c.carries.first?.unitApi,
                        itemApi: nil,
                        score: sc
                    ))
                }
            }
        }

        // 2. Cashout Tables (precomputed norm strings)
        if category == .all || category == .cashout {
            for table in knowledge.cashoutTables {
                guard let pre = knowledge.cashoutSearchById[table.id] else { continue }
                let bonus = isCashoutIntent ? 45 : 22
                if let sc = scoreMatch(qU8: qU8, qTokensU8: qTokensU8, titleNorm: pre.titleNorm, hayNorm: pre.hayNorm, baseBoost: bonus) {
                    hits.append(QuickSearchHit(
                        id: "cash_\(table.id)",
                        category: .cashout,
                        title: table.title,
                        subtitle: table.subtitle,
                        badge: "NỔ HŨ",
                        detailLines: table.tiers.map { "• \($0.label) (\($0.approxGold)): \($0.rewards.joined(separator: " / "))" },
                        compIdToPin: nil,
                        teamCode: nil,
                        unitApi: nil,
                        itemApi: nil,
                        score: sc
                    ))
                }
            }
        }

        // 3. Units + Unlock + Conditional Item Deltas (precomputed norm strings)
        if category == .all || category == .unit {
            for u in db.snapshot.units {
                let baseHay = db.unitSearchHaystackByApi[u.apiName] ?? ""
                let hay = (isUnlockIntent && u.isUnlockable) ? "\(baseHay) mo khoa unlock" : baseHay
                let titleNorm = db.unitNameNormByApi[u.apiName] ?? ""
                let bonus = (isUnlockIntent && u.isUnlockable) ? 35 : 20
                if let sc = scoreMatch(qU8: qU8, qTokensU8: qTokensU8, titleNorm: titleNorm, hayNorm: hay, baseBoost: bonus) {
                    var details: [String] = []
                    if let unlock = u.unlockVI, !unlock.isEmpty {
                        details.append("🔓 Mở khóa: \(unlock)")
                    }
                    details.append("📊 Hạng TB #\(String(format: "%.2f", u.avgPlacement)) • Top4 \(Int(u.top4Rate.rounded()))% • \(u.traitsVI.joined(separator: " · "))")
                    if let bis = u.curatedBIS, !bis.isEmpty {
                        if !bis.coreCraftablesVI.isEmpty {
                            details.append("⚔️ Đồ đúc chuẩn: \(bis.coreCraftablesVI.joined(separator: " + "))")
                        }
                        if !bis.flexCraftablesVI.isEmpty {
                            details.append("🔄 Linh hoạt: \(bis.flexCraftablesVI.joined(separator: " / "))")
                        }
                        if !bis.radiantsVI.isEmpty {
                            details.append("✨ Đập Ánh Sáng: \(bis.radiantsVI.prefix(3).joined(separator: " / "))")
                        }
                        if !bis.artifactsVI.isEmpty {
                            details.append("🔨 Đồ Ornn hợp nhất: \(bis.artifactsVI.prefix(3).joined(separator: " / "))")
                        }
                    } else if !u.itemDeltas.isEmpty {
                        let dText = u.itemDeltas.prefix(4).map { d in
                            let sign = d.delta <= 0 ? "" : "+"
                            return "\(d.nameVI) (\(sign)\(String(format: "%.2f", d.delta)))"
                        }.joined(separator: " · ")
                        details.append("Δ Đồ theo tướng: \(dText)")
                    } else if !u.bestItemsVI.isEmpty {
                        details.append("⚔️ Đồ chuẩn: \(u.bestItemsVI.prefix(3).joined(separator: " + "))")
                    }
                    if let firstTrio = u.itemTrios.first {
                        details.append("🏆 Bộ 3 đồ top: \(firstTrio.joined(separator: " + "))")
                    }
                    hits.append(QuickSearchHit(
                        id: "u_\(u.apiName)",
                        category: .unit,
                        title: "\(u.nameVI) (\(u.cost)v)",
                        subtitle: u.traitsVI.joined(separator: " · "),
                        badge: "\(u.cost)V",
                        detailLines: details,
                        compIdToPin: nil,
                        teamCode: nil,
                        unitApi: u.apiName,
                        itemApi: nil,
                        score: sc
                    ))
                }
            }
        }

        // 4. Items & Ornn Artifacts & Radiants (precomputed norm strings)
        if category == .all || category == .item || category == .artifact {
            for it in db.snapshot.items {
                let isArtifact = it.apiName.lowercased().contains("artifact") || it.category.lowercased().contains("tạo tác")
                let isRadiant = it.apiName.lowercased().contains("radiant") || it.category == "Ánh Sáng"
                if category == .artifact && !isArtifact { continue }
                if category == .item && isArtifact { continue }
                let hay = db.itemSearchHaystackByApi[it.apiName] ?? ""
                let titleNorm = db.itemNameNormByApi[it.apiName] ?? ""
                if let sc = scoreMatch(qU8: qU8, qTokensU8: qTokensU8, titleNorm: titleNorm, hayNorm: hay, baseBoost: isArtifact ? 18 : (isRadiant ? 12 : 14)) {
                    var details: [String] = []
                    if it.compositionVI.count == 2 {
                        details.append("🛠 Ghép từ: \(it.compositionVI[0]) + \(it.compositionVI[1])")
                    }
                    if !it.descVI.isEmpty {
                        details.append(it.descVI)
                    }
                    if !it.topHoldersVI.isEmpty {
                        details.append("👤 Hợp nhất: \(it.topHoldersVI.joined(separator: ", "))")
                    }
                    let proText = it.proTier.map { " • Pro Hạng \($0)" } ?? ""
                    hits.append(QuickSearchHit(
                        id: "it_\(it.apiName)",
                        category: isArtifact ? .artifact : .item,
                        title: it.nameVI,
                        subtitle: "Hạng \(it.tier)\(proText) • TB #\(String(format: "%.2f", it.avgPlacement)) • \(it.category)",
                        badge: isArtifact ? "ORNN" : (isRadiant ? "ÁNH SÁNG" : (it.proTier ?? it.tier)),
                        detailLines: details,
                        compIdToPin: nil,
                        teamCode: nil,
                        unitApi: nil,
                        itemApi: it.apiName,
                        score: sc
                    ))
                }
            }
        }

        // 5. Augments (precomputed norm strings)
        if category == .all || category == .augment {
            for aug in db.snapshot.augments {
                let hay = db.augmentSearchHaystackByApi[aug.apiName] ?? ""
                let titleNorm = db.augmentNameNormByApi[aug.apiName] ?? ""
                if let sc = scoreMatch(qU8: qU8, qTokensU8: qTokensU8, titleNorm: titleNorm, hayNorm: hay, baseBoost: 10) {
                    var detailLines = [aug.descVI]
                    let stageParts = ["2-1", "3-2", "4-2"].compactMap { r in
                        aug.stageTiers[r].map { "\(r): \($0)" }
                    }
                    if !stageParts.isEmpty {
                        detailLines.append("📊 Xếp hạng theo vòng: \(stageParts.joined(separator: " · "))")
                    }
                    hits.append(QuickSearchHit(
                        id: "aug_\(aug.apiName)",
                        category: .augment,
                        title: aug.nameVI,
                        subtitle: "Lõi \(aug.rarity) • Hạng \(aug.effectiveTier(forStage: nil)) • Vòng \(aug.rounds.joined(separator: "/"))",
                        badge: aug.effectiveTier(forStage: nil),
                        detailLines: detailLines,
                        compIdToPin: nil,
                        teamCode: nil,
                        unitApi: nil,
                        itemApi: nil,
                        score: sc
                    ))
                }
            }
        }

        // 6. Encounters (precomputed norm strings)
        if category == .all || category == .encounter {
            for enc in knowledge.encounters {
                guard let pre = knowledge.encounterSearchByApi[enc.apiName] else { continue }
                if let sc = scoreMatch(qU8: qU8, qTokensU8: qTokensU8, titleNorm: pre.titleNorm, hayNorm: pre.hayNorm, baseBoost: 12) {
                    hits.append(QuickSearchHit(
                        id: "enc_\(enc.apiName)",
                        category: .encounter,
                        title: enc.nameVI,
                        subtitle: "Kỳ Ngộ Mùa 19 (\(enc.nameEN))",
                        badge: "KỲ NGỘ",
                        detailLines: [enc.descVI],
                        compIdToPin: nil,
                        teamCode: nil,
                        unitApi: nil,
                        itemApi: nil,
                        score: sc
                    ))
                }
            }
        }

        hits.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.title < $1.title
        }
        return Array(hits.prefix(limit))
    }

    private static func scoreMatch(qU8: [UInt8], qTokensU8: [[UInt8]], titleNorm: String, hayNorm: String, baseBoost: Int) -> Int? {
        guard !qU8.isEmpty else { return nil }
        let hitTitle: Int? = titleNorm.utf8.withContiguousStorageIfAvailable { tBuf in
            if tBuf.count == qU8.count && memcmp(tBuf.baseAddress!, qU8, qU8.count) == 0 {
                return 300 + baseBoost
            }
            if tBuf.count >= qU8.count && memcmp(tBuf.baseAddress!, qU8, qU8.count) == 0 {
                return 230 + baseBoost
            }
            if utf8BufferContains(tBuf, qU8) {
                return 180 + baseBoost
            }
            return nil
        } ?? {
            let tArr = Array(titleNorm.utf8)
            if tArr == qU8 { return 300 + baseBoost }
            if tArr.starts(with: qU8) { return 230 + baseBoost }
            if tArr.withUnsafeBufferPointer({ utf8BufferContains($0, qU8) }) { return 180 + baseBoost }
            return nil
        }()
        if let hitTitle { return hitTitle }

        let hitHay: Int? = hayNorm.utf8.withContiguousStorageIfAvailable { hBuf in
            if utf8BufferContains(hBuf, qU8) {
                return 110 + baseBoost
            }
            if qTokensU8.count >= 2 && qTokensU8.allSatisfy({ utf8BufferContains(hBuf, $0) }) {
                return 90 + baseBoost
            }
            return nil
        } ?? {
            let hArr = Array(hayNorm.utf8)
            return hArr.withUnsafeBufferPointer { hBuf in
                if utf8BufferContains(hBuf, qU8) { return 110 + baseBoost }
                if qTokensU8.count >= 2 && qTokensU8.allSatisfy({ utf8BufferContains(hBuf, $0) }) { return 90 + baseBoost }
                return nil
            }
        }()
        return hitHay
    }

    @inline(__always)
    private static func utf8BufferContains(_ hay: UnsafeBufferPointer<UInt8>, _ needle: [UInt8]) -> Bool {
        let nLen = needle.count
        let hLen = hay.count
        guard nLen > 0, hLen >= nLen, let base = hay.baseAddress else { return false }
        let first = Int32(needle[0])
        if nLen == 1 {
            return memchr(base, first, hLen) != nil
        }
        return needle.withUnsafeBufferPointer { nBuf in
            guard let nBase = nBuf.baseAddress else { return false }
            let rem = nLen - 1
            let nTail = nBase + 1
            var searchPtr = base
            let endPtr = base + (hLen - nLen + 1)
            while searchPtr < endPtr {
                let remainingSearch = endPtr - searchPtr
                guard let hitRaw = memchr(searchPtr, first, remainingSearch) else {
                    return false
                }
                let hitPtr = UnsafePointer(hitRaw.assumingMemoryBound(to: UInt8.self))
                if memcmp(hitPtr + 1, nTail, rem) == 0 {
                    return true
                }
                searchPtr = hitPtr + 1
            }
            return false
        }
    }
}
