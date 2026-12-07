import Foundation

public struct TFTAcademyEarlyHolderEntry: Codable, Equatable, Hashable, Sendable {
    public let holderApi: String
    public let stars: Int
    public let itemsVI: [String]
}

public struct TFTAcademyCompGuideEntry: Codable, Equatable, Hashable, Sendable {
    public let compSlug: String
    public let titleEN: String
    public let proTier: String
    public let patchTrend: CompPatchTrend
    public let style: String
    public let difficulty: String
    public let mainChampionApi: String
    public let finalUnitApis: [String]
    public let carryApis: [String]
    public let augmentPriority: [String]
    public let recommendedAugmentApis: [String]
    public let carouselApis: [String]
    public let earlyHolders: [TFTAcademyEarlyHolderEntry]
    public let maxCapSwaps: [CompCapSwap]
    public let altBuilds: [CarryBuild]
    public let stageNotes: CompStageNotes?
}

public struct TFTAcademyItemTierEntry: Codable, Equatable, Hashable, Sendable {
    public let tier: String
    public let bucket: String
}

public struct TFTAcademySeedPayload: Codable, Equatable, Sendable {
    public let source: String
    public let tftSet: String
    public let syncedAtISO: String
    public let augmentStageTiers: [String: [String: String]]
    public let itemProTiers: [String: TFTAcademyItemTierEntry]
    public let unitCuratedBIS: [String: UnitCuratedBIS]
    public let compGuides: [TFTAcademyCompGuideEntry]
}

/// Bridges TFTAcademy Challenger editorial intelligence (4-layer BIS, stage-split augment tiers,
/// patch trend stickers, augment priority, carousel chains, and Lv9/10 max-cap swaps) with
/// MetaTFT ranked statistics across offline bundled seeds and live SQLite updates.
public final class TFTAcademyKnowledgeService: @unchecked Sendable {
    public static let shared = TFTAcademyKnowledgeService()

    private let lock = NSLock()
    private var cachedPayload: TFTAcademySeedPayload?

    private static let kvLiveKey = "tftacademy_live_seed"

    private static let roleVIMap: [String: String] = [
        "Magic Caster": "Phép Chủ Lực",
        "Magic Tank": "Đỡ Đòn Phép",
        "Magic Fighter": "Đấu Sĩ Phép",
        "Magic Marksman": "Xạ Thủ Phép",
        "Magic Assassin": "Sát Thủ Phép",
        "Magic Specialist": "Hỗ Trợ / Đa Dụng Phép",
        "Attack Carry": "Xạ Thủ SMCK",
        "Attack Marksman": "Xạ Thủ SMCK",
        "Attack Fighter": "Đấu Sĩ SMCK",
        "Attack Tank": "Đỡ Đòn Vật Lý",
        "Attack Caster": "Kỹ Năng SMCK",
        "Attack Assassin": "Sát Thủ SMCK",
        "Attack Specialist": "Đa Dụng SMCK"
    ]

    private init() {
        self.cachedPayload = Self.loadInitialPayload()
    }

    public func currentPayload(forSet tftSet: String? = nil) -> TFTAcademySeedPayload? {
        lock.lock()
        let current = cachedPayload
        lock.unlock()
        if let tftSet, let current, !current.tftSet.isEmpty, current.tftSet != tftSet {
            return Self.loadBundledSeed()
        }
        return current
    }

    public func updateLivePayload(_ payload: TFTAcademySeedPayload) {
        lock.lock()
        cachedPayload = payload
        lock.unlock()
        try? TFTLocalDatabase.shared.saveCodableValue(payload, forKey: Self.kvLiveKey)
    }

