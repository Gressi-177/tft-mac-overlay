import Foundation

public struct CoachEngine: Sendable {
    public let db: MetaDatabase

    public init(db: MetaDatabase) {
        self.db = db
    }

    public func parseObservations(_ observations: [RecognizedTextObservation], sourceName: String) -> GameTelemetry {
        var stage: StageCode?
        var level: Int?
        var levelAnchor: NormalizedPoint?
        var xpButtonAnchor: NormalizedRect?
        var rerollButtonAnchor: NormalizedRect?
        var gold: Int?
        var hpCandidates: [(y: Double, val: Int)] = []
        var augments: [AugmentRecord] = []
        var locatedAugments: [LocatedAugmentCard] = []
        var shopUnits: [UnitRecord] = []
        var locatedShopSlots: [LocatedShopSlot] = []
        var rawLines: [String] = []

        for obs in observations {
            let clean = obs.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            rawLines.append(clean)
            let normClean = MetaDatabase.normalize(clean)

            if stage == nil && obs.normYTop <= 0.15 && obs.normX >= 0.18 && obs.normX <= 0.82 {
                if let parsedStage = StageCode(parsing: clean) {
                    stage = parsedStage
                }
            }

            if level == nil && obs.normYTop >= 0.70 && obs.normX <= 0.35 {
                if let lv = Self.extractLevel(from: clean) {
                    level = lv
                    levelAnchor = NormalizedPoint(x: obs.normX, yTop: obs.normYTop)
                }
            }

            if xpButtonAnchor == nil && obs.normYTop >= 0.72 && obs.normX <= 0.42 {
                if normClean.contains("mua dkn") || normClean.contains("mua kn") || normClean.contains("mua exp") || normClean.contains("buy xp") {
                    let textLeft = obs.normX - obs.width * 0.5
                    let estBtnW = max(0.088, obs.width * 1.48)
                    let centerX = (obs.width >= 0.030) ? (textLeft - 0.006 + estBtnW * 0.5) : obs.normX
                    xpButtonAnchor = NormalizedRect(
                        x: centerX,
                        yTop: obs.normYTop + obs.height * 0.5,
                        width: estBtnW,
                        height: max(0.054, obs.height * 2.6)
                    )
                }
            }

            if rerollButtonAnchor == nil && obs.normYTop >= 0.78 && obs.normX <= 0.42 {
                if normClean.contains("doi lai") || normClean.contains("lam moi") || normClean.contains("reroll") || normClean.contains("refresh") {
                    let textLeft = obs.normX - obs.width * 0.5
                    let estBtnW = max(0.088, obs.width * 1.48)
                    let centerX = (obs.width >= 0.030) ? (textLeft - 0.006 + estBtnW * 0.5) : obs.normX
                    rerollButtonAnchor = NormalizedRect(
                        x: centerX,
                        yTop: obs.normYTop + obs.height * 0.5,
                        width: estBtnW,
                        height: max(0.056, obs.height * 2.6)
                    )
                }
            }

            if gold == nil && obs.normYTop >= 0.68 && obs.normYTop <= 0.92 && obs.normX >= 0.34 && obs.normX <= 0.70 {
                if let g = Self.extractGold(from: clean) {
                    gold = g
                }
            }

            if let explicitHP = Self.extractExplicitHP(from: clean) {
                hpCandidates.insert((obs.normYTop, explicitHP), at: 0)
            } else if obs.normX >= 0.80 && obs.normYTop >= 0.10 && obs.normYTop <= 0.86 {
                if let val = Self.extractTrailingSidebarHP(from: clean) {
                    hpCandidates.append((obs.normYTop, val))
                }
            }

            if obs.normYTop >= 0.36 && obs.normYTop <= 0.64 && obs.normX >= 0.16 && obs.normX <= 0.84 {
                if let aug = db.matchAugment(from: clean) {
                    if !augments.contains(aug) {
                        augments.append(aug)
                    }
                    if !locatedAugments.contains(where: { $0.augment.apiName == aug.apiName }) {
                        locatedAugments.append(LocatedAugmentCard(augment: aug, normX: obs.normX, normYTop: obs.normYTop))
                    }
                }
            }

            if obs.normYTop >= 0.82 && obs.normX >= 0.16 && obs.normX <= 0.86 {
                if let unit = db.matchShopUnit(from: clean) {
                    if !shopUnits.contains(unit) {
                        shopUnits.append(unit)
                    }
                    if !locatedShopSlots.contains(where: { abs($0.normX - obs.normX) < 0.055 }) {
                        locatedShopSlots.append(
                            LocatedShopSlot(
                                unit: unit,
                                normX: obs.normX,
                                normYTop: obs.normYTop,
                                normWidth: obs.width,
                                normHeight: obs.height
                            )
                        )
                    }
                }
            }
        }

        // Combine vertically stacked 2-line Augment titles
        let centerObs = observations
            .filter { $0.normYTop >= 0.36 && $0.normYTop <= 0.64 && $0.normX >= 0.16 && $0.normX <= 0.84 }
            .sorted { $0.normYTop < $1.normYTop }
        if centerObs.count >= 2 {
            for i in 0..<(centerObs.count - 1) {
                for j in (i + 1)..<centerObs.count {
                    let top = centerObs[i]
                    let bot = centerObs[j]
                    if abs(top.normX - bot.normX) <= 0.09 && (bot.normYTop - top.normYTop) <= 0.09 {
                        let joined = "\(top.text) \(bot.text)"
                        if let aug = db.matchAugment(from: joined) {
                            if !augments.contains(aug) {
                                augments.append(aug)
                            }
                            if !locatedAugments.contains(where: { $0.augment.apiName == aug.apiName }) {
                                locatedAugments.append(
                                    LocatedAugmentCard(
                                        augment: aug,
                                        normX: (top.normX + bot.normX) * 0.5,
                                        normYTop: top.normYTop
                                    )
                                )
                            }
                        }
                    }
                }
            }
        }

        locatedShopSlots.sort { $0.normX < $1.normX }
        locatedAugments.sort { $0.normX < $1.normX }

        if stage == nil {
            for line in rawLines {
                if let s = StageCode(parsing: line) {
                    stage = s
                    break
                }
            }
        }

        return GameTelemetry(
            sourceName: sourceName,
            stage: stage,
            playerHP: hpCandidates.first?.val,
            level: level,
            gold: gold,
            matchedAugments: Array(augments.prefix(4)),
            shopUnits: shopUnits,
            locatedShopSlots: locatedShopSlots,
            locatedAugments: Array(locatedAugments.prefix(4)),
            levelAnchor: levelAnchor,
            xpButtonAnchor: xpButtonAnchor,
            rerollButtonAnchor: rerollButtonAnchor,
            rawLines: rawLines
        )
    }

