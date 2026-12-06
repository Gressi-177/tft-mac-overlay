import Testing
import Foundation
import CoreGraphics
@testable import TFTDomain
@testable import VisionSensor

@Suite("TFT v2 Meta Sync, TeamCode Codec & Multi-Playbook Tests")
struct TFTDomainTests {
    @Test("Loads full seasonal snapshot with comps, units, items, augments, and traits")
    func testLoadSeedSnapshot() throws {
        let db = try MetaDatabase.loadBestAvailable()
        #expect(db.snapshot.units.count >= 80)
        #expect(db.snapshot.items.count >= 100)
        #expect(db.snapshot.augments.count >= 300)
        #expect(db.snapshot.comps.count >= 40)
        #expect(db.snapshot.traits.count >= 30)
    }

    @Test("Encodes and decodes Riot Team Planner 02 codes and extracts Unlock quests")
    func testTeamCodeRoundTripAndUnlocks() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let apis = ["DA_Galio19", "DA_KSante19", "DA_Rell19", "DA_Smeech19", "DA_Sona19"]
        let code = TeamCodeCodec.encode(unitApis: apis, snapshot: db.snapshot)
        #expect(code.hasPrefix("02"))
        #expect(code.hasSuffix(db.snapshot.tftSet))

        let decoded = TeamCodeCodec.decode(code, snapshot: db.snapshot)
        #expect(decoded?.units.count == 5)

