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
            rawLines: rawLines
        )
    }

    /// Evaluates real-time telemetry dynamically against WHATEVER `UserPlaybook` the player currently has active!
    public func evaluate(
        telemetry: GameTelemetry,
        playbook: UserPlaybook,
        ownedCarryCopies: Int = 0,
        contestedCarryCopies: Int = 0
    ) -> CoachRecommendation {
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

        let stageLabel = telemetry.stage?.label
        let evalAugment: (AugmentRecord) -> (expectedDelta: Double, note: String?, statLine: String, isTrap: Bool) = { aug in
            Self.scoreAugmentContextual(
                aug: aug,
                playbook: playbook,
                playbookTraits: playbookTraits,
                stageMajor: stageMajor,
                stageLabel: stageLabel,
                hp: hp
            )
        }

        let augAdvices: [MatchedAugmentAdvice] = telemetry.matchedAugments.map { aug in
            let ev = evalAugment(aug)
            return MatchedAugmentAdvice(
                record: aug,
                synergyNote: ev.note,
                estimatedDelta: ev.expectedDelta,
                statLineVI: ev.statLine,
                isTrap: ev.isTrap
            )
        }
        .sorted { $0.estimatedDelta < $1.estimatedDelta }

        let unlockTasks = TeamCodeCodec.extractUnlockTasks(for: playbook, snapshot: db.snapshot)

        // Adaptive Playstyle Tempo Coaching (Fast 9 vs Fast 8 vs Reroll Lv6 vs Reroll Lv7 vs Flex)
        var (phaseTitle, signal, headline, bullets) = buildPlaystyleGuidance(
            playbook: playbook,
            stageLabel: telemetry.stage?.label,
            stageMajor: stageMajor,
            hp: hp,
            lv: lv
        )

        // Compound Economy Trajectory Projection
        let economyProjection = EconomyProjector.projectToNextSpike(
            stage: telemetry.stage,
            level: lv,
            gold: telemetry.gold,
            playstyle: playbook.playstyle
        )
        if let econ = economyProjection, econ.isBrokeWarning || econ.interestLostIfPressFNow >= 1 {
            bullets.append(econ.detailVI)
        }

        // Build exact normalized Spatial HUD Markers strictly for 3 Augment Cards (2-1 / 3-2 / 4-2).
        // Champion shop buying uses Riot's 0ms Team Planner ("Chép mã") + HUD MUA badges for zero lag/drift.
        var markers: [SpatialHUDMarker] = []

        // Contextual In-Place Augment EV Rank & Trap Alert Markers
        let isAugmentStage = ["2-1", "3-2", "4-2"].contains(telemetry.stage?.label ?? "")
        let hasAugmentHeader = telemetry.rawLines.contains { line in
            let n = MetaDatabase.normalize(line)
            return n.contains("nang cap") || n.contains("augment")
        }
        if telemetry.locatedAugments.count >= 2 || (telemetry.locatedAugments.count == 1 && (isAugmentStage || hasAugmentHeader)) {
            let scored = telemetry.locatedAugments.map { loc in
                (loc: loc, eval: evalAugment(loc.augment))
            }
            let sortedByBest = scored.sorted { $0.eval.expectedDelta < $1.eval.expectedDelta }
            for item in scored {
                let rank = (sortedByBest.firstIndex(where: { $0.loc.augment.apiName == item.loc.augment.apiName }) ?? 0) + 1
                markers.append(
                    SpatialHUDMarker(
                        id: "aug_\(item.loc.augment.apiName)",
                        normX: item.loc.normX,
                        normYTop: item.loc.normYTop,
                        payload: .augmentCard(
                            augment: item.loc.augment,
                            rank: rank,
                            totalCount: scored.count,
                            synergyNote: item.eval.note,
                            statLine: item.eval.statLine,
                            isTrap: item.eval.isTrap
                        )
                    )
                )
            }
        }

        // 3) Live Hypergeometric Bag-Depletion Rolldown EV & [F] vs [D] Solver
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
                db: db,
                ownedCopies: ownedCarryCopies,
                contestedCopiesOut: contestedCarryCopies,
                wantThreeStar: playbook.playstyle == .reroll6 || playbook.playstyle == .reroll7
            )
        }

        // 4) Bailout Warning for Hard Fast 9/10 Comps without Econ Augment or with low HP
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
            rolldownMathSummary: rolldownEstimate?.summaryVI,
            rolldownEstimate: rolldownEstimate,
            economyProjection: economyProjection
        )
    }

    /// Builds a cached stage-aware radar for immediate splash ("Kẹp"), future-level bench holds ("Để dành"),
    /// temporary board item holders ("→Carry" / "Tạm"), and a 10-slot Riot Team Planner roster.
    public func buildStageBuyPlan(
        playbook: UserPlaybook,
        stageIndex: Int,
        shopUnits: [UnitRecord]
    ) -> StageBuyPlan {
        guard !playbook.stages.isEmpty, let finalStep = playbook.stages.last else {
            return .empty
        }
        let idx = min(max(0, stageIndex), playbook.stages.count - 1)
        let currentStep = playbook.stages[idx]
        let currentBoardSet = Set(currentStep.unitApis)
        let finalBoardSet = Set(finalStep.unitApis)
        let shopSet = Set(shopUnits.map(\.apiName))
        let carrySet = Set(playbook.carries.map(\.unitApi))

        // 1. Temporary board holders & pivot-out units
        var tempHolders: [String: String] = [:]
        for assign in currentStep.itemHolders {
            if let target = assign.forCarryNameVI, !target.isEmpty {
                tempHolders[assign.holderApi] = "→\(target)"
            }
        }
        if idx < playbook.stages.count - 1 {
            let futureOutSet = Set(playbook.stages[(idx + 1)...].flatMap(\.transitionOutApis))
            for api in currentStep.unitApis where tempHolders[api] == nil && !carrySet.contains(api) {
                if !finalBoardSet.contains(api) || futureOutSet.contains(api) {
                    tempHolders[api] = "Tạm"
                }
            }
        }

        // 2. Splash / Next-Level Slot-Ins ("Kẹp thêm / Lên cấp", max 5)
        var splashUnits: [TrackedBuyUnit] = []
        var seenSplash = Set<String>()

        @inline(__always)
        func appendSplash(_ unit: UnitRecord, role: UnitTrackRole, badgeText: String, tooltipVI: String) {
            guard splashUnits.count < 5,
                  !currentBoardSet.contains(unit.apiName),
                  seenSplash.insert(unit.apiName).inserted else { return }
            splashUnits.append(
                TrackedBuyUnit(
                    unit: unit,
                    role: role,
                    badgeText: badgeText,
                    tooltipVI: tooltipVI,
                    isInLiveShop: shopSet.contains(unit.apiName),
                    holdOnlyAbove50Gold: false
                )
            )
        }

        // 2a. Next-level slot-ins from playbook progression
        if idx + 1 < playbook.stages.count {
            let nextStep = playbook.stages[idx + 1]
            let addedNext = nextStep.unitApis
                .filter { !currentBoardSet.contains($0) }
                .sorted { (db.unitsByApi[$0]?.cost ?? 9, $0) < (db.unitsByApi[$1]?.cost ?? 9, $1) }

            if nextStep.targetLevel <= currentStep.targetLevel + 1 {
                let pickedApis: [String]
                if nextStep.targetLevel >= 8 && addedNext.count >= 3 {
                    pickedApis = Array(
                        addedNext.filter { api in
                            guard let u = db.unitsByApi[api] else { return false }
                            return !carrySet.contains(api) && u.cost <= 3
                        }.prefix(2)
                    )
                } else {
                    pickedApis = Array(addedNext.prefix(2))
                }
                for api in pickedApis {
                    guard let u = db.unitsByApi[api] else { continue }
                    let hint = u.traitsVI.first
                    let tip = "\(u.nameVI) (\(u.cost)v) • Kẹp ngay khi lên Cấp \(nextStep.targetLevel)"
                        + (hint.map { " (kích \($0))" } ?? "")
                    appendSplash(
                        u,
                        role: .nextLevelAdd(level: nextStep.targetLevel, traitHint: hint),
                        badgeText: "+Lv\(nextStep.targetLevel)",
                        tooltipVI: tip
                    )
                }
            } else if nextStep.targetLevel == currentStep.targetLevel + 2 {
                let midLv = currentStep.targetLevel + 1
                let bridge = addedNext.compactMap { db.unitsByApi[$0] }
                    .filter { !$0.isUnlockable && !carrySet.contains($0.apiName) && $0.cost <= min(4, midLv - 1) }
                if let firstBridge = bridge.first {
                    let hint = firstBridge.traitsVI.first
                    appendSplash(
                        firstBridge,
                        role: .nextLevelAdd(level: midLv, traitHint: hint),
                        badgeText: "+Lv\(midLv)",
                        tooltipVI: "\(firstBridge.nameVI) (\(firstBridge.cost)v) • Kẹp cầu nối khi lên Cấp \(midLv)"
                            + (hint.map { " (kích \($0))" } ?? "")
                    )
                }
                if currentStep.targetLevel == 4 && bridge.count >= 2 {
                    let secondBridge = bridge[1]
                    let hint = secondBridge.traitsVI.first
                    appendSplash(
                        secondBridge,
                        role: .nextLevelAdd(level: nextStep.targetLevel, traitHint: hint),
                        badgeText: "+Lv\(nextStep.targetLevel)",
                        tooltipVI: "\(secondBridge.nameVI) (\(secondBridge.cost)v) • Bổ sung ở Cấp \(nextStep.targetLevel)"
                            + (hint.map { " (kích \($0))" } ?? "")
                    )
                }
            }
        }

        // 2b. Curated altOpeners (Lv <= 6)
        if currentStep.targetLevel <= 6 {
            for alt in currentStep.altOpeners where splashUnits.count < 5 {
                for api in alt.unitApis where splashUnits.count < 5 {
                    guard !currentBoardSet.contains(api), let u = db.unitsByApi[api] else { continue }
                    appendSplash(
                        u,
                        role: .flexSplash(reason: alt.label),
                        badgeText: "Khung phụ",
                        tooltipVI: "\(u.nameVI) (\(u.cost)v) • Khung mở bài thay thế: \(alt.label)"
                    )
                }
            }
        }

        // 2c. Smart 1-off trait-breakpoint flex units (when splashUnits.count < 3 & Lv <= 8)
        if splashUnits.count < 3 && currentStep.targetLevel <= 8 {
            var traitCounts: [String: Int] = [:]
            for api in currentBoardSet {
                guard let u = db.unitsByApi[api] else { continue }
                for tr in u.traitsVI {
                    traitCounts[tr, default: 0] += 1
                }
            }
            let oneOffTraits = Set(
                traitCounts.compactMap { name, count -> String? in
                    guard count >= 1,
                          let tr = db.traitsByNameVI[name],
                          !tr.isUnique,
                          tr.breakpoints.contains(count + 1) else { return nil }
                    return name
                }
            )
            if !oneOffTraits.isEmpty {
                let maxCost = currentStep.targetLevel <= 5 ? 3 : (currentStep.targetLevel <= 7 ? 4 : 5)
                let futureHoldCandidates = Set(currentStep.benchHoldApis).union(carrySet)
                let allTargetApis = playbook.allTargetUnitApis
                let candidates: [(unit: UnitRecord, traitName: String)] = db.snapshot.units.compactMap { u in
                    guard !currentBoardSet.contains(u.apiName),
                          !seenSplash.contains(u.apiName),
                          !futureHoldCandidates.contains(u.apiName),
                          !u.isUnlockable,
                          u.cost <= maxCost,
                          let matched = u.traitsVI.first(where: { oneOffTraits.contains($0) }) else {
                        return nil
                    }
                    return (u, matched)
                }.sorted { a, b in
                    let sa = shopSet.contains(a.unit.apiName) ? 0 : 1
                    let sb = shopSet.contains(b.unit.apiName) ? 0 : 1
                    if sa != sb { return sa < sb }
                    let ta = allTargetApis.contains(a.unit.apiName) ? 0 : 1
                    let tb = allTargetApis.contains(b.unit.apiName) ? 0 : 1
                    if ta != tb { return ta < tb }
                    return a.unit.avgPlacement < b.unit.avgPlacement
                }

                var usedTraits = Set<String>()
                for cand in candidates where splashUnits.count < 3 {
                    if usedTraits.insert(cand.traitName).inserted {
                        appendSplash(
                            cand.unit,
                            role: .flexSplash(reason: "Kích \(cand.traitName)"),
                            badgeText: "Kẹp \(cand.traitName)",
                            tooltipVI: "\(cand.unit.nameVI) (\(cand.unit.cost)v) • Kẹp lẻ kích ngay mốc \(cand.traitName)"
                        )
                    }
                }
                for cand in candidates where splashUnits.count < 3 {
                    appendSplash(
                        cand.unit,
                        role: .flexSplash(reason: "Kích \(cand.traitName)"),
                        badgeText: "Kẹp \(cand.traitName)",
                        tooltipVI: "\(cand.unit.nameVI) (\(cand.unit.cost)v) • Kẹp lẻ kích ngay mốc \(cand.traitName)"
                    )
                }
            }
        }

        let sortedSplash = splashUnits.filter(\.isInLiveShop) + splashUnits.filter { !$0.isInLiveShop }

        // 3. Future-level bench holds ("Để dành Lv sau", max 6)
        var earliestBoardLevel: [String: Int] = [:]
        var earliestFutureBenchLevel: [String: Int] = [:]
        if idx + 1 < playbook.stages.count {
            for stp in playbook.stages[(idx + 1)...] {
                for api in stp.unitApis where earliestBoardLevel[api] == nil {
                    earliestBoardLevel[api] = stp.targetLevel
                }
                for api in stp.benchHoldApis where earliestFutureBenchLevel[api] == nil {
                    earliestFutureBenchLevel[api] = stp.targetLevel
                }
            }
        }
        var earliestFutureLevel = earliestBoardLevel
        for (api, lv) in earliestFutureBenchLevel where earliestFutureLevel[api] == nil {
            earliestFutureLevel[api] = lv
        }

        let splashApiSet = Set(sortedSplash.map { $0.unit.apiName })
        let explicitHoldSet = Set(currentStep.benchHoldApis)

        var holdCandidateApis: [String] = []
        var seenHold = Set<String>()
        func addHoldCandidate(_ api: String) {
            guard !currentBoardSet.contains(api),
                  !splashApiSet.contains(api),
                  seenHold.insert(api).inserted else { return }
            holdCandidateApis.append(api)
        }

        for api in currentStep.benchHoldApis {
            addHoldCandidate(api)
        }
        for carry in playbook.carries where earliestFutureLevel[carry.unitApi] != nil {
            addHoldCandidate(carry.unitApi)
        }
        if idx + 1 < playbook.stages.count {
            for stp in playbook.stages[(idx + 1)...] {
                for api in stp.unitApis {
                    addHoldCandidate(api)
                }
            }
        }

        var holdUnits: [TrackedBuyUnit] = []
        for api in holdCandidateApis.prefix(6) {
            guard let u = db.unitsByApi[api] else { continue }
            let targetLv = earliestFutureLevel[api] ?? finalStep.targetLevel
            let isCarry = carrySet.contains(api)
            let prefix = isCarry ? "★" : (u.isUnlockable ? "🔒" : "")
            let badge = "\(prefix)Lv\(targetLv)"
            let holdAbove50 = (currentStep.rollTone == "hold" && u.cost >= 2)
            var tipParts = ["\(u.nameVI) (\(u.cost)v) • Dùng từ Cấp \(targetLv)"]
            if isCarry { tipParts.append("Chủ lực chính") }
            if let un = u.unlockVI, !un.isEmpty { tipParts.append("Mở khóa: \(un)") }
            if holdAbove50 { tipParts.append("Chỉ mua gom khi tiền vẫn giữ ≥50 vàng") }

            holdUnits.append(
                TrackedBuyUnit(
                    unit: u,
                    role: .benchHold(targetLevel: targetLv, isCarry: isCarry, isUnlockable: u.isUnlockable),
                    badgeText: badge,
                    tooltipVI: tipParts.joined(separator: " • "),
                    isInLiveShop: shopSet.contains(api),
                    holdOnlyAbove50Gold: holdAbove50
                )
            )
        }

        let indexedHold = holdUnits.enumerated().sorted { a, b in
            let ia = a.element.isInLiveShop ? 0 : 1
            let ib = b.element.isInLiveShop ? 0 : 1
            if ia != ib { return ia < ib }
            let ea = explicitHoldSet.contains(a.element.unit.apiName) ? 0 : 1
            let eb = explicitHoldSet.contains(b.element.unit.apiName) ? 0 : 1
            if ea != eb { return ea < eb }
            if case let .benchHold(lvA, carryA, _) = a.element.role,
               case let .benchHold(lvB, carryB, _) = b.element.role {
                if lvA != lvB { return lvA < lvB }
                let ca = carryA ? 0 : 1
                let cb = carryB ? 0 : 1
                if ca != cb { return ca < cb }
            }
            if a.element.unit.cost != b.element.unit.cost {
                return a.element.unit.cost < b.element.unit.cost
            }
            return a.offset < b.offset
        }.map(\.element)

        // 4. Smart 10-slot Riot Team Planner roster
        var plannerApis: [String] = []
        var seenPlanner = Set<String>()
        func addPlanner(_ api: String) {
            guard plannerApis.count < 10,
                  let u = db.unitsByApi[api],
                  !u.code.isEmpty,
                  seenPlanner.insert(api).inserted else { return }
            plannerApis.append(api)
        }

        currentStep.unitApis.forEach(addPlanner)
        currentStep.benchHoldApis.forEach(addPlanner)
        if idx + 1 < playbook.stages.count {
            playbook.stages[idx + 1].unitApis.forEach(addPlanner)
        }
        for carry in playbook.carries where currentBoardSet.contains(carry.unitApi) || earliestFutureLevel[carry.unitApi] != nil {
            addPlanner(carry.unitApi)
        }
        if idx + 1 < playbook.stages.count {
            for stp in playbook.stages[(idx + 1)...] {
                stp.unitApis.forEach(addPlanner)
            }
        }

        return StageBuyPlan(
            temporaryBoardHolders: tempHolders,
            splashUnits: sortedSplash,
            holdUnits: indexedHold,
            smartPlannerUnitApis: plannerApis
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

    private static let levelRegex = try! NSRegularExpression(pattern: #"(?i)(?:lv\.?|lvl\.?|cấp|cap|level)\s*([1-9]|1[0-1])\b"#)
    private static let goldRegex = try! NSRegularExpression(pattern: #"(?i)^(\d{1,3})\s*(?:vàng|vang|gold|g)?$"#)
    private static let explicitHPRegex = try! NSRegularExpression(pattern: #"(?i)(?:hp|máu|mau)\s*[:\-]?\s*(\d{1,3})\b|^(\d{1,3})\s*(?:hp|máu|mau)$"#)
    private static let trailingSidebarHPRegex = try! NSRegularExpression(pattern: #"(?:^|\s)(\d{1,3})$"#)

    private static func tierBaseDelta(_ tier: String) -> Double {
        switch tier {
        case "S": return -0.36
        case "A": return -0.18
        case "B": return 0.02
        case "C": return 0.26
        default: return 0.46
        }
    }

    private static func scoreAugmentContextual(
        aug: AugmentRecord,
        playbook: UserPlaybook,
        playbookTraits: Set<String>,
        stageMajor: Int,
        stageLabel: String?,
        hp: Int?
    ) -> (expectedDelta: Double, note: String?, statLine: String, isTrap: Bool) {
        let baseDelta = tierBaseDelta(aug.tier)
        var delta: Double = baseDelta
        if let stageLabel,
           ["2-1", "3-2", "4-2"].contains(stageLabel),
           let stTier = aug.stageTiers[stageLabel],
           !stTier.isEmpty {
            let stageDelta = tierBaseDelta(stTier)
            delta = stageDelta * 0.55 + baseDelta * 0.45
        }
        let effTier = aug.effectiveTier(forStage: stageLabel)
        if aug.rarity.lowercased() == "prismatic" && (effTier == "S" || effTier == "A") {
            delta -= 0.04
        }

        let normDesc = MetaDatabase.normalize(aug.nameVI + " " + aug.descVI)
        let isTraitMatch = playbookTraits.contains(where: { $0.count >= 3 && normDesc.contains($0) })
        let isRecommendedForPlaybook = playbook.recommendedAugmentApis.contains(aug.apiName)
        let isEcon = aug.tags.contains("econ")
        let isCombatOrItem = aug.tags.contains("combat") || aug.tags.contains("items") || aug.tags.contains("trait")
        let isPureEcon = isEcon && !aug.tags.contains("combat") && !aug.tags.contains("items")
        let isRerollMatch = (playbook.playstyle == .reroll6 || playbook.playstyle == .reroll7) &&
            (normDesc.contains("doi lai") || normDesc.contains("cua hang") || normDesc.contains("3 sao"))

        var note: String? = nil
        var isTrap = false

        if isPureEcon && (stageMajor >= 4 || (stageMajor >= 3 && (hp ?? 80) < 52)) {
            isTrap = true
            delta += 0.85
            note = "🪤 BẪY LÕI TIỀN Ở \(hp ?? 42) MÁU — Dễ Top 8, chọn Lõi Đánh Nhau!"
        } else if (hp ?? 80) <= 38 && (isEcon || normDesc.contains("kinh nghiem") || normDesc.contains("len cap")) {
            isTrap = true
            delta += 0.72
            note = "🪤 BẪY MÁU THẤP (\(hp ?? 38) HP) — Cần Lõi Giao Tranh cứu mạng!"
        } else {
            if isRecommendedForPlaybook {
                delta -= 0.28
                note = "★ Lõi chuẩn Thách Đấu cho bài này!"
            } else if isTraitMatch {
                delta -= 0.24
                note = "Khớp trực tiếp Tộc/Hệ của bài!"
            } else if playbook.playstyle == .fast9 && isEcon && stageMajor <= 2 {
                delta -= 0.26
                note = "Lõi Kinh Tế — Chuẩn bài Fast 9!"
            } else if isRerollMatch {
                delta -= 0.22
                note = "Lõi hỗ trợ Reroll 3★!"
            }

            if let firstPrio = playbook.augmentPriority.first {
                let tagKey = AugmentCategoryPriority.matchingTagKey(for: firstPrio)
                if aug.tags.contains(tagKey) {
                    delta -= 0.10
                    if note == nil {
                        note = "Ưu tiên #1 nhóm \(AugmentCategoryPriority.labelVI(for: firstPrio))"
                    }
                }
            }

            if (hp ?? 80) <= 48 && stageMajor >= 3 && isCombatOrItem && !isPureEcon {
                delta -= 0.16
                if note == nil {
                    note = "⚔️ Ưu tiên Lõi Giao Tranh giữ máu"
                }
            }
        }

        let roundedDelta = (delta * 100.0).rounded() / 100.0
        let estAvg = min(6.2, max(2.8, 4.30 + roundedDelta))
        let deltaStr = String(format: "%+.2f", roundedDelta)
        let statLine = isTrap
            ? String(format: "⚠️ BẪY • TB ~%.2f • Δ %@", estAvg, deltaStr)
            : String(format: "TB ~%.2f • Δ %@", estAvg, deltaStr)

        return (roundedDelta, note, statLine, isTrap)
    }

    private static func extractLevel(from text: String) -> Int? {
        guard let match = levelRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Int(text[r])
    }

    private static func extractGold(from text: String) -> Int? {
        guard let match = goldRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(match.range(at: 1), in: text),
              let val = Int(text[r]),
              (0...200).contains(val) else {
            return nil
        }
        return val
    }

    private static func extractExplicitHP(from text: String) -> Int? {
        guard let match = explicitHPRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else {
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
        guard let match = trailingSidebarHPRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(match.range(at: 1), in: text),
              let val = Int(text[r]),
              (1...115).contains(val) else {
            return nil
        }
        return val
    }
}