    /// Enriches units, items, augments, and team comps in `MetaSnapshot` with TFTAcademy intelligence.
    public func enrichSnapshot(_ snapshot: MetaSnapshot) -> MetaSnapshot {
        guard let payload = currentPayload(forSet: snapshot.tftSet) else {
            return snapshot
        }

        let unitMap = Dictionary(uniqueKeysWithValues: snapshot.units.map { ($0.apiName, $0) })

        let enrichedUnits = snapshot.units.map { u -> UnitRecord in
            let bis = u.curatedBIS ?? payload.unitCuratedBIS[u.apiName]
            guard let bis, !bis.isEmpty else { return u }
            return u.withEnrichedItemData(deltas: u.itemDeltas, trios: u.itemTrios, curatedBIS: bis)
        }

        let enrichedItems = snapshot.items.map { it -> ItemRecord in
            let pro = it.proTier ?? payload.itemProTiers[it.apiName]?.tier
            guard let pro else { return it }
            return it.withProTier(pro)
        }

        let enrichedAugments = snapshot.augments.map { aug -> AugmentRecord in
            let stages = aug.stageTiers.isEmpty ? (payload.augmentStageTiers[aug.apiName] ?? [:]) : aug.stageTiers
            guard !stages.isEmpty else { return aug }
            return aug.withStageTiers(stages)
        }

        let enrichedComps = snapshot.comps.map { comp -> MetaCompRecord in
            guard let guide = matchGuide(for: comp, guides: payload.compGuides) else {
                return comp
            }
            return applyGuide(guide, to: comp, unitMap: unitMap)
        }

        return MetaSnapshot(
            tftSet: snapshot.tftSet,
            syncedAtISO: snapshot.syncedAtISO,
            totalMatchesAnalyzed: snapshot.totalMatchesAnalyzed,
            units: enrichedUnits,
            items: enrichedItems,
            augments: enrichedAugments,
            traits: snapshot.traits,
            comps: enrichedComps
        )
    }

    /// Hydrates TFTAcademy editorial metadata onto a `UserPlaybook` without altering custom `stages`.
    public func enrichPlaybook(_ pb: UserPlaybook, compsById: [String: MetaCompRecord], compsByTitle: [String: MetaCompRecord]) -> UserPlaybook {
        let matchedComp: MetaCompRecord? = {
            if let cid = pb.linkedCompId, let c = compsById[cid] { return c }
            return compsByTitle[pb.title]
        }()

        var out = pb
        if let comp = matchedComp {
            if out.proTier == nil { out.proTier = comp.proTier }
            if out.patchTrend == .stable && comp.patchTrend != .stable { out.patchTrend = comp.patchTrend }
            if out.augmentPriority.isEmpty { out.augmentPriority = comp.augmentPriority }
            if out.recommendedAugmentApis.isEmpty { out.recommendedAugmentApis = comp.recommendedAugmentApis }
            if out.carouselPriorityApis.isEmpty { out.carouselPriorityApis = comp.carouselPriorityApis }
            if out.maxCapSwaps.isEmpty { out.maxCapSwaps = comp.maxCapSwaps }
            if out.altBuilds.isEmpty { out.altBuilds = comp.altBuilds }
            if out.stageNotes == nil { out.stageNotes = comp.stageNotes }
            return out
        }

        // Direct fallback match by final stage units if playbook isn't linked to a MetaTFT cluster ID
        guard let payload = currentPayload() else { return out }
        let finalApis = pb.stages.last?.unitApis ?? Array(pb.allTargetUnitApis)
        let carryApis = pb.carries.map(\.unitApi)
        if let guide = matchGuide(title: pb.title, unitApis: finalApis, carryApis: carryApis, guides: payload.compGuides) {
            if out.proTier == nil { out.proTier = guide.proTier }
            if out.patchTrend == .stable { out.patchTrend = guide.patchTrend }
            if out.augmentPriority.isEmpty { out.augmentPriority = guide.augmentPriority }
            if out.recommendedAugmentApis.isEmpty { out.recommendedAugmentApis = guide.recommendedAugmentApis }
            if out.carouselPriorityApis.isEmpty { out.carouselPriorityApis = guide.carouselApis }
            if out.maxCapSwaps.isEmpty { out.maxCapSwaps = guide.maxCapSwaps }
            if out.altBuilds.isEmpty { out.altBuilds = guide.altBuilds }
            if out.stageNotes == nil { out.stageNotes = guide.stageNotes }
        }
        return out
    }