        let pb = PlaybookStore.makePlaybookFromTeamCode(
            title: "Test Custom Comp",
            teamCode: code,
            playstyle: .fast9,
            note: "Ghi chú riêng",
            snapshot: db.snapshot
        )
        #expect(pb != nil)
        let quests = TeamCodeCodec.extractUnlockTasks(for: pb!, snapshot: db.snapshot)
        #expect(quests.contains(where: { $0.unitNameVI == "Smeech" }))
        #expect(quests.contains(where: { $0.unitNameVI.contains("Sona") }))
    }

    @Test("Adapts CoachEngine advice to Fast 9 vs Reroll Cấp 6 playbooks")
    func testPlaystyleAdaptiveCoach() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let engine = CoachEngine(db: db)

        let obs: [TFTDomain.RecognizedTextObservation] = [
            .init(text: "3-2", normX: 0.50, normYTop: 0.04),
            .init(text: "78", normX: 0.92, normYTop: 0.30),
            .init(text: "Lv. 6", normX: 0.16, normYTop: 0.80),
            .init(text: "54", normX: 0.50, normYTop: 0.80),
            .init(text: "Zac", normX: 0.25, normYTop: 0.90)
        ]
        let tel = engine.parseObservations(obs, sourceName: "Test")

        let rerollPB = UserPlaybook(
            title: "Reroll Zac",
            playstyle: .reroll6,
            stages: [CompStepPlan(targetLevel: 6, title: "Cấp 6", stageHint: "3-2", levelAction: "Giữ Cấp 6", rollAction: "Slow-roll", unitApis: ["DA_Zac19"])]
        )
        let recReroll = engine.evaluate(telemetry: tel, playbook: rerollPB)
        #expect(recReroll.tempoHeadline.contains("Slow-roll"))
        #expect(recReroll.highlightedShopUnits.first?.nameVI == "Zac")
    }

    @Test("v5 Step-by-Step Match GPS has Lv4..10 boards, 4x7 positions, early item holders & bench holds")
    func testV5MatchGPSSteps() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let engine = CoachEngine(db: db)

        // All 63 comps in seed snapshot should have rich step-by-step plans
        #expect(db.snapshot.comps.allSatisfy { $0.steps.count >= 4 })

        let lilbear = PlaybookStore.defaultSeedPlaybooks(snapshot: db.snapshot)[0]
        #expect(lilbear.stages.count == 6)
        #expect(lilbear.stages[0].targetLevel == 4)
        #expect(lilbear.stages[0].altOpeners.count == 2) // Primary opener + 2 alt openers = 3 tabs
        #expect(!lilbear.stages[0].itemHolders.isEmpty)
        #expect(!lilbear.stages[2].benchHoldApis.isEmpty)
        #expect(!lilbear.stages[4].transitionOutApis.isEmpty)

        for step in lilbear.stages {
            #expect(step.unitApis.count == step.targetLevel)
            for pos in step.positions {
                #expect((0..<4).contains(pos.row))
                #expect((0..<7).contains(pos.col))
            }
        }

        // Verify CoachEngine maps Lv.4 (2-1) -> step 0, Lv.9 (4-5) -> step 4, Lv.10 (5-1) -> step 5
        let recLv4 = engine.evaluate(telemetry: GameTelemetry(stage: StageCode(major: 2, minor: 1), playerHP: 100, level: 4, gold: 10), playbook: lilbear)
        #expect(recLv4.recommendedStageIndex == 0)

        let recLv9 = engine.evaluate(telemetry: GameTelemetry(stage: StageCode(major: 4, minor: 5), playerHP: 74, level: 9, gold: 42), playbook: lilbear)
        #expect(recLv9.recommendedStageIndex == 4)

        let recLv10 = engine.evaluate(telemetry: GameTelemetry(stage: StageCode(major: 5, minor: 1), playerHP: 18, level: 10, gold: 36), playbook: lilbear)
        #expect(recLv10.recommendedStageIndex == 5)
    }

    @Test("v6 Spatial AR Overlay locates duplicate Shop slots, ranks 3 Augments, and rates Comp Difficulty")
    func testSpatialOverlayMarkersAndDifficulty() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let engine = CoachEngine(db: db)

        let playbooks = PlaybookStore.defaultSeedPlaybooks(snapshot: db.snapshot)
        #expect(playbooks[0].difficulty(db: db) == .hard)
        if playbooks.count >= 2 {
            #expect(playbooks[1].difficulty(db: db) == .easy)
        }

        let augS = db.snapshot.augments.first(where: { $0.tier == "S" && $0.nameVI.count >= 6 })!
        let augC = db.snapshot.augments.first(where: { $0.tier == "C" && $0.nameVI.count >= 6 })!

        // Two copies of Zac in slots 1 (0.26) and 4 (0.68) + two augments at 0.30 and 0.70
        let obs: [TFTDomain.RecognizedTextObservation] = [
            .init(text: "2-1", normX: 0.50, normYTop: 0.04),
            .init(text: "Lv. 4", normX: 0.16, normYTop: 0.80),
            .init(text: augC.nameVI, normX: 0.30, normYTop: 0.45),
            .init(text: augS.nameVI, normX: 0.70, normYTop: 0.45),
            .init(text: "Zac", normX: 0.26, normYTop: 0.92),
            .init(text: "Zac", normX: 0.68, normYTop: 0.92)
        ]
        let tel = engine.parseObservations(obs, sourceName: "SpatialTest")
        #expect(tel.locatedShopSlots.count == 2)
        #expect(tel.locatedAugments.count == 2)

        let rerollPB = UserPlaybook(
            title: "Reroll Zac",
            playstyle: .reroll6,
            stages: [CompStepPlan(targetLevel: 6, title: "Cấp 6", stageHint: "3-2", levelAction: "Giữ Cấp 6", rollAction: "Slow-roll", unitApis: ["DA_Zac19"])]
        )
        let rec = engine.evaluate(telemetry: tel, playbook: rerollPB)
        let shopMarkers = rec.spatialMarkers.filter {
            if case .shopCard = $0.payload { return true }
            return false
        }
        #expect(shopMarkers.count == 2)

        let bestAugMarker = rec.spatialMarkers.first {
            if case let .augmentCard(_, rank, _, _, _, _) = $0.payload { return rank == 1 }
            return false
        }
        #expect(bestAugMarker != nil)
        #expect(abs((bestAugMarker?.normX ?? 0) - 0.70) < 0.01)

        // [F] and [D] button overlays are completely removed: only shop & augment markers exist
        #expect(rec.spatialMarkers.count == 4)
        for marker in rec.spatialMarkers {
            switch marker.payload {
            case .shopCard, .augmentCard:
                break
            }
        }
    }

    @Test("2560x1440 Real 16:9 TFT Shop & Augment boxes align with Riot UMG slot coordinates")
    func testReal2560x1440TFTAlignment() {
        let winW = 2560.0
        let winH = 1440.0
        let scale = 1440.0 / 1080.0 // 1.333333

        // Real TFT Slot 0: short left-aligned champion name "Zac" at x=500/1920 (0.2604), yTop=1046/1080 (0.9685)
        // True Slot 0 center in 2560x1440 is 575 * 1.3333 = 766.7, width ~256, height ~197
        let slot0 = TFTSpatialLayout.shopCardBox(normX: 500.0 / 1920.0, normYTop: 1046.0 / 1080.0, winW: winW, winH: winH)
        #expect(abs(slot0.frameCenterX - 575.0 * scale) <= 8.0)
        #expect(slot0.frameWidth >= 240.0 && slot0.frameWidth <= 270.0)
        #expect(slot0.frameHeight >= 180.0 && slot0.frameHeight <= 215.0)

        // Real TFT Augment 0: title at x=552/1920 (0.2875), yTop=555/1080 (0.5139)
        // True Augment 0 top edge is ~290 * 1.3333 = 386.7, so badgeY must sit above 380 (never inside the icon at y=593!)
        let aug0 = TFTSpatialLayout.augmentCardBox(normX: 552.0 / 1920.0, normYTop: 555.0 / 1080.0, winW: winW, winH: winH)
        #expect(abs(aug0.frameCenterX - 552.0 * scale) <= 10.0)
        #expect(aug0.frameWidth >= 400.0)
        #expect(aug0.frameHeight >= 600.0)
        #expect(aug0.badgeY <= 375.0)
    }

    @Test("v3 HUDGeometryResolver locks onto shifted shop grid and GameTelemetry semantic equality ignores updatedAt")
    func testHUDGeometryResolverAndSemanticTelemetry() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let engine = CoachEngine(db: db)

        // Simulate a shifted UE5 shop grid (+36px right in 2K, tighter stride 0.098 instead of 0.1041)
        let obs: [TFTDomain.RecognizedTextObservation] = [
            .init(text: "4-2", normX: 0.50, normYTop: 0.03),
            .init(text: "Lv. 8", normX: 0.17, normYTop: 0.82),
            .init(text: "Ahri", normX: 0.390, normYTop: 0.960, width: 0.034, height: 0.016),
            .init(text: "Leona", normX: 0.592, normYTop: 0.960, width: 0.046, height: 0.016)
        ]

        let tel = engine.parseObservations(obs, sourceName: "UE5SafeZoneTest")
        #expect(tel.locatedShopSlots.count == 2)

        let profile = HUDGeometryResolver.refine(
            profile: .unrealDefault(winW: 2560, winH: 1440, uiScale: 1.0),
            telemetry: tel,
            winW: 2560,
            winH: 1440
        )
        #expect(profile.lockedShopBounds != nil)
        #expect(abs((profile.lockedShopBounds?.slotStrideNormX ?? 0) - 0.098) < 0.005)

        var telCopy = tel
        telCopy.updatedAt = Date().addingTimeInterval(60)
        #expect(tel.isSemanticallyEqual(to: telCopy) == true)

        telCopy.gold = 48
        #expect(tel.isSemanticallyEqual(to: telCopy) == false)
    }

    @Test("v2 ShopOddsAndMath & FlexLineFinder compute exact level odds, rolldown % and item-matched comps")
    func testShopOddsAndFlexLineFinder() throws {
        let db = try MetaDatabase.loadBestAvailable()
        for lv in 2...11 {
            let odds = ShopOddsAndMath.odds(forLevel: lv)
            #expect(odds.probabilities.reduce(0, +) == 100)
        }

        let ahri = db.unitsByNameVI["Ahri"]!
        let est = ShopOddsAndMath.estimateRolldown(level: 8, gold: 44, reserveFloor: 0, targetUnit: ahri, db: db)!
        #expect(est.rollsCount == 22)
        #expect(est.hitOneProbPercent >= est.hitTwoStarProbPercent)
        #expect(est.hitOneProbPercent > 20 && est.hitOneProbPercent <= 99)

        let tearMatches = FlexLineFinder.rankComps(
            componentsVI: ["Nước Mắt Nữ Thần", "Nước Mắt Nữ Thần", "Gậy Quá Khổ"],
            augments: [],
            shopUnits: [ahri],
            db: db,
            limit: 5
        )
        #expect(!tearMatches.isEmpty)
        #expect(tearMatches.first!.matchScore >= 50)
        #expect(!tearMatches.first!.craftableBiSItemsVI.isEmpty)
    }

    @Test("v2 PostGameAnalyzer parses TFTEoGStats.json and generates coaching insights")
    func testPostGameAnalyzerParsesEoGJSON() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let lilbear = PlaybookStore.defaultSeedPlaybooks(snapshot: db.snapshot)[0]
        let sampleJSON = """
        {
          "gameId": 99887766,
          "isRanked": true,
          "statsBlock": {
            "gameLengthSeconds": 1920.0,
            "players": [
              {
                "ffaStanding": 2,
                "riotIdGameName": "TestPlayer",
                "riotIdTagLine": "VN2",
                "boardPieces": [
                  { "championName": "DA_KSante19", "itemNames": ["a", "b"], "price": 3, "starLevel": 2 },
                  { "championName": "DA_Ahri19", "itemNames": ["c", "d", "e"], "price": 4, "starLevel": 1 }
                ]
              },
              {
                "ffaStanding": 6,
                "riotIdGameName": "Other",
                "riotIdTagLine": "VN2",
                "boardPieces": []
              }
            ]
          }
        }
        """.data(using: .utf8)!

        let timeline = [
            MatchRoundSample(stageLabel: "3-5", hp: 48, level: 7, gold: 32),
            MatchRoundSample(stageLabel: "4-2", hp: 42, level: 8, gold: 18)
        ]

        let report = PostGameAnalyzer.parseEoGFile(
            data: sampleJSON,
            preferredRiotName: "TestPlayer",
            activePlaybook: lilbear,
            timeline: timeline,
            db: db
        )
        #expect(report != nil)
        #expect(report?.placement == 2)
        #expect(report?.grade == "S")
        #expect(report?.boardUnits.count == 2)
        #expect(report?.coachInsightsVI.contains(where: { $0.contains("1★") }) == true)
    }

    @Test("v2 ShopGridPixelDetector finds 5 periodic shop cards with dark gutters on shifted HUD")
    func testShopGridPixelDetectorFindsPeriodicCards() throws {
        let w = 1280
        let h = 720
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            Issue.record("Failed to allocate CGContext")
            return
        }

        // Dark arena & shop frame background
        ctx.setFillColor(CGColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        // CoreGraphics origin is bottom-left; shop cards sit at y = 8..108 (top-down y = 612..712)
        // Draw 5 shifted cards starting at x = 350 with stride = 128, width = 120 (8px dark gutter)
        for i in 0..<5 {
            let x = 350 + i * 128
            ctx.setFillColor(CGColor(red: 0.28, green: 0.36, blue: 0.50, alpha: 1.0))
            ctx.fill(CGRect(x: x, y: 8, width: 120, height: 100))
        }

        guard let cgImage = ctx.makeImage() else {
            Issue.record("Failed to make CGImage")
            return
        }

        let bounds = ShopGridPixelDetector.detectShopGrid(in: cgImage)
        #expect(bounds != nil)
        // Expected first center = (350 + 60) / 1280 = 0.3203, expected stride = 128 / 1280 = 0.100
        #expect(abs((bounds?.firstSlotCenterNormX ?? 0) - 0.3203) < 0.025)
        #expect(abs((bounds?.slotStrideNormX ?? 0) - 0.100) < 0.015)
    }

    @Test("v2 CloudLicenseClient validates TFTP key format and persists LicenseStatus")
    func testCloudLicenseKeyValidationAndPersistence() throws {
        #expect(CloudLicenseClient.isValidKeyFormat("TFTP-AB23-CD45-EF67-GH89") == true)
        #expect(CloudLicenseClient.isValidKeyFormat("tftp-ab23-cd45-ef67-gh89") == true)
        #expect(CloudLicenseClient.isValidKeyFormat("INVALID-KEY") == false)
        #expect(CloudLicenseClient.isValidKeyFormat("TFTP-0000-1111-2222-3333") == false) // 0/1 excluded from alphabet

        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("test_lic_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let status = LicenseStatus(
            licenseKey: "TFTP-ABCD-EFGH-JKLM-NPQR",
            planId: "pro_season",
            planName: "Pro Trọn Mùa (Set 19)",
            isValid: true,
            expiresAt: "2030-01-01T00:00:00Z",
            maxDevices: 2,
            activeDevices: 1,
            serverURL: "http://127.0.0.1:4310"
        )
        try CloudLicenseClient.save(status, to: tempURL)
        let loaded = CloudLicenseClient.loadSaved(from: tempURL)
        #expect(loaded?.licenseKey == status.licenseKey)
        #expect(loaded?.planId == "pro_season")
        #expect(!CloudLicenseClient.anonymizedHardwareId().isEmpty)
    }

    // MARK: - v3 Performance & 5 Pro Tactical Algorithms Tests

    @Test("v3 O(1) & trigram MetaDatabase matching preserves accuracy on exact and typo OCR strings")
    func testMetaDatabaseFastLookupAndTypoTolerance() throws {
        let db = try MetaDatabase.loadBestAvailable()
        #expect(db.matchShopUnit(from: "Ahri")?.nameVI == "Ahri")
        #expect(db.matchShopUnit(from: "Leonna")?.nameVI == "Leona") // 1-char OCR insertion typo
        #expect(db.matchAugment(from: "Cây Tộc/Hệ")?.apiName == "DA_TheTraitTree")
        #expect(db.matchAugment(from: "Cay Toc He")?.apiName == "DA_TheTraitTree")
    }

    @Test("v3 Adaptive Vision skips unchanged frames and switches to Shop ROI on shop changes")
    func testAdaptiveVisionFingerprintSkipAndShopROI() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let service = ScreenVisionService(engine: CoachEngine(db: db))

        func renderTestFrame(shopBrightness: CGFloat) -> CGImage? {
            let w = 640
            let h = 360
            let cs = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: nil,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            ctx.setFillColor(CGColor(red: 0.08, green: 0.10, blue: 0.16, alpha: 1.0))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            // Shop strip at bottom (CoreGraphics y=0..60)
            ctx.setFillColor(CGColor(red: shopBrightness, green: shopBrightness, blue: shopBrightness, alpha: 1.0))
            ctx.fill(CGRect(x: 160, y: 6, width: 340, height: 52))
            return ctx.makeImage()
        }

        let img1 = renderTestFrame(shopBrightness: 0.22)!
        let img2 = renderTestFrame(shopBrightness: 0.22)!
        let img3 = renderTestFrame(shopBrightness: 0.78)!

        let r1 = try service.recognizeHUDAdaptive(from: img1, sourceName: "S1", state: VisionScanState())
        #expect(r1.skippedOCR == false)

        let r2 = try service.recognizeHUDAdaptive(from: img2, sourceName: "S2", state: r1.updatedState)
        #expect(r2.skippedOCR == true)
        #expect(r2.didShopChange == false)

        let r3 = try service.recognizeHUDAdaptive(from: img3, sourceName: "S3", state: r2.updatedState)
        #expect(r3.skippedOCR == false)
        #expect(r3.didShopChange == true)
    }

    @Test("v3 FlexLineFinder Key #1 enforces disjoint component pairing and recommends Carousel component")
    func testDisjointItemSlamAndCarouselPriority() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let ahri = db.unitsByNameVI["Ahri"]!
        // 3 distinct components can build at most 1 completed item without double counting!
        let matches = FlexLineFinder.rankComps(
            componentsVI: ["Kiếm B.F.", "Gậy Quá Khổ", "Nước Mắt Nữ Thần"],
            augments: [],
            shopUnits: [ahri],
            db: db,
            limit: 4
        )
        #expect(!matches.isEmpty)
        let top = matches[0]
        #expect(top.craftableBiSItemsVI.count <= 1)
        #expect(top.recommendedSlamNowVI.count <= 1)
        #expect(top.leftoverComponentsVI.count >= 1)
        #expect(top.carouselPriorityVI != nil)
    }

    @Test("v3 ShopOddsAndMath Key #2 models exact Hypergeometric bag depletion & [F] vs [D]")
    func testHypergeometricBagDepletionAndFvsD() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let ahri = db.unitsByNameVI["Ahri"]! // 4-cost (pool = 10)

        // When 2 held + 8 contested out => 0 left in bag!
        let exhausted = ShopOddsAndMath.estimateRolldown(
            level: 8,
            gold: 50,
            reserveFloor: 0,
            targetUnit: ahri,
            db: db,
            ownedCopies: 2,
            contestedCopiesOut: 8
        )!
        #expect(exhausted.remainingPoolCopies == 0)
        #expect(exhausted.hitOneProbPercent == 0)
        #expect(exhausted.hitTwoStarProbPercent == 0)

        // Healthy bag compares level-up EV & computes expectedGoldToHit
        let healthy = ShopOddsAndMath.estimateRolldown(
            level: 7,
            gold: 64,
            reserveFloor: 0,
            targetUnit: ahri,
            db: db,
            ownedCopies: 1,
            contestedCopiesOut: 0,
            xpGoldToNextLevel: 24
        )!
        #expect(healthy.remainingPoolCopies == 9)
        #expect(healthy.expectedGoldToHit != nil)
        #expect(healthy.levelVsRollAdviceVI != nil)
    }

    @Test("v3 EconomyProjector Key #3 detects interest bracket loss and Stage 4-2 broke warning")
    func testEconomyProjectorInterestLeakAndBrokeWarning() {
        let breakInterest = EconomyProjector.projectToNextSpike(
            stage: StageCode(major: 3, minor: 3),
            level: 6,
            gold: 30,
            playstyle: .fast8
        )
        #expect(breakInterest != nil)
        #expect((breakInterest?.interestLostIfPressFNow ?? 0) >= 1)

        let broke = EconomyProjector.projectToNextSpike(
            stage: StageCode(major: 3, minor: 5),
            level: 6,
            gold: 20,
            playstyle: .fast8
        )
        #expect(broke?.isBrokeWarning == true)
    }

    @Test("v3 CoachEngine Key #4 flags late/low-HP pure Econ augments as Lethal Traps")
    func testContextualAugmentTrapDetector() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let engine = CoachEngine(db: db)
        let pureEcon = db.snapshot.augments.first(where: {
            $0.tags.contains("econ") && !$0.tags.contains("combat") && !$0.tags.contains("items") && $0.nameVI.count >= 6
        })!
        let combatAug = db.snapshot.augments.first(where: {
            !$0.tags.contains("econ") && ($0.tier == "S" || $0.tier == "A") && $0.nameVI.count >= 6
        })!

        let obs: [TFTDomain.RecognizedTextObservation] = [
            .init(text: "4-2", normX: 0.50, normYTop: 0.04),
            .init(text: "28", normX: 0.92, normYTop: 0.30),
            .init(text: "Lv. 8", normX: 0.16, normYTop: 0.80),
            .init(text: pureEcon.nameVI, normX: 0.30, normYTop: 0.45),
            .init(text: combatAug.nameVI, normX: 0.70, normYTop: 0.45)
        ]
        let tel = engine.parseObservations(obs, sourceName: "TrapTest")
        let fast8PB = PlaybookStore.defaultSeedPlaybooks(snapshot: db.snapshot)[0]
        let rec = engine.evaluate(telemetry: tel, playbook: fast8PB)

        let trapAdvice = rec.augmentAdvices.first { $0.record.apiName == pureEcon.apiName }
        let combatAdvice = rec.augmentAdvices.first { $0.record.apiName == combatAug.apiName }
        #expect(trapAdvice?.isTrap == true)
        #expect(combatAdvice?.isTrap == false)
        #expect((trapAdvice?.estimatedDelta ?? 0) > (combatAdvice?.estimatedDelta ?? 0))
    }

    @Test("v3 PostGameAnalyzer Key #5 preserves itemsVI, computes 5-axis GPI, and enforces 3/day Pro trial quota")
    func testPostGameGPIAndDailyProTrialQuota() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let pb = PlaybookStore.defaultSeedPlaybooks(snapshot: db.snapshot)[0]
        let itemApi = db.snapshot.items.first(where: { !$0.apiName.lowercased().contains("radiant") })?.apiName ?? "DA_JeweledGauntlet"

        let json = """
        {
          "gameId": 77112233,
          "isRanked": true,
          "statsBlock": {
            "gameLengthSeconds": 1860.0,
            "players": [
              {
                "ffaStanding": 5,
                "riotIdGameName": "GPITester",
                "riotIdTagLine": "VN2",
                "boardPieces": [
                  { "championName": "DA_Ahri19", "itemNames": ["\(itemApi)", "\(itemApi)"], "price": 4, "starLevel": 1 }
                ]
              }
            ]
          }
        }
        """.data(using: .utf8)!

        let timeline = [
            MatchRoundSample(stageLabel: "3-2", hp: 50, level: 6, gold: 29),
            MatchRoundSample(stageLabel: "4-2", hp: 40, level: 8, gold: 18)
        ]
        let report = PostGameAnalyzer.parseEoGFile(data: json, preferredRiotName: "GPITester", activePlaybook: pb, timeline: timeline, db: db)!
        #expect(report.boardUnits[0].itemsVI.count == 2)
        #expect(report.gpi != nil)
        #expect((report.gpi?.overall ?? 0) > 0 && (report.gpi?.overall ?? 0) <= 100)
        #expect(report.coachInsightsVI.contains(where: { $0.contains("Rò rỉ lãi kép") }))

        // Daily Free Pro Trial Quota (3 sessions/day)
        let quotaURL = FileManager.default.temporaryDirectory.appendingPathComponent("test_quota_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: quotaURL) }

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let s1 = ProTrialQuotaStore.startFreeMatchSession(at: quotaURL, now: t0)
        #expect(s1?.sessionsUsed == 1)
        // Within 40-min window does not burn extra session
        let s1Again = ProTrialQuotaStore.startFreeMatchSession(at: quotaURL, now: t0.addingTimeInterval(600))
        #expect(s1Again?.sessionsUsed == 1)

        let s2 = ProTrialQuotaStore.startFreeMatchSession(at: quotaURL, now: t0.addingTimeInterval(3000))
        #expect(s2?.sessionsUsed == 2)
        let s3 = ProTrialQuotaStore.startFreeMatchSession(at: quotaURL, now: t0.addingTimeInterval(6000))
        #expect(s3?.sessionsUsed == 3)
        let s4Blocked = ProTrialQuotaStore.startFreeMatchSession(at: quotaURL, now: t0.addingTimeInterval(9000))
        #expect(s4Blocked == nil)
    }
}