    /// Evaluates real-time telemetry dynamically against WHATEVER `UserPlaybook` the player currently has active!
    public func evaluate(telemetry: GameTelemetry, playbook: UserPlaybook) -> CoachRecommendation {
        let stageMajor = telemetry.stage?.major ?? 2
        let stageMinor = telemetry.stage?.minor ?? 1
        let hp = telemetry.playerHP
        let lv = telemetry.level

        // Pick best matching step index inside `playbook.stages` based on live Level & Stage!
        let desiredLevel: Int = {
            if let lv, lv >= 4 { return lv }
            switch (stageMajor, stageMinor) {
            case (1, _), (2, 1...4): return 4
            case (2, _), (3, 1): return 5
            case (3, 2...5): return 6
            case (3, _): return 7
            case (4, 1...4): return 8
            case (4, _): return playbook.playstyle == .fast9 ? 9 : 8
            case (5, 1...3): return 9
            default: return 10
            }
        }()

        let stageIdx: Int = {
            guard !playbook.stages.isEmpty else { return 0 }
            var bestIdx = 0
            var bestDiff = Int.max
            for (i, stp) in playbook.stages.enumerated() {
                let diff = abs(stp.targetLevel - desiredLevel)
                if stp.targetLevel <= desiredLevel && diff <= bestDiff {
                    bestDiff = diff
                    bestIdx = i
                }
            }
            return bestIdx
        }()

        let clampedStageIdx = min(stageIdx, max(0, playbook.stages.count - 1))
        let currentStep: CompStepPlan? = playbook.stages.indices.contains(clampedStageIdx) ? playbook.stages[clampedStageIdx] : nil

        let targetApis = playbook.allTargetUnitApis
        let highlightedShop = telemetry.shopUnits.filter { targetApis.contains($0.apiName) }

        // Trait names used in the playbook for Augment synergy detection
        var playbookTraits = Set<String>()
        for api in targetApis {
            if let u = db.unitsByApi[api] {
                u.traitsVI.forEach { playbookTraits.insert(MetaDatabase.normalize($0)) }
            }
        }

        let makeAugmentNote: (AugmentRecord) -> String? = { aug in
            let normDesc = MetaDatabase.normalize(aug.nameVI + " " + aug.descVI)
            if playbookTraits.contains(where: { $0.count >= 3 && normDesc.contains($0) }) {
                return "Khớp trực tiếp Tộc/Hệ của bài!"
            } else if playbook.playstyle == .fast9 && aug.tags.contains("econ") {
                return "Lõi Kinh Tế — Chuẩn bài Fast 9!"
            } else if (playbook.playstyle == .reroll6 || playbook.playstyle == .reroll7) &&
                      (normDesc.contains("doi lai") || normDesc.contains("cua hang") || normDesc.contains("3 sao")) {
                return "Lõi hỗ trợ Reroll 3★!"
            }
            return nil
        }

        let augAdvices: [MatchedAugmentAdvice] = telemetry.matchedAugments.map { aug in
            MatchedAugmentAdvice(record: aug, synergyNote: makeAugmentNote(aug))
        }

        let unlockTasks = TeamCodeCodec.extractUnlockTasks(for: playbook, snapshot: db.snapshot)

        // Adaptive Playstyle Tempo Coaching (Fast 9 vs Fast 8 vs Reroll Lv6 vs Reroll Lv7 vs Flex)
        let (phaseTitle, signal, headline, bullets) = buildPlaystyleGuidance(
            playbook: playbook,
            stageLabel: telemetry.stage?.label,
            stageMajor: stageMajor,
            hp: hp,
            lv: lv
        )

        // Build exact normalized Spatial HUD Markers for In-Place Click-Through Overlay!
        var markers: [SpatialHUDMarker] = []

        // 1) In-Place Shop Slot Markers
        let carryItemsByApi = Dictionary(playbook.carries.map { ($0.unitApi, $0.itemsVI) }, uniquingKeysWith: { a, _ in a })
        let stepHolderByApi = Dictionary((currentStep?.itemHolders ?? []).map { ($0.holderApi, $0) }, uniquingKeysWith: { a, _ in a })
        var stepBoardSet = Set(currentStep?.unitApis ?? [])
        for alt in currentStep?.altOpeners ?? [] {
            alt.unitApis.forEach { stepBoardSet.insert($0) }
        }
        let stepBenchSet = Set(currentStep?.benchHoldApis ?? [])

        for slot in telemetry.locatedShopSlots where targetApis.contains(slot.unit.apiName) {
            let api = slot.unit.apiName
            let role: SpatialShopBuyRole
            let items: [String]
            let copiesHint: String?
            if let holder = stepHolderByApi[api], holder.forCarryNameVI != nil {
                role = .itemHolder
                items = holder.itemsVI
                copiesHint = "Cầm cho \(holder.forCarryNameVI ?? "")"
            } else if let cItems = carryItemsByApi[api] {
                role = .coreCarry
                items = cItems
                copiesHint = playbook.playstyle == .reroll6 || playbook.playstyle == .reroll7 ? "Cần 3★ (9 con)" : "Cần 2★ (3 con)"
            } else if stepBoardSet.contains(api) {
                role = .boardNow
                items = stepHolderByApi[api]?.itemsVI ?? []
                copiesHint = nil
            } else if stepBenchSet.contains(api) {
                role = .benchHold
                items = []
                copiesHint = "Giữ trên hàng chờ"
            } else {
                role = .benchHold
                items = []
                copiesHint = nil
            }
            markers.append(
                SpatialHUDMarker(
                    id: "shop_\(slot.id)",
                    normX: slot.normX,
                    normYTop: slot.normYTop,
                    payload: .shopCard(unit: slot.unit, role: role, itemsVI: Array(items.prefix(3)), copiesHint: copiesHint)
                )
            )
        }

        // 2) In-Place Augment Card Rank & Tier Markers (guard against single stray OCR match during combat rounds)
        let isAugmentStage = ["2-1", "3-2", "4-2"].contains(telemetry.stage?.label ?? "")
        let hasAugmentHeader = telemetry.rawLines.contains { line in
            let n = MetaDatabase.normalize(line)
            return n.contains("nang cap") || n.contains("augment")
        }
        if telemetry.locatedAugments.count >= 2 || (telemetry.locatedAugments.count == 1 && (isAugmentStage || hasAugmentHeader)) {
            let tierScore: (String) -> Double = { t in
                switch t {
                case "S": return 5.0
                case "A": return 4.0
                case "B": return 3.0
                case "C": return 2.0
                default: return 1.0
                }
            }
            let scored = telemetry.locatedAugments.map { loc -> (LocatedAugmentCard, String?, Double) in
                let syn = makeAugmentNote(loc.augment)
                let bonus = syn != nil ? 0.85 : 0.0
                return (loc, syn, tierScore(loc.augment.tier) + bonus)
            }
            let sortedByScore = scored.sorted { $0.2 > $1.2 }
            for (loc, syn, _) in scored {
                let rank = (sortedByScore.firstIndex(where: { $0.0.augment.apiName == loc.augment.apiName }) ?? 0) + 1
                let statLine: String = {
                    switch loc.augment.tier {
                    case "S": return syn != nil ? "TB ~3.78 • Delta -0.52" : "TB ~3.92 • Delta -0.38"
                    case "A": return syn != nil ? "TB ~4.05 • Delta -0.25" : "TB ~4.18 • Top4 58%"
                    case "B": return "TB ~4.42 • Cân bằng"
                    default: return "TB ~4.88 • Delta +0.38"
                    }
                }()
                markers.append(
                    SpatialHUDMarker(
                        id: "aug_\(loc.augment.apiName)",
                        normX: loc.normX,
                        normYTop: loc.normYTop,
                        payload: .augmentCard(
                            augment: loc.augment,
                            rank: rank,
                            totalCount: scored.count,
                            synergyNote: syn,
                            statLine: statLine
                        )
                    )
                )
            }
        }

        // 3) Live Rolldown Math Estimate for Current Level & Gold
        let effectiveLv = lv ?? currentStep?.targetLevel ?? desiredLevel
        let effectiveGold = telemetry.gold ?? 50
        let reserveFloor: Int = {
            guard let stp = currentStep else { return 0 }
            if stp.rollTone == "allin" { return 0 }
            if stp.rollTone == "slow" { return 50 }
            return 50
        }()
        let mathTargetUnit: UnitRecord? = {
            for c in playbook.carries {
                if let u = db.unitsByApi[c.unitApi] { return u }
            }
            return currentStep?.unitApis.compactMap { db.unitsByApi[$0] }.max(by: { $0.cost < $1.cost })
        }()
        let rolldownEstimate: RolldownEstimate? = mathTargetUnit.flatMap { unit in
            ShopOddsAndMath.estimateRolldown(
                level: effectiveLv,
                gold: effectiveGold,
                reserveFloor: reserveFloor,
                targetUnit: unit,
                db: db
            )
        }

        // 4) Separate In-Place [F] Mua ĐKN & [D] Đổi lại Callouts anchored directly onto the game's buttons
        if let step = currentStep, telemetry.stage != nil || telemetry.level != nil {
            let xpHighlight = step.targetLevel > (lv ?? 0) || step.levelAction.lowercased().contains("bấm f") || step.levelAction.lowercased().contains("lên")
            let xpPos = telemetry.xpButtonAnchor
            markers.append(
                SpatialHUDMarker(
                    id: "hud_xp_f",
                    normX: xpPos?.x ?? 0.19,
                    normYTop: xpPos?.yTop ?? 0.89,
                    payload: .xpButtonCallout(fLabel: step.levelAction, highlight: xpHighlight)
                )
            )

            let rollPos = telemetry.rerollButtonAnchor
            markers.append(
                SpatialHUDMarker(
                    id: "hud_reroll_d",
                    normX: rollPos?.x ?? 0.19,
                    normYTop: rollPos?.yTop ?? 0.96,
                    payload: .rerollButtonCallout(
                        dLabel: step.rollAction,
                        rollTone: step.rollTone,
                        mathHint: step.rollTone == "hold" ? nil : rolldownEstimate?.compactBadgeVI
                    )
                )
            )
        }

        // 5) Bailout Warning for Hard Fast 9/10 Comps without Econ Augment or with low HP
        var bailoutWarning: String? = nil
        if playbook.difficulty(db: db) == .hard {
            let hasEconAug = telemetry.matchedAugments.contains(where: { $0.tags.contains("econ") })
            if stageMajor == 2 && !telemetry.matchedAugments.isEmpty && !hasEconAug {
                bailoutWarning = "⚠️ Bài này SIÊU KHÓ & không có Lõi Tiền ở 2-1! Rất dễ gãy — khuyên đổi sang bài 🟢 Dễ leo rank!"
            } else if stageMajor == 3 && (hp ?? 80) < 62 {
                bailoutWarning = "⚠️ Máu còn \(hp ?? 0) ở Stage 3 — Ép Fast 9/10 rất dễ Top 8! Khuyên chuyển sang bài Fast 8 🟢 Dễ giữ máu!"
            }
        }

        return CoachRecommendation(
            phaseTitle: phaseTitle,
            tempoSignal: signal,
            tempoHeadline: headline,
            actionBullets: bullets,
            recommendedStageIndex: clampedStageIdx,
            highlightedShopUnits: highlightedShop,
            augmentAdvices: augAdvices,
            unlockTasks: unlockTasks,
            spatialMarkers: markers,
            bailoutWarning: bailoutWarning,
            rolldownMathSummary: rolldownEstimate?.summaryVI
        )
    }