    // MARK: - Live JSON Feed Parser (for LiveMetaSyncService)

    public static func buildPayloadFromLiveFeeds(
        tftSet: String,
        unitsByApi: [String: UnitRecord],
        itemsByApi: [String: ItemRecord],
        augmentsByApi: [String: AugmentRecord],
        compsData: Data?,
        augmentsData: Data?,
        itemsData: Data?,
        championsData: Data?
    ) -> TFTAcademySeedPayload? {
        let fallback = TFTAcademyKnowledgeService.shared.currentPayload(forSet: tftSet)

        // 1. Parse Augment Stage Tiers
        var augmentStageTiers = fallback?.augmentStageTiers ?? [:]
        if let augmentsData,
           let root = try? JSONSerialization.jsonObject(with: augmentsData) as? [String: Any],
           let rows = root["augments_tierlists"] as? [[String: Any]] {
            var latestByBucket: [String: (updated: String, stage: String, tierDict: [String: [String]])] = [:]
            for r in rows {
                let tierNum = (r["augmenttier"] as? Int) ?? 2
                let stage = (r["stage"] as? String) ?? "All"
                let updated = (r["updated"] as? String) ?? ""
                guard let tierDict = r["tier"] as? [String: [String]] else { continue }
                let nonEmpty = tierDict.values.reduce(0) { $0 + $1.count }
                guard nonEmpty > 0 else { continue }
                let key = "\(tierNum)::\(stage)"
                if let prev = latestByBucket[key], prev.updated >= updated { continue }
                latestByBucket[key] = (updated, stage, tierDict)
            }
            if !latestByBucket.isEmpty {
                var fresh: [String: [String: String]] = [:]
                for (_, val) in latestByBucket {
                    for rankKey in ["S", "A", "B", "C"] {
                        for augApi in val.tierDict[rankKey] ?? [] where !augApi.isEmpty {
                            fresh[augApi, default: [:]][val.stage] = rankKey
                        }
                    }
                }
                augmentStageTiers = fresh
            }
        }

        // 2. Parse Item Pro Tiers
        var itemProTiers = fallback?.itemProTiers ?? [:]
        if let itemsData,
           let root = try? JSONSerialization.jsonObject(with: itemsData) as? [String: Any],
           let rows = root["items_tierlists"] as? [[String: Any]] {
            var latestByType: [String: (updated: String, tierDict: [String: [String]])] = [:]
            for r in rows {
                let bucket = (r["type"] as? String) ?? ""
                let updated = (r["updated"] as? String) ?? ""
                guard !bucket.isEmpty, let tierDict = r["tier"] as? [String: [String]] else { continue }
                let nonEmpty = tierDict.values.reduce(0) { $0 + $1.count }
                guard nonEmpty > 0 else { continue }
                if let prev = latestByType[bucket], prev.updated >= updated { continue }
                latestByType[bucket] = (updated, tierDict)
            }
            if !latestByType.isEmpty {
                var fresh: [String: TFTAcademyItemTierEntry] = [:]
                for (bucket, val) in latestByType {
                    for rankKey in ["S", "A", "B", "C"] {
                        for itApi in val.tierDict[rankKey] ?? [] where !itApi.isEmpty {
                            fresh[itApi] = TFTAcademyItemTierEntry(tier: rankKey, bucket: bucket)
                        }
                    }
                }
                itemProTiers = fresh
            }
        }

        // 3. Parse 4-Layer Unit BIS
        var unitCuratedBIS = fallback?.unitCuratedBIS ?? [:]
        if let championsData,
           let root = try? JSONSerialization.jsonObject(with: championsData) as? [String: Any],
           let champs = root["champions"] as? [[String: Any]] {
            var fresh: [String: UnitCuratedBIS] = [:]
            for ch in champs {
                guard let api = ch["apiName"] as? String, unitsByApi[api] != nil else { continue }
                let recApis = (ch["recommendedItems"] as? [String]) ?? []
                var craftables: [String] = []
                var radiants: [String] = []
                var artifacts: [String] = []
                var emblems: [String] = []

                for itApi in recApis {
                    guard let itObj = itemsByApi[itApi] else { continue }
                    let low = itApi.lowercased()
                    let catLow = itObj.category.lowercased()
                    if low.contains("radiant") || catLow.contains("ánh sáng") {
                        if !radiants.contains(itObj.nameVI) { radiants.append(itObj.nameVI) }
                    } else if low.contains("emblem") || catLow.contains("ấn") {
                        if !emblems.contains(itObj.nameVI) { emblems.append(itObj.nameVI) }
                    } else if low.contains("artifact") || catLow.contains("tạo tác") || catLow.contains("đặc biệt") {
                        if !artifacts.contains(itObj.nameVI) { artifacts.append(itObj.nameVI) }
                    } else if !low.contains("component_") {
                        if !craftables.contains(itObj.nameVI) { craftables.append(itObj.nameVI) }
                    }
                }

                let rawRole = (ch["role"] as? String) ?? ""
                fresh[api] = UnitCuratedBIS(
                    roleVI: roleVIMap[rawRole] ?? (rawRole.isEmpty ? "Đa dụng" : rawRole),
                    coreCraftablesVI: Array(craftables.prefix(3)),
                    flexCraftablesVI: Array(craftables.dropFirst(3).prefix(3)),
                    radiantsVI: Array(radiants.prefix(4)),
                    artifactsVI: Array(artifacts.prefix(4)),
                    emblemsVI: Array(emblems.prefix(2))
                )
            }
            if !fresh.isEmpty {
                unitCuratedBIS = fresh
            }
        }

        // 4. Parse Comp Guides (preserving clean bundled Vietnamese notes when slug matches)
        var compGuides = fallback?.compGuides ?? []
        let fallbackGuideBySlug = Dictionary(uniqueKeysWithValues: compGuides.map { ($0.compSlug, $0) })
        if let compsData,
           let root = try? JSONSerialization.jsonObject(with: compsData) as? [String: Any],
           let guides = root["guides"] as? [[String: Any]] {
            var freshGuides: [TFTAcademyCompGuideEntry] = []
            for g in guides {
                if (g["isPublic"] as? Bool) == false { continue }
                let slug = (g["compSlug"] as? String) ?? (g["id"] as? String) ?? ""
                guard !slug.isEmpty else { continue }
                let titleEN = (g["metaTitle"] as? String) ?? (g["title"] as? String) ?? slug
                let proTier = ((g["tier"] as? String) ?? "B").uppercased()
                let sticker = (g["sticker"] as? Int) ?? 0
                let trend: CompPatchTrend = {
                    switch sticker {
                    case 1: return .new
                    case 2: return .rising
                    case 3: return .falling
                    case 9: return .situationalPrismatic
                    case 10: return .situationalGold
                    case 11: return .situationalSilver
                    default: return .stable
                    }
                }()
                let style = (g["style"] as? String) ?? "4-Cost Fast 8"
                let difficulty = (g["difficulty"] as? String) ?? "MEDIUM"
                let mainChampApi = ((g["mainChampion"] as? [String: Any])?["apiName"] as? String) ?? ""

                var finalUnitApis: [String] = []
                var carrySet = Set<String>()
                for fc in (g["finalComp"] as? [[String: Any]]) ?? [] {
                    guard let api = fc["apiName"] as? String, unitsByApi[api] != nil else { continue }
                    if !finalUnitApis.contains(api) { finalUnitApis.append(api) }
                    if ((fc["items"] as? [String])?.count ?? 0) >= 2 { carrySet.insert(api) }
                }
                if !mainChampApi.isEmpty && unitsByApi[mainChampApi] != nil {
                    carrySet.insert(mainChampApi)
                }

                var recAugs: [String] = []
                let augSources = ((g["overlayAugments"] as? [[String: Any]]) ?? []) + ((g["augments"] as? [[String: Any]]) ?? [])
                for entry in augSources {
                    guard (entry["disabled"] as? Bool) != true,
                          let api = entry["apiName"] as? String,
                          augmentsByApi[api] != nil || augmentStageTiers[api] != nil else { continue }
                    if !recAugs.contains(api) { recAugs.append(api) }
                }

                let compApisKnown = Set(MetaDatabase.componentNameMap.map(\.api))
                var carouselApis: [String] = []
                for cItem in (g["carousel"] as? [[String: Any]]) ?? [] {
                    guard let api = cItem["apiName"] as? String,
                          itemsByApi[api] != nil || compApisKnown.contains(api) else { continue }
                    if !carouselApis.contains(api) { carouselApis.append(api) }
                }

                var earlyHolders: [TFTAcademyEarlyHolderEntry] = []
                for ec in (g["earlyComp"] as? [[String: Any]]) ?? [] {
                    guard let api = ec["apiName"] as? String, unitsByApi[api] != nil else { continue }
                    let itemsVI = ((ec["items"] as? [String]) ?? []).compactMap { itemsByApi[$0]?.nameVI }
                    earlyHolders.append(TFTAcademyEarlyHolderEntry(
                        holderApi: api,
                        stars: (ec["stars"] as? Int) ?? 1,
                        itemsVI: Array(itemsVI.prefix(3))
                    ))
                }

                var maxCapSwaps: [CompCapSwap] = []
                var seenCap = Set<String>()
                let capSources = ((g["maxCap"] as? [[String: Any]]) ?? []) + ((g["levelUpUnits"] as? [[String: Any]]) ?? [])
                for cap in capSources {
                    guard let toApi = cap["apiName"] as? String, unitsByApi[toApi] != nil else { continue }
                    let fromApis = ((cap["predecessors"] as? [String]) ?? []).filter { !$0.hasPrefix("TFT_Flex") && unitsByApi[$0] != nil }
                    let key = "\(toApi):\(fromApis.joined(separator: ","))"
                    guard seenCap.insert(key).inserted else { continue }
                    let itemsVI = ((cap["items"] as? [String]) ?? []).compactMap { itemsByApi[$0]?.nameVI }
                    maxCapSwaps.append(CompCapSwap(fromUnitApis: fromApis, toUnitApi: toApi, itemsVI: Array(itemsVI.prefix(3))))
                }

                var altBuilds: [CarryBuild] = []
                for ab in (g["altBuilds"] as? [[String: Any]]) ?? [] {
                    guard let uApi = ab["apiName"] as? String, let u = unitsByApi[uApi] else { continue }
                    let itemsVI = ((ab["items"] as? [String]) ?? []).compactMap { itemsByApi[$0]?.nameVI }
                    if !itemsVI.isEmpty {
                        altBuilds.append(CarryBuild(unitApi: uApi, unitNameVI: u.nameVI, itemsVI: Array(itemsVI.prefix(3))))
                    }
                }

                let fbGuide = fallbackGuideBySlug[slug]
                let notes = fbGuide?.stageNotes ?? synthesizeFallbackNotesVI(
                    style: style,
                    proTier: proTier,
                    augmentPriority: (g["augmentTypes"] as? [String]) ?? [],
                    mainChampionApi: mainChampApi,
                    earlyHolders: earlyHolders,
                    maxCapSwaps: maxCapSwaps,
                    unitsByApi: unitsByApi
                )

                freshGuides.append(TFTAcademyCompGuideEntry(
                    compSlug: slug,
                    titleEN: titleEN,
                    proTier: proTier,
                    patchTrend: trend,
                    style: style,
                    difficulty: difficulty,
                    mainChampionApi: mainChampApi,
                    finalUnitApis: finalUnitApis,
                    carryApis: Array(carrySet),
                    augmentPriority: (g["augmentTypes"] as? [String]) ?? [],
                    recommendedAugmentApis: recAugs,
                    carouselApis: carouselApis,
                    earlyHolders: earlyHolders,
                    maxCapSwaps: maxCapSwaps,
                    altBuilds: altBuilds,
                    stageNotes: notes
                ))
            }
            if !freshGuides.isEmpty {
                compGuides = freshGuides
            }
        }

        guard !compGuides.isEmpty || !unitCuratedBIS.isEmpty else { return nil }
        return TFTAcademySeedPayload(
            source: "TFTAcademy",
            tftSet: tftSet,
            syncedAtISO: ISO8601DateFormatter().string(from: Date()),
            augmentStageTiers: augmentStageTiers,
            itemProTiers: itemProTiers,
            unitCuratedBIS: unitCuratedBIS,
            compGuides: compGuides
        )
    }

