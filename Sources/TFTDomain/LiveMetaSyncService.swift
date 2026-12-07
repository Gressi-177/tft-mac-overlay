import Foundation

/// Crawls live TFT seasonal lookups and ranked statistics directly from MetaTFT's public endpoints
/// and caches the merged `MetaSnapshot` locally on disk. Automatically adapts when Riot switches TFT Sets!
public actor LiveMetaSyncService {
    public static let shared = LiveMetaSyncService()

    private let session: URLSession

    public init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 25
        cfg.timeoutIntervalForResource = 45
        self.session = URLSession(configuration: cfg)
    }

    public func syncLatestMeta(existingFallback: MetaSnapshot? = nil) async throws -> MetaSnapshot {
        // 1. Discover active TFT Set & live comp clusters
        let clusterInfoData = try await fetchData("https://api-hc.metatft.com/tft-comps-api/latest_cluster_info")
        let clusterRoot = try JSONSerialization.jsonObject(with: clusterInfoData) as? [String: Any] ?? [:]
        let detectedSet = (clusterRoot["tft_set"] as? String) ?? existingFallback?.tftSet ?? "TFTSet19"

        // 2. Fetch seasonal lookups (VI + EN) & live Ranked stats concurrently
        async let viDataTask = fetchData("https://data.metatft.com/lookups/\(detectedSet)_latest_vi_vn.json")
        async let enDataTask = fetchData("https://data.metatft.com/lookups/\(detectedSet)_latest_en_us.json")
        async let unitStatsTask = fetchData("https://api-hc.metatft.com/tft-stat-api/units?queue=1100&patch=current&days=2&rank=CHALLENGER,DIAMOND,EMERALD,GRANDMASTER,MASTER,PLATINUM&permit_filter_adjustment=true")
        async let itemStatsTask = fetchData("https://api-hc.metatft.com/tft-stat-api/items?queue=1100&patch=current&days=2&rank=CHALLENGER,DIAMOND,EMERALD,GRANDMASTER,MASTER,PLATINUM&permit_filter_adjustment=true")
        async let unitItemsTask = fetchData("https://api-hc.metatft.com/tft-comps-api/unit_items_processed")
        async let compsStatsTask = fetchData("https://api-hc.metatft.com/tft-comps-api/comps_stats?queue=1100")
        async let augTiersTask = fetchData("https://api-hc.metatft.com/tft-stat-api/augments_tiers")
        async let compBuildsTask = try? fetchData("https://api-hc.metatft.com/tft-comps-api/comp_builds")

        let (viData, enData, unitStatsData, itemStatsData, unitItemsData, compsStatsData, augTiersData, compBuildsData) =
            try await (viDataTask, enDataTask, unitStatsTask, itemStatsTask, unitItemsTask, compsStatsTask, augTiersTask, compBuildsTask)

        let viJson = try JSONSerialization.jsonObject(with: viData) as? [String: Any] ?? [:]
        let enJson = try JSONSerialization.jsonObject(with: enData) as? [String: Any] ?? [:]
        let uStatsArr = ((try JSONSerialization.jsonObject(with: unitStatsData) as? [String: Any])?["results"] as? [[String: Any]]) ?? []
        let iStatsArr = ((try JSONSerialization.jsonObject(with: itemStatsData) as? [String: Any])?["results"] as? [[String: Any]]) ?? []
        let uItemsDict = ((try JSONSerialization.jsonObject(with: unitItemsData) as? [String: Any])?["units"] as? [String: [String: Any]]) ?? [:]
        let cStatsArr = ((try JSONSerialization.jsonObject(with: compsStatsData) as? [String: Any])?["results"] as? [[String: Any]]) ?? []
        let augTiersJson = try JSONSerialization.jsonObject(with: augTiersData) as? [String: Any] ?? [:]
        let compBuildsDict: [String: [String: Any]]
        if let cbData = compBuildsData,
           let cbObj = try? JSONSerialization.jsonObject(with: cbData) as? [String: Any],
           let res = cbObj["results"] as? [String: [String: Any]] {
            compBuildsDict = res
        } else {
            compBuildsDict = [:]
        }

        // Index lookups
        let viUnitsRaw = (viJson["units"] as? [[String: Any]]) ?? []
        let enUnitsRaw = (enJson["units"] as? [[String: Any]]) ?? []
        let viItemsRaw = (viJson["items"] as? [[String: Any]]) ?? []
        let enItemsRaw = (enJson["items"] as? [[String: Any]]) ?? []
        let viAugsRaw = (viJson["augments"] as? [[String: Any]]) ?? []
        let enAugsRaw = (enJson["augments"] as? [[String: Any]]) ?? []
        let viTraitsRaw = (viJson["traits"] as? [[String: Any]]) ?? []

        var viUnitsMap: [String: [String: Any]] = [:]
        for u in viUnitsRaw { if let k = u["apiName"] as? String { viUnitsMap[k] = u } }
        var enUnitsMap: [String: [String: Any]] = [:]
        for u in enUnitsRaw { if let k = u["apiName"] as? String { enUnitsMap[k] = u } }
        var viItemsMap: [String: [String: Any]] = [:]
        for it in viItemsRaw { if let k = it["apiName"] as? String { viItemsMap[k] = it } }
        var enItemsMap: [String: [String: Any]] = [:]
        for it in enItemsRaw { if let k = it["apiName"] as? String { enItemsMap[k] = it } }
        var enAugsMap: [String: [String: Any]] = [:]
        for a in enAugsRaw { if let k = a["apiName"] as? String { enAugsMap[k] = a } }
        var viTraitsNameMap: [String: String] = [:]
        for t in viTraitsRaw {
            if let k = t["apiName"] as? String, let n = t["name"] as? String { viTraitsNameMap[k] = n }
        }

        // Stats maps
        var uStatMap: [String: (avg: Double, win: Double, top4: Double, count: Int)] = [:]
        for r in uStatsArr {
            if let k = r["unit"] as? String, let pls = r["places"] as? [Int] {
                uStatMap[k] = Self.calcPlaces(pls)
            }
        }
        var iStatMap: [String: (avg: Double, win: Double, top4: Double, count: Int)] = [:]
        for r in iStatsArr {
            if let k = r["itemName"] as? String, let pls = r["places"] as? [Int] {
                iStatMap[k] = Self.calcPlaces(pls)
            }
        }

        // Top holders per item
        var itemHoldersRaw: [String: [(rank: Int, count: Int, nameVI: String)]] = [:]
        for (uApi, uObj) in uItemsDict {
            guard let uInfo = viUnitsMap[uApi], let uName = uInfo["name"] as? String else { continue }
            let uCnt = (uObj["count"] as? Int) ?? 0
            let itemsList = (uObj["items"] as? [[String: Any]]) ?? []
            for (idx, entry) in itemsList.prefix(6).enumerated() {
                if let itApi = entry["itemName"] as? String {
                    itemHoldersRaw[itApi, default: []].append((idx, uCnt, uName))
                }
            }
        }

        // Extract per-unit 3-item Trios from comp_builds
        var unitTriosMap: [String: [[String]]] = [:]
        for (_, cbObj) in compBuildsDict {
            if let builds = cbObj["builds"] as? [[String: Any]] {
                for b in builds {
                    guard let uApi = b["unit"] as? String,
                          let bNames = b["buildName"] as? [String],
                          bNames.count == 3,
                          ((b["count"] as? Int) ?? 0) >= 80 else { continue }
                    let namesVI = bNames.compactMap { viItemsMap[$0]?["name"] as? String }
                    if namesVI.count == 3 && !(unitTriosMap[uApi] ?? []).contains(namesVI) {
                        unitTriosMap[uApi, default: []].append(namesVI)
                    }
                }
            }
        }

        // 1. Units
        let maxUnitMatches = max(1, (uStatMap.values.map(\.count).max() ?? 1) * 2)
        var unitsOut: [UnitRecord] = []
        for (api, u) in viUnitsMap {
            let isShop = (u["shopUnit"] as? Bool) ?? false
            let unlockDict = u["unlock"] as? [String: Any]
            if !isShop && unlockDict == nil { continue }

            let eu = enUnitsMap[api] ?? [:]
            let st = uStatMap[api] ?? (4.5, 12.5, 50.0, 0)
            let uiObj = uItemsDict[api] ?? [:]
            let pickVal = (uiObj["pick"] as? Double) ?? (Double(st.count) / Double(maxUnitMatches))
            let rawItemsArr = (uiObj["items"] as? [[String: Any]]) ?? []
            let bestItems = rawItemsArr.compactMap { entry -> String? in
                guard let itApi = entry["itemName"] as? String else { return nil }
                return viItemsMap[itApi]?["name"] as? String
            }

            var itemDeltas: [UnitItemDelta] = []
            for entry in rawItemsArr.prefix(10) {
                guard let itApi = entry["itemName"] as? String,
                      let itNameVI = viItemsMap[itApi]?["name"] as? String,
                      !itApi.lowercased().contains("radiant") else { continue }
                let pls = entry["places"] as? [Int]
                let itemAvg: Double
                let rawDelta: Double
                if let pls, let calc = Self.calcPlaces(pls) as (avg: Double, win: Double, top4: Double, count: Int)?, calc.count >= 50 {
                    itemAvg = calc.avg
                    rawDelta = ((itemAvg - st.avg) * 100.0).rounded() / 100.0
                } else if let avgV = entry["avg"] as? Double {
                    itemAvg = (avgV * 100.0).rounded() / 100.0
                    rawDelta = ((itemAvg - st.avg) * 100.0).rounded() / 100.0
                } else {
                    continue
                }
                itemDeltas.append(UnitItemDelta(
                    nameVI: itNameVI,
                    avgPlacement: itemAvg,
                    delta: rawDelta,
                    isSlammableEarly: Set19KnowledgeBase.isSlammableEarlyItem(itNameVI)
                ))
            }
            itemDeltas.sort { $0.delta < $1.delta }

            var unlockText: String? = nil
            var unlockLv: Int? = nil
            if let un = unlockDict {
                unlockLv = un["levelRequired"] as? Int
                if let manual = un["manual_conditions"] as? String, !manual.isEmpty {
                    unlockText = Self.cleanHTML(manual)
                } else if let conds = un["conditions"] as? [[String: Any]] {
                    let joined = conds.compactMap { $0["text"] as? String }.joined(separator: "; ")
                    if !joined.isEmpty { unlockText = Self.cleanHTML(joined) }
                }
            }

            unitsOut.append(
                UnitRecord(
                    apiName: api,
                    nameVI: (u["name"] as? String) ?? api,
                    nameEN: (eu["name"] as? String) ?? (u["en_name"] as? String) ?? "",
                    cost: (u["cost"] as? Int) ?? 1,
                    code: (u["code"] as? String) ?? "",
                    traitsVI: (u["traits"] as? [String]) ?? [],
                    unlockVI: unlockText,
                    unlockLevel: unlockLv,
                    tier: st.count >= 200 ? Self.tierFromAvg(st.avg) : "B",
                    avgPlacement: st.avg,
                    winRate: st.win,
                    top4Rate: st.top4,
                    pickRate: (pickVal * 1000).rounded() / 10.0,
                    gamesCount: st.count,
                    bestItemsVI: Array(bestItems.prefix(5)),
                    itemDeltas: Array(itemDeltas.prefix(8)),
                    itemTrios: Array((unitTriosMap[api] ?? []).prefix(3))
                )
            )
        }
        unitsOut.sort { ($0.avgPlacement, -$0.cost) < ($1.avgPlacement, -$1.cost) }

        // 2. Items
        var itemsOut: [ItemRecord] = []
        for (api, it) in viItemsMap {
            if api.contains("Component") { continue }
            guard let nm = it["name"] as? String, !nm.isEmpty else { continue }
            let st = iStatMap[api] ?? (4.5, 12.5, 50.0, 0)
            let compApis = (it["composition"] as? [String]) ?? []
            if st.count < 50 && compApis.isEmpty { continue }
            let compVI = compApis.compactMap { viItemsMap[$0]?["name"] as? String }

            let lowApi = api.lowercased()
            let cat: String
            if lowApi.contains("emblem") || nm.lowercased().hasPrefix("ấn ") {
                cat = "Ấn Tộc Hệ"
            } else if lowApi.contains("radiant") || nm.lowercased().contains("ánh sáng") {
                cat = "Ánh Sáng"
            } else if !compVI.isEmpty {
                cat = "Trang Bị Ghép"
            } else {
                cat = "Tạo Tác / Đặc Biệt"
            }

            let holdersSorted = (itemHoldersRaw[api] ?? []).sorted { ($0.rank, -$0.count) < ($1.rank, -$1.count) }
            var holders: [String] = []
            for h in holdersSorted where !holders.contains(h.nameVI) {
                holders.append(h.nameVI)
                if holders.count >= 4 { break }
            }

            itemsOut.append(
                ItemRecord(
                    apiName: api,
                    nameVI: nm,
                    nameEN: (enItemsMap[api]?["name"] as? String) ?? "",
                    category: cat,
                    compositionVI: compVI,
                    descVI: Self.cleanHTML((it["desc"] as? String) ?? ""),
                    tier: st.count >= 100 ? Self.tierFromAvg(st.avg) : "B",
                    avgPlacement: st.avg,
                    winRate: st.win,
                    top4Rate: st.top4,
                    gamesCount: st.count,
                    topHoldersVI: holders
                )
            )
        }
        itemsOut.sort { ($0.avgPlacement, -$0.gamesCount) < ($1.avgPlacement, -$1.gamesCount) }

        // 3. Augments
        var augTierMap: [String: String] = [:]
        if let content1 = augTiersJson["content"] as? [String: Any],
           let content2 = content1["content"] as? [String: Any],
           let tierList = content2["tierList"] as? [[String: Any]] {
            for grp in tierList {
                let lbl = (grp["label"] as? String) ?? "B"
                for item in (grp["content"] as? [[String: Any]]) ?? [] {
                    if let id = item["id"] as? String {
                        augTierMap[id] = lbl
                    }
                }
            }
        }

        var augmentsOut: [AugmentRecord] = []
        var seenAug = Set<String>()
        for a in viAugsRaw {
            guard let api = a["apiName"] as? String, seenAug.insert(api).inserted else { continue }
            let ea = enAugsMap[api] ?? [:]
            let mTags = (a["manual_tags"] as? [String]) ?? []
            let aTraits = (a["associatedTraits"] as? [String]) ?? []
            augmentsOut.append(
                AugmentRecord(
                    apiName: api,
                    nameVI: (a["name"] as? String) ?? api,
                    nameEN: (ea["name"] as? String) ?? "",
                    rarity: (a["rarity"] as? String) ?? "Gold",
                    tier: augTierMap[api] ?? "B",
                    rounds: (a["rounds"] as? [String]) ?? [],
                    descVI: Self.cleanHTML((a["desc"] as? String) ?? ""),
                    tags: mTags + aTraits
                )
            )
        }
        let tierRank = ["S": 0, "A": 1, "B": 2, "C": 3, "D": 4]
        augmentsOut.sort { (tierRank[$0.tier] ?? 2, $0.nameVI) < (tierRank[$1.tier] ?? 2, $1.nameVI) }

        // 4. Traits
        var traitsOut: [TraitRecord] = []
        for t in viTraitsRaw {
            guard let api = t["apiName"] as? String else { continue }
            let effs = ((t["effects"] as? [[String: Any]]) ?? []).compactMap { $0["minUnits"] as? Int }.filter { $0 > 0 }
            if effs.isEmpty { continue }
            traitsOut.append(
                TraitRecord(
                    apiName: api,
                    nameVI: (t["name"] as? String) ?? api,
                    descVI: Self.cleanHTML((t["desc"] as? String) ?? ""),
                    breakpoints: Array(Set(effs)).sorted(),
                    isUnique: api.contains("_UniqueTrait")
                )
            )
        }

        // 5. Comps
        var cStatMap: [String: (avg: Double, win: Double, top4: Double, count: Int)] = [:]
        var totalLobbyEntries = 1
        for r in cStatsArr {
            let cid = (r["cluster"] as? String) ?? ""
            let pls = (r["places"] as? [Int]) ?? []
            if cid.isEmpty, let first = pls.first {
                totalLobbyEntries = max(1, first)
            } else if !cid.isEmpty {
                cStatMap[cid] = Self.calcPlaces(pls)
            }
        }

        let clusterInfoInner = (clusterRoot["cluster_info"] as? [String: Any]) ?? [:]
        let clusterDetails = (clusterInfoInner["cluster_details"] as? [String: Any]) ?? [:]
        let clustersList = (clusterDetails["clusters"] as? [[String: Any]]) ?? []

        let fallbackCarryMap = Dictionary(uniqueKeysWithValues: (existingFallback?.comps ?? []).map { ($0.id, $0.carries) })
        let fallbackStepsMap = Dictionary(uniqueKeysWithValues: (existingFallback?.comps ?? []).map { ($0.id, $0.steps) })
        var compsOut: [MetaCompRecord] = []

        for c in clustersList {
            let cid: String
            if let iVal = c["Cluster"] as? Int { cid = String(iVal) }
            else if let sVal = c["Cluster"] as? String { cid = sVal }
            else { continue }

            let uStr = (c["units_string"] as? String) ?? ""
            let uApis = uStr.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { viUnitsMap[$0] != nil }
            if uApis.isEmpty { continue }

            let st = cStatMap[cid] ?? (4.5, 12.5, 50.0, 0)
            if st.count < 3000 { continue }
            let pick = (Double(st.count) / max(1.0, Double(totalLobbyEntries) / 8.0) * 10000.0).rounded() / 100.0

            var titleParts: [String] = []
            for p in (c["name"] as? [[String: Any]]) ?? [] {
                guard let nm = p["name"] as? String else { continue }
                let pType = (p["type"] as? String) ?? ""
                if pType == "unit", let uName = viUnitsMap[nm]?["name"] as? String {
                    titleParts.append(uName)
                } else if let tName = viTraitsNameMap[nm] {
                    titleParts.append(tName)
                } else {
                    let cleaned = nm
                        .replacingOccurrences(of: "DA_", with: "")
                        .replacingOccurrences(of: "_HeroAugment", with: " (Lõi Anh Hùng)")
                        .replacingOccurrences(of: "19", with: "")
                        .replacingOccurrences(of: "_", with: " ")
                    titleParts.append(cleaned)
                }
            }

            var carries: [CarryBuild] = []
            if let cbBuilds = compBuildsDict[cid]?["builds"] as? [[String: Any]] {
                var seenU = Set<String>()
                for b in cbBuilds {
                    guard let uApi = b["unit"] as? String,
                          let bNames = b["buildName"] as? [String],
                          bNames.count == 3,
                          ((b["count"] as? Int) ?? 0) >= 80,
                          let uName = viUnitsMap[uApi]?["name"] as? String,
                          seenU.insert(uApi).inserted else { continue }
                    let itNames = bNames.compactMap { viItemsMap[$0]?["name"] as? String }
                    carries.append(CarryBuild(unitApi: uApi, unitNameVI: uName, itemsVI: itNames))
                    if carries.count >= 3 { break }
                }
            } else if let fb = fallbackCarryMap[cid] {
                carries = fb
            }

            let orderedApis = Array(uApis.prefix(10)).sorted { a, b in
                let ca = (viUnitsMap[a]?["cost"] as? Int) ?? 1
                let cb = (viUnitsMap[b]?["cost"] as? Int) ?? 1
                if ca != cb { return ca < cb }
                return ((viUnitsMap[a]?["name"] as? String) ?? "") < ((viUnitsMap[b]?["name"] as? String) ?? "")
            }
            let unitLabels = orderedApis.map { api -> String in
                let nm = (viUnitsMap[api]?["name"] as? String) ?? api
                let cst = (viUnitsMap[api]?["cost"] as? Int) ?? 1
                return "\(nm) (\(cst)v)"
            }

            var tpCode = "02"
            for i in 0..<10 {
                if i < orderedApis.count, let code = viUnitsMap[orderedApis[i]]?["code"] as? String, !code.isEmpty {
                    let pad = String(repeating: "0", count: max(0, 3 - code.count)) + code.lowercased()
                    tpCode += pad
                } else {
                    tpCode += "000"
                }
            }
            tpCode += detectedSet

            let highCost = orderedApis.filter { ((viUnitsMap[$0]?["cost"] as? Int) ?? 1) >= 5 }.count
            let lowCost = orderedApis.filter { ((viUnitsMap[$0]?["cost"] as? Int) ?? 1) <= 2 }.count
            let mid3Cost = orderedApis.filter { ((viUnitsMap[$0]?["cost"] as? Int) ?? 1) == 3 }.count
            let style = highCost >= 3 ? "Fast 9" : (lowCost >= 4 ? "Reroll Cấp 6" : (mid3Cost >= 4 ? "Reroll Cấp 7" : "Fast 8"))
            let cTier = st.avg <= 4.18 ? "S" : (st.avg <= 4.36 ? "A" : (st.avg <= 4.52 ? "B" : "C"))

            let stepsForComp: [CompStepPlan]
            if let existingSteps = fallbackStepsMap[cid], !existingSteps.isEmpty {
                stepsForComp = existingSteps
            } else {
                let cheapest = orderedApis
                stepsForComp = [
                    CompStepPlan(targetLevel: 4, title: "Cấp 4", stageHint: "2-1 → 2-4", levelAction: "Đẩy lên Cấp 4 ở 2-1", rollAction: "🚫 CẤM ROLL • Tích 10v", rollTone: "hold", unitApis: Array(cheapest.prefix(4)), checklist: ["Ghép đồ sớm giữ máu đầu trận."]),
                    CompStepPlan(targetLevel: 6, title: "Cấp 6", stageHint: "3-2 → 3-6", levelAction: "3-2 lên Cấp 6", rollAction: style == "Reroll Cấp 6" ? "♻️ Slow-roll trên 50v kiếm 3★" : "🚫 CẤM ROLL • Giữ ≥ 50v", rollTone: style == "Reroll Cấp 6" ? "slow" : "hold", unitApis: Array(cheapest.prefix(6)), checklist: ["Giữ lợi tức 50 vàng."]),
                    CompStepPlan(targetLevel: 8, title: "Cấp 8", stageHint: "4-2+", levelAction: "4-2 lên Cấp 8", rollAction: "🔥 Xả vàng roll nâng chủ lực 2★", rollTone: "allin", unitApis: orderedApis, checklist: ["Hoàn thiện khung chủ lực lên 2★."])
                ]
            }

            compsOut.append(
                MetaCompRecord(
                    id: cid,
                    title: titleParts.isEmpty ? unitLabels.suffix(2).joined(separator: " / ") : titleParts.joined(separator: " "),
                    tier: cTier,
                    avgPlacement: st.avg,
                    winRate: st.win,
                    top4Rate: st.top4,
                    pickRate: pick,
                    gamesCount: st.count,
                    style: style,
                    unitsVI: unitLabels,
                    unitApis: orderedApis,
                    carries: carries,
                    teamCode: tpCode,
                    steps: stepsForComp
                )
            )
        }
        compsOut.sort { $0.avgPlacement < $1.avgPlacement }

        let iso = ISO8601DateFormatter().string(from: Date())
        let baseSnapshot = MetaSnapshot(
            tftSet: detectedSet,
            syncedAtISO: iso,
            totalMatchesAnalyzed: totalLobbyEntries / 8,
            units: unitsOut,
            items: itemsOut,
            augments: augmentsOut,
            traits: traitsOut,
            comps: compsOut
        )

        // Optional concurrent refresh of TFTAcademy Set intelligence (12s timeout, non-fatal fallback)
        let setDigits = detectedSet.filter(\.isNumber)
        let taSetNum = setDigits.isEmpty ? "19" : setDigits
        async let taCompsTask = fetchDataOptional("https://tftacademy.com/api/tierlist/comps?set=\(taSetNum)")
        async let taAugsTask = fetchDataOptional("https://tftacademy.com/api/tierlist/augments?set=\(taSetNum)")
        async let taItemsTask = fetchDataOptional("https://tftacademy.com/api/tierlist/items?set=\(taSetNum)")
        async let taChampsTask = fetchDataOptional("https://tftacademy.com/api/assets/champions?set=\(taSetNum)")
        let (taComps, taAugs, taItems, taChamps) = await (taCompsTask, taAugsTask, taItemsTask, taChampsTask)

        if taComps != nil || taAugs != nil || taItems != nil || taChamps != nil {
            let unitsMap = Dictionary(uniqueKeysWithValues: unitsOut.map { ($0.apiName, $0) })
            let itemsMap = Dictionary(uniqueKeysWithValues: itemsOut.map { ($0.apiName, $0) })
            let augsMap = Dictionary(uniqueKeysWithValues: augmentsOut.map { ($0.apiName, $0) })
            if let liveAcademy = TFTAcademyKnowledgeService.buildPayloadFromLiveFeeds(
                tftSet: detectedSet,
                unitsByApi: unitsMap,
                itemsByApi: itemsMap,
                augmentsByApi: augsMap,
                compsData: taComps,
                augmentsData: taAugs,
                itemsData: taItems,
                championsData: taChamps
            ) {
                TFTAcademyKnowledgeService.shared.updateLivePayload(liveAcademy)
            }
        }

        let snapshot = TFTAcademyKnowledgeService.shared.enrichSnapshot(baseSnapshot)
        try MetaDatabase.saveCache(snapshot)
        return snapshot
    }

    private func fetchData(_ urlString: String) async throws -> Data {
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private func fetchDataOptional(_ urlString: String, timeoutSeconds: TimeInterval = 12) async -> Data? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        req.setValue("TFTOverlay/5.1", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            return nil
        }
        return data
    }

    private static func calcPlaces(_ places: [Int]) -> (avg: Double, win: Double, top4: Double, count: Int) {
        guard places.count >= 8 else { return (4.5, 12.5, 50.0, 0) }
        let p8 = Array(places.prefix(8))
        let tot = p8.reduce(0, +)
        guard tot > 0 else { return (4.5, 12.5, 50.0, 0) }
        var weighted = 0
        for i in 0..<8 { weighted += (i + 1) * p8[i] }
        let avg = ((Double(weighted) / Double(tot)) * 100.0).rounded() / 100.0
        let win = ((Double(p8[0]) / Double(tot)) * 1000.0).rounded() / 10.0
        let top4 = ((Double(p8.prefix(4).reduce(0, +)) / Double(tot)) * 1000.0).rounded() / 10.0
        return (avg, win, top4, tot)
    }

    private static func tierFromAvg(_ avg: Double) -> String {
        if avg <= 4.08 { return "S" }
        if avg <= 4.32 { return "A" }
        if avg <= 4.55 { return "B" }
        if avg <= 4.80 { return "C" }
        return "D"
    }

    private static func cleanHTML(_ raw: String) -> String {
        let stripped = raw.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        return stripped
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