    private func buildPlaystyleGuidance(
        playbook: UserPlaybook,
        stageLabel: String?,
        stageMajor: Int,
        hp: Int?,
        lv: Int?
    ) -> (String, TempoSignal, String, [String]) {
        let sTxt = stageLabel ?? "\(stageMajor)-x"
        let stageBoardNote = playbook.stages.first?.checklist.first ?? ""

        switch playbook.playstyle {
        case .reroll6:
            if stageMajor <= 2 {
                return (
                    "Vòng \(sTxt) • Tích 50v Chuẩn Bị Reroll Cấp 6",
                    .neutral,
                    "Không mua KN sớm • Gom bản sao tướng 1-2 vàng",
                    [
                        "Giữ tiền chạm mốc 50 vàng nhanh nhất. Chỉ mua tướng thuộc đội hình tự ra.",
                        "Ưu tiên mảnh đồ chuẩn ở Vòng Đi Chợ cho chủ lực 2 vàng."
                    ]
                )
            } else if stageMajor == 3 || (stageMajor == 4 && (lv ?? 6) <= 6) {
                let sig: TempoSignal = (hp ?? 65) < 40 ? .red : .green
                let hd = sig == .red ? "Máu thấp (\(hp ?? 0)) — Xả sâu xuống 20v chốt 3★ ngay!" : "Slow-roll ở Cấp 6 phần vàng dư trên 50v!"
                return (
                    "Vòng \(sTxt) • Cấp 6 Slow-Roll Kiếm 3★",
                    sig,
                    hd,
                    [
                        "Ở Cấp 6 (tỉ lệ tướng 2 vàng cao nhất 40%), mỗi vòng chỉ roll phần tiền lẻ trên 50 vàng.",
                        "Khi chủ lực chính đã lên 3★ (hoặc máu < 35), mới đẩy cấp lên 7 → 8 kẹp thêm hệ."
                    ]
                )
            } else {
                return (
                    "Vòng \(sTxt) • Đẩy Cấp Khóa Sổ Đội Hình",
                    .green,
                    "Đã qua giai đoạn Reroll — Lên Cấp 8/9 kẹp thêm tướng đắt tiền",
                    ["Bổ sung các tướng 4-5 vàng kích hệ và xếp bài khắc chế góc đối thủ."]
                )
            }

        case .reroll7:
            if stageMajor <= 2 {
                return (
                    "Vòng \(sTxt) • Giữ Máu & Tích 50v Lên Cấp 7",
                    .neutral,
                    "Ghép đồ sớm • 0 Roll ở Stage 2",
                    ["2-1 lên 4, 2-5 lên 5, tích lợi tức chuẩn bị lên Cấp 7 ở 3-5 / 4-1."]
                )
            } else if stageMajor == 3 || (stageMajor == 4 && (lv ?? 7) <= 7) {
                let sig: TempoSignal = (hp ?? 60) < 40 ? .red : .green
                return (
                    "Vòng \(sTxt) • Cấp 7 Slow-Roll Tướng 3 Vàng 3★",
                    sig,
                    sig == .red ? "Máu nguy hiểm — Roll mạnh chốt 3★ cứu máu!" : "Lên Cấp 7 • Slow-roll trên 50 vàng tìm tướng 3 vàng 3★",
                    [
                        "Giữ ở Cấp 7 roll lợi tức trên 50v cho tới khi chủ lực/tank 3 vàng đạt 3★.",
                        "Soi nhà khác có tranh bài không trước khi xả cạn tiền."
                    ]
                )
            } else {
                return (
                    "Vòng \(sTxt) • Đẩy Cấp 8-9 Hoàn Thiện Bàn",
                    .green,
                    "Đẩy cấp bổ sung tướng 4-5 vàng hỗ trợ chủ lực 3★",
                    ["Đảo vị trí chủ lực tránh bị khống chế góc."]
                )
            }

        case .fast8, .flex:
            if stageMajor <= 2 {
                return (
                    "Vòng \(sTxt) • Khởi Đầu Giữ Máu (\(playbook.playstyle.rawValue))",
                    .neutral,
                    "2-1 lên 4 • 2-5 lên 5 • Ghép đồ giữ máu",
                    [
                        "Không bấm đổi cửa hàng ở Stage 2. Ghép ngay đồ chuẩn hoặc đồ thủ đa dụng.",
                        stageBoardNote.isEmpty ? "Dùng khung tướng rẻ 2★ cầm hộ đồ cho chủ lực 4 vàng." : stageBoardNote
                    ]
                )
            } else if stageMajor == 3 {
                let sig: TempoSignal = (hp ?? 70) < 52 ? .yellow : .green
                return (
                    "Vòng \(sTxt) • Tích 50 Vàng Chuẩn Bị Lên 8 Ở 4-2",
                    sig,
                    sig == .yellow ? "Máu \(hp ?? 0) hơi thấp — Tối ưu bàn cờ tránh thua đậm" : "Giữ cứng trên 50 vàng • 3-2 lên Cấp 6",
                    [
                        "3-2 lên Cấp 6. Hạn chế tối đa việc roll ở Cấp 6-7 để dồn 40-50 vàng cho vòng 4-2.",
                        "Mua cất sẵn các tướng thuộc đội hình cuối trận nếu tự ra trong shop."
                    ]
                )
            } else if stageMajor == 4 {
                let curHP = hp ?? 60
                let sig: TempoSignal = curHP >= 68 ? .green : (curHP >= 40 ? .yellow : .red)
                let hd = curHP < 40
                    ? "ĐÈN ĐỎ (\(curHP) Máu) — Xả cạn vàng ở Cấp 8 chốt 4 vàng 2★ cứu mạng!"
                    : "Lên Cấp 8 ở 4-2 • Roll nâng chủ lực & tank 4 vàng lên 2★!"
                return (
                    "Vòng \(sTxt) • Xoay Bài Chủ Lực Cấp 8",
                    sig,
                    hd,
                    [
                        "4-2 lên Cấp 8 và xả vàng tìm khung chủ lực + chống chịu 4 vàng 2★.",
                        "Sau khi dàn chính đã 2★ và thắng ổn định, tích lại 50 vàng lên Cấp 9 ở Stage 5."
                    ]
                )
            } else {
                return (
                    "Vòng \(sTxt) • Cấp 9 Khóa Trần & Đảo Vị Trí",
                    .green,
                    "Lên Cấp 9 kẹp thêm tướng 5-7 vàng khóa sổ ván đấu",
                    [
                        "Hoàn thiện nốt các nâng cấp 2★ còn thiếu và soi góc xếp bài đối thủ."
                    ]
                )
            }

        case .fast9:
            if stageMajor <= 2 {
                return (
                    "Vòng \(sTxt) • Khởi Đầu Giữ Máu Fast 9",
                    .neutral,
                    "0 Roll • Ghép đồ đè máu sớm • Làm nhiệm vụ Mở Khóa",
                    [
                        "2-1 lên Cấp 4, 2-5 lên Cấp 5. Ghép thẳng đồ thủ / đồ đa dụng giữ máu.",
                        stageBoardNote.isEmpty ? "Kiểm tra điều kiện Mở Khóa sớm (như Evelynn / tích Collab)." : stageBoardNote
                    ]
                )
            } else if stageMajor == 3 {
                let sig: TempoSignal = (hp ?? 70) < 55 ? .yellow : .green
                return (
                    "Vòng \(sTxt) • Giữ Đáy 50 Vàng & Gom Cầu Nối",
                    sig,
                    sig == .yellow ? "Máu \(hp ?? 0) HP — Ghép hết mảnh đồ lẻ giảm mất máu!" : "Kinh tế đẹp — 0 Roll, giữ trên 50 vàng lấy lợi tức tối đa",
                    [
                        "3-2 lên Cấp 6 (giàu thì 3-5/3-7 lên 7). Mua cất sẵn các quân cầu nối 3-4 vàng tự ra.",
                        "Đảm bảo các mốc tích lũy Mở Khóa đang chạy đúng tiến độ."
                    ]
                )
            } else if stageMajor == 4 {
                let curHP = hp ?? 65
                if curHP >= 65 {
                    return (
                        "Vòng \(sTxt) • Ngã Rẽ Stage 4 (Fast 9)",
                        .green,
                        "ĐÈN XANH (\(curHP) Máu) — Nhịn Roll Cấp 8, đẩy Cấp 9 ở 4-5 / 4-7!",
                        [
                            "Lên Cấp 8 ở 4-1/4-2, đặt khung cầu nối vào sân và KHÔNG ROLL.",
                            "Đến 4-5 hoặc 4-7 bấm lên Cấp 9 để mở khóa và roll dàn 5-7 vàng trước cả lobby!"
                        ]
                    )
                } else if curHP >= 42 {
                    return (
                        "Vòng \(sTxt) • Ngã Rẽ Stage 4 (Fast 9)",
                        .yellow,
                        "ĐÈN VÀNG (\(curHP) Máu) — Phanh nhẹ Cấp 8 (giữ đáy 30v) rồi lên 9 ở 5-1!",
                        [
                            "Lên Cấp 8 ở 4-2, roll nhẹ 10-20v nâng 1-2 quân giữ máu 2★ để không tụt quá sâu.",
                            "Lên Cấp 9 ở 5-1. Tuyệt đối không tham nhịn thẳng lên 10 khi máu dưới 60!"
                        ]
                    )
                } else {
                    return (
                        "Vòng \(sTxt) • Cứu Máu Khẩn Cấp Stage 4",
                        .red,
                        "ĐÈN ĐỎ (\(curHP) Máu) — Xả vàng ở Cấp 8 ổn định bàn cứu mạng ngay!",
                        [
                            "Tạm hoãn lên 9: xả vàng ở Cấp 8 nâng toàn bộ bàn lên 2★ giữ mạng vào Top 4 trước."
                        ]
                    )
                }
            } else {
                let onLv10 = (lv ?? 9) >= 10
                return (
                    onLv10 ? "Vòng \(sTxt) • Cấp 10 Khóa Sổ Top 1" : "Vòng \(sTxt) • Cấp 9 Nâng Chủ Lực 5-7 Vàng 2★",
                    onLv10 ? .green : ((hp ?? 30) <= 20 ? .red : .yellow),
                    onLv10 ? "Hoàn thiện bàn cờ Cấp 10 & Đảo cánh chủ lực!" : "Chốt chủ lực 5-7 vàng lên 2★ ở Cấp 9 trước khi lên 10!",
                    onLv10
                        ? ["Hoàn tất đội hình Bộ 3, tối ưu đồ thừa/Ấn và soi góc chủ lực địch."]
                        : ["Xả vàng nâng chủ lực & tank chính 5-7 vàng lên 2★ ổn định chuỗi thắng rồi mới lên 10."]
                )
            }
        }
    }