    // MARK: - Private Matching & Enrichment Helpers

    private func matchGuide(for comp: MetaCompRecord, guides: [TFTAcademyCompGuideEntry]) -> TFTAcademyCompGuideEntry? {
        matchGuide(
            title: comp.title,
            unitApis: comp.unitApis,
            carryApis: comp.carries.map(\.unitApi),
            guides: guides
        )
    }

    private func matchGuide(
        title: String,
        unitApis: [String],
        carryApis: [String],
        guides: [TFTAcademyCompGuideEntry]
    ) -> TFTAcademyCompGuideEntry? {
        let cu = Set(unitApis)
        let cc = Set(carryApis)
        guard !cu.isEmpty else { return nil }
        let compIsHero = title.lowercased().contains("lõi anh hùng")

        var bestScore = 0.0
        var bestGuide: TFTAcademyCompGuideEntry? = nil

        for g in guides {
            let gu = Set(g.finalUnitApis)
            let gc = Set(g.carryApis)
            guard !gu.isEmpty else { continue }

            let guideIsHero = g.augmentPriority.contains("HERO")
            if guideIsHero != compIsHero { continue }

            let unionCount = cu.union(gu).count
            guard unionCount > 0 else { continue }
            let jacc = Double(cu.intersection(gu).count) / Double(unionCount)
            guard jacc >= 0.35 else { continue }

            let sharedCarry = !cc.isDisjoint(with: gc) || (!g.mainChampionApi.isEmpty && cu.contains(g.mainChampionApi))
            guard sharedCarry else { continue }

            let carryDenom = max(1, min(cc.count, gc.count))
            let carryOverlap = (!cc.isEmpty && !gc.isEmpty) ? Double(cc.intersection(gc).count) / Double(carryDenom) : 0.0
            let mainBonus = (!g.mainChampionApi.isEmpty && cc.contains(g.mainChampionApi)) ? 0.08 : 0.0
            let score = jacc * 0.52 + carryOverlap * 0.40 + mainBonus

            if score > bestScore {
                bestScore = score
                bestGuide = g
            }
        }

        return bestScore >= 0.56 ? bestGuide : nil
    }

    private func applyGuide(
        _ guide: TFTAcademyCompGuideEntry,
        to comp: MetaCompRecord,
        unitMap: [String: UnitRecord]
    ) -> MetaCompRecord {
        var updatedSteps = comp.steps
        if !updatedSteps.isEmpty && updatedSteps[0].itemHolders.isEmpty && !guide.earlyHolders.isEmpty {
            let carryName = unitMap[guide.mainChampionApi]?.nameVI
            updatedSteps[0].itemHolders = guide.earlyHolders.compactMap { eh -> ItemHolderAssignment? in
                guard !eh.itemsVI.isEmpty else { return nil }
                return ItemHolderAssignment(holderApi: eh.holderApi, forCarryNameVI: carryName, itemsVI: eh.itemsVI)
            }
        }

        return MetaCompRecord(
            id: comp.id,
            title: comp.title,
            tier: comp.tier,
            avgPlacement: comp.avgPlacement,
            winRate: comp.winRate,
            top4Rate: comp.top4Rate,
            pickRate: comp.pickRate,
            gamesCount: comp.gamesCount,
            style: comp.style,
            unitsVI: comp.unitsVI,
            unitApis: comp.unitApis,
            carries: comp.carries,
            teamCode: comp.teamCode,
            steps: updatedSteps,
            proTier: guide.proTier,
            patchTrend: guide.patchTrend,
            augmentPriority: guide.augmentPriority,
            recommendedAugmentApis: guide.recommendedAugmentApis,
            carouselPriorityApis: guide.carouselApis,
            maxCapSwaps: guide.maxCapSwaps,
            altBuilds: guide.altBuilds,
            stageNotes: guide.stageNotes
        )
    }