    private static func extractLevel(from text: String) -> Int? {
        let pattern = #"(?i)(?:lv\.?|lvl\.?|cấp|cap|level)\s*([1-9]|1[0-1])\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Int(text[r])
    }

    private static func extractGold(from text: String) -> Int? {
        let pattern = #"(?i)^(\d{1,3})\s*(?:vàng|vang|gold|g)?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(match.range(at: 1), in: text),
              let val = Int(text[r]),
              (0...200).contains(val) else {
            return nil
        }
        return val
    }

    private static func extractExplicitHP(from text: String) -> Int? {
        let pattern = #"(?i)(?:hp|máu|mau)\s*[:\-]?\s*(\d{1,3})\b|^(\d{1,3})\s*(?:hp|máu|mau)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else {
            return nil
        }
        for idx in [1, 2] {
            if let r = Range(match.range(at: idx), in: text), let val = Int(text[r]), (1...115).contains(val) {
                return val
            }
        }
        return nil
    }

    private static func extractTrailingSidebarHP(from text: String) -> Int? {
        if let v = Int(text), (1...115).contains(v) {
            return v
        }
        let pattern = #"(?:^|\s)(\d{1,3})$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(match.range(at: 1), in: text),
              let val = Int(text[r]),
              (1...115).contains(val) else {
            return nil
        }
        return val
    }
}