    private static func synthesizeFallbackNotesVI(
        style: String,
        proTier: String,
        augmentPriority: [String],
        mainChampionApi: String,
        earlyHolders: [TFTAcademyEarlyHolderEntry],
        maxCapSwaps: [CompCapSwap],
        unitsByApi: [String: UnitRecord]
    ) -> CompStageNotes {
        let mainName = unitsByApi[mainChampionApi]?.nameVI ?? "chủ lực"
        let holder = earlyHolders.first(where: { !$0.itemsVI.isEmpty }) ?? earlyHolders.first
        let holderText = holder.map { h in
            let uName = unitsByApi[h.holderApi]?.nameVI ?? "tướng 2★"
            return h.itemsVI.isEmpty ? uName : "\(uName) cầm \(h.itemsVI.prefix(2).joined(separator: " + "))"
        } ?? "tướng 2★ giữ máu"
        let prio = augmentPriority.map { AugmentCategoryPriority.labelVI(for: $0) }.joined(separator: " › ")
        let tierNote = proTier == "X" ? "Bài tình huống (cần đúng Lõi/Ấn) · " : ""
        let capText = maxCapSwaps.prefix(2).map { sw in
            let toNm = unitsByApi[sw.toUnitApi]?.nameVI ?? sw.toUnitApi
            if sw.fromUnitApis.isEmpty { return "lên Cấp 9 kẹp \(toNm)" }
            let fromNm = sw.fromUnitApis.compactMap { unitsByApi[$0]?.nameVI }.joined(separator: "/")
            return "bỏ \(fromNm) ➔ thay \(toNm)"
        }.joined(separator: ", ")

        return CompStageNotes(
            generalVI: "\(tierNote)Lối đánh \(style)\(prio.isEmpty ? "" : " · Ưu tiên Lõi: \(prio)").",
            stage2VI: "Khởi đầu giữ máu với \(holderText) cho \(mainName).",
            stage3VI: style.lowercased().contains("reroll")
                ? "Tích 50v slow-roll nâng \(mainName) lên 3★ đúng cấp."
                : "Lên Cấp 6 ở 3-2, tích chặt lợi tức 50 vàng chuẩn bị xoay bài.",
            stage4VI: (style.lowercased().contains("fast 9")
                ? "Nếu máu khỏe, đẩy Cấp 9 ở 4-7/5-1 chốt dàn 5 vàng."
                : "Lên Cấp 8 ở 4-2 xả vàng chốt \(mainName) 2★ và chống chịu.")
                + (capText.isEmpty ? "" : " Mở trần: \(capText).")
        )
    }

    private static func loadInitialPayload() -> TFTAcademySeedPayload? {
        if let live = TFTLocalDatabase.shared.loadCodableValue(TFTAcademySeedPayload.self, forKey: kvLiveKey),
           !live.compGuides.isEmpty {
            return live
        }
        return loadBundledSeed()
    }

    private static func loadBundledSeed() -> TFTAcademySeedPayload? {
        if let mainURL = Bundle.main.url(forResource: "tftacademy_seed", withExtension: "json"),
           let data = try? Data(contentsOf: mainURL),
           let decoded = try? JSONDecoder().decode(TFTAcademySeedPayload.self, from: data) {
            return decoded
        }
        guard let url = Bundle.module.url(forResource: "tftacademy_seed", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(TFTAcademySeedPayload.self, from: data)
    }
}
