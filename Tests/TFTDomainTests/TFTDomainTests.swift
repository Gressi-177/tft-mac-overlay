import Testing
import Foundation
import CoreGraphics
import CoreVideo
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
        // Shop highlight still feeds HUD MUA badges, while spatialMarkers are strictly Augment-only
        #expect(rec.highlightedShopUnits.contains(where: { $0.nameVI == "Zac" }))
        let shopMarkers = rec.spatialMarkers.filter {
            if case .shopCard = $0.payload { return true }
            return false
        }
        #expect(shopMarkers.count == 0)

        let bestAugMarker = rec.spatialMarkers.first {
            if case let .augmentCard(_, rank, _, _, _, _) = $0.payload { return rank == 1 }
            return false
        }
        #expect(bestAugMarker != nil)
        #expect(abs((bestAugMarker?.normX ?? 0) - 0.70) < 0.01)

        // Only 2 Augment spatial markers exist (no shop boxes and no [F]/[D] overlays)
        #expect(rec.spatialMarkers.count == 2)
        for marker in rec.spatialMarkers {
            switch marker.payload {
            case .augmentCard:
                break
            case .shopCard:
                Issue.record("Unexpected shopCard spatial marker in Augment-only AR mode")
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

    @Test("v4 TFTLocalDatabase SQLite WAL persists snapshot, curated playbooks, legacy JSON migration, and SQL match KPIs")
    func testLocalSQLiteDatabaseAndMigration() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("tft_sqlite_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let baseDb = try MetaDatabase.loadBestAvailable()
        #expect(baseDb.curatedPlaybooks.count >= 7)

        // Pre-seed legacy JSON files in tempDir to verify seamless one-time SQLite migration
        let customPB = UserPlaybook(
            id: "custom-legacy-pb",
            title: "Custom Legacy Board",
            playstyle: .flex,
            stages: [CompStepPlan(targetLevel: 8, title: "Cấp 8", stageHint: "4-2", levelAction: "Lên Cấp 8", rollAction: "Roll", unitApis: ["DA_19_Ahri"])]
        )
        let isoEnc = JSONEncoder()
        isoEnc.dateEncodingStrategy = .iso8601
        try JSONEncoder().encode([customPB]).write(to: tempDir.appendingPathComponent("user_playbooks_v5.json"))

        let gpi1 = PostGameGPIScores(overall: 88, economy: 90, tempo: 84, itemization: 92, upgrade: 86, survivability: 88)
        let gpi2 = PostGameGPIScores(overall: 64, economy: 60, tempo: 66, itemization: 70, upgrade: 62, survivability: 62)
        let reports = [
            PostGameReport(id: "g1", playedAt: Date(), isRanked: true, durationMinutes: 34, placement: 1, playerName: "P1", playbookTitle: "Smeech", grade: "S", boardUnits: [], roundTimeline: [], coachInsightsVI: [], gpi: gpi1),
            PostGameReport(id: "g2", playedAt: Date().addingTimeInterval(-2000), isRanked: true, durationMinutes: 30, placement: 5, playerName: "P1", playbookTitle: "Ahri", grade: "B", boardUnits: [], roundTimeline: [], coachInsightsVI: [], gpi: gpi2)
        ]
        try isoEnc.encode(reports).write(to: tempDir.appendingPathComponent("match_history_v2.json"))

        let lic = LicenseStatus(licenseKey: "TFTP-ABCD-EFGH-JKLM-NPQR", planId: "pro_season", planName: "Pro", isValid: true, expiresAt: "2030-01-01T00:00:00Z", maxDevices: 2, activeDevices: 1, serverURL: "http://127.0.0.1:4310")
        try isoEnc.encode(lic).write(to: tempDir.appendingPathComponent("license_v2.json"))

        let sqliteURL = tempDir.appendingPathComponent("tft_local.sqlite")
        let localDB = TFTLocalDatabase(url: sqliteURL, legacyDirectory: tempDir)

        // 1. Snapshot + WAL file verification
        let loadedSnap = localDB.loadSnapshot()
        #expect(loadedSnap != nil)
        #expect((loadedSnap?.units.count ?? 0) >= 80)
        #expect((loadedSnap?.comps.count ?? 0) >= 40)

        // 2. Curated + Migrated User Playbooks preserved & live sync never clobbers curated guides
        let curated = localDB.loadCuratedPlaybooks()
        #expect(curated.count >= 7)
        let userPBs = localDB.loadUserPlaybooks()
        #expect(userPBs.contains(where: { $0.id == "lilbear-jazz-set19" }))
        #expect(userPBs.contains(where: { $0.id == "custom-legacy-pb" }))

        try localDB.saveSnapshot(loadedSnap!)
        #expect(localDB.loadCuratedPlaybooks().count >= 7)
        #expect(localDB.loadUserPlaybooks().contains(where: { $0.id == "custom-legacy-pb" }))

        // 3. SQL Match History Analytics (placement 1 & 5 => avg=3.0, top4=50.0%, win=50.0%, gpi=76.0)
        let loadedReports = localDB.loadMatchHistory()
        #expect(loadedReports.count == 2)
        let summary = localDB.matchAnalyticsSummary()
        #expect(summary.totalGames == 2)
        #expect(abs(summary.avgPlacement - 3.0) < 0.01)
        #expect(abs(summary.top4Rate - 50.0) < 0.1)
        #expect(abs(summary.winRate - 50.0) < 0.1)
        #expect(abs(summary.avgGPI - 76.0) < 0.1)

        // 4. Migrated license KV store + HUD calibration CRUD
        let migratedLic = localDB.loadCodableValue(LicenseStatus.self, forKey: "license_status")
        #expect(migratedLic?.licenseKey == lic.licenseKey)

        let prof = HUDCalibrationProfile.unrealDefault(winW: 2560, winH: 1440, uiScale: 1.0)
        try localDB.saveHUDCalibration(prof, isOTA: false)
        #expect(localDB.loadHUDCalibrations()[prof.resolutionKey]?.resolutionKey == prof.resolutionKey)
    }

    @Test("v3.4 CVPixelBuffer direct BGRA fingerprint, 16:10 OCR-anchored shop box & combat grid guard")
    func testV34ZeroBlitFingerprintAndSpatialAnchors() throws {
        // 1. Direct BGRA CVPixelBuffer fingerprint (< 0.1ms CPU, zero Metal blit)
        func makeBGRAPixelBuffer(width: Int, height: Int, shopLuma: UInt8) -> CVPixelBuffer {
            var pbOut: CVPixelBuffer?
            let status = CVPixelBufferCreate(
                kCFAllocatorDefault,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                nil,
                &pbOut
            )
            precondition(status == kCVReturnSuccess && pbOut != nil)
            let pb = pbOut!
            CVPixelBufferLockBaseAddress(pb, [])
            defer { CVPixelBufferUnlockBaseAddress(pb, []) }
            let bpr = CVPixelBufferGetBytesPerRow(pb)
            let ptr = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
            for y in 0..<height {
                let row = y * bpr
                let isShopRow = y >= Int(Double(height) * 0.84)
                for x in 0..<width {
                    let val: UInt8 = (isShopRow && x >= width / 5 && x <= (width * 4) / 5) ? shopLuma : 22
                    let px = row + x * 4
                    ptr[px] = val
                    ptr[px + 1] = val
                    ptr[px + 2] = val
                    ptr[px + 3] = 255
                }
            }
            return pb
        }

        let pbA = makeBGRAPixelBuffer(width: 640, height: 360, shopLuma: 40)
        let pbB = makeBGRAPixelBuffer(width: 640, height: 360, shopLuma: 190)
        let fpA = ShopGridPixelDetector.computeFingerprint(in: pbA, topTrimRatio: 0.0)!
        let fpB = ShopGridPixelDetector.computeFingerprint(in: pbB, topTrimRatio: 0.0)!
        #expect(fpA.shopBuckets.count == 45)
        #expect(fpA.centerBuckets.count == 16)
        #expect(fpA.topBuckets.count == 8)
        #expect(HUDFrameFingerprint.meanAbsDiff(fpA.shopBuckets, fpB.shopBuckets) > 40.0)
        #expect(HUDFrameFingerprint.meanAbsDiff(fpA.centerBuckets, fpB.centerBuckets) < 1.0)

        // 2. Letterboxed 16:10 (2560x1600): shopCardBox anchors vertically to OCR normYTop instead of dropping into bottom bezel
        let box16_10 = TFTSpatialLayout.shopCardBox(
            normX: 0.2604,
            normYTop: 1450.0 / 1600.0,
            winW: 2560.0,
            winH: 1600.0
        )
        let bottomEdge = box16_10.frameCenterY + box16_10.frameHeight * 0.5
        #expect(bottomEdge >= 1470.0 && bottomEdge <= 1515.0)

        // 3. Empty-shop combat protection: HUDGeometryResolver.refine refuses pixel-only lock without matched shop units
        let fakePixelBounds = DetectedShopGridBounds(
            firstSlotCenterNormX: 0.30,
            slotStrideNormX: 0.104,
            cardWidthNorm: 0.098,
            cardTopNormY: 0.85,
            cardBottomNormY: 0.99,
            confidence: 0.82
        )
        let combatTelemetry = GameTelemetry(
            sourceName: "Combat",
            stage: StageCode(major: 4, minor: 2),
            shopUnits: [],
            locatedShopSlots: [],
            detectedShopBounds: fakePixelBounds
        )
        let refined = HUDGeometryResolver.refine(
            profile: .unrealDefault(winW: 2560, winH: 1440, uiScale: 1.0),
            telemetry: combatTelemetry,
            winW: 2560,
            winH: 1440
        )
        #expect(refined.lockedShopBounds == nil)
    }

    @Test("v4.0 Deep Links, Quick Search + KnowledgeBase, Dynamic Riot Lobby Pool & 8-Player EoG Forensics")
    func testV40CompetitorUpgradesEndToEnd() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let playbooks = PlaybookStore.defaultSeedPlaybooks(snapshot: db.snapshot)

        // 1. Set19KnowledgeBase & Unit ItemDeltas hydration
        let kb = Set19KnowledgeBase.shared
        #expect(kb.cashoutTables.count >= 6)
        #expect(kb.encounters.count >= 20)
        if let jhin = db.unitsByApi["DA_Jhin19"] {
            #expect(!jhin.itemDeltas.isEmpty)
        }

        // 2. QuickSearchEngine finds Cashouts, Units (with Deltas/Unlocks), Ornn Artifacts, and Comps diacritic-insensitively
        let timHits = QuickSearchEngine.search(query: "tim", db: db, playbooks: playbooks)
        #expect(timHits.contains(where: { $0.category == .cashout && $0.title.contains("Heartsteel") }))

        let baronHits = QuickSearchEngine.search(query: "baron", db: db, playbooks: playbooks)
        #expect(!baronHits.isEmpty)

        // 3. DeepLinkCodec round-trip for Pin & Web Builder Import payload
        if let pinUrl = URL(string: "tftoverlay://pin?comp=430001"),
           case .pinComp(let cid) = DeepLinkCodec.parse(pinUrl, snapshot: db.snapshot) {
            #expect(cid == "430001")
        } else {
            Issue.record("Failed to parse tftoverlay://pin URL")
        }

        if let samplePB = playbooks.first,
           let encodedUrl = DeepLinkCodec.encodePlaybookURL(samplePB),
           case .importPlaybook(let decodedPB) = DeepLinkCodec.parse(encodedUrl, snapshot: db.snapshot) {
            #expect(decodedPB.title == samplePB.title)
            #expect(!decodedPB.stages.isEmpty)
        } else {
            Issue.record("Failed round-trip DeepLinkCodec.encodePlaybookURL")
        }

        // 4. PlacedUnit 4x7 mirror symmetry
        let u0 = PlacedUnit(unitApi: "DA_Jhin19", row: 3, col: 0)
        #expect(u0.mirrored().col == 6)
        #expect(u0.mirrored().mirrored().col == 0)

        // 5. Dynamic Riot Matchmaking Exclusion Pool
        var lobby = OpponentScoutEntry.defaultLobby() // 7 opponents -> 8 alive
        lobby[0].lastFoughtRoundOrder = 1
        lobby[1].lastFoughtRoundOrder = 2
        lobby[2].lastFoughtRoundOrder = 3
        lobby[3].lastFoughtRoundOrder = 4
        let next8 = OpponentScoutEntry.nextLikelyOpponentIds(from: lobby)
        #expect(next8 == Set([5, 6, 7])) // excludes last 4 fought

        // Eliminate 2 opponents -> 5 opponents (6 lobby alive -> excludes last 2 fought -> 3 eligible)
        lobby[5].isEliminated = true
        lobby[6].isEliminated = true
        let next6 = OpponentScoutEntry.nextLikelyOpponentIds(from: lobby)
        #expect(next6 == Set([1, 2, 5]))

        // 6. Full 8-Player TFTEoGStats Forensics + Contested Carry Detection + 20-Game Personal Profile
        let eogDict: [String: Any] = [
            "gameId": 990042,
            "isRanked": true,
            "statsBlock": [
                "gameLengthSeconds": 1920.0,
                "players": (1...8).map { rank -> [String: Any] in
                    let isMe = (rank == 6)
                    let isContester = (rank == 1 || rank == 3)
                    return [
                        "ffaStanding": rank,
                        "riotIdGameName": isMe ? "TestMacPlayer" : "Opponent\(rank)",
                        "riotIdTagLine": "VN",
                        "boardPieces": [
                            [
                                "championName": isContester || isMe ? "DA_Jhin19" : "DA_Rell19",
                                "itemNames": isMe ? ["TFT_Item_InfinityEdge", "TFT_Item_LastWhisper"] : [],
                                "price": 4,
                                "starLevel": isContester ? 2 : 1
                            ]
                        ]
                    ]
                }
            ]
        ]
        let eogData = try JSONSerialization.data(withJSONObject: eogDict)
        let pbJhin = PlaybookStore.defaultSeedPlaybooks(snapshot: db.snapshot).first(where: { $0.title.contains("Jhin") }) ?? playbooks[0]
        let report = PostGameAnalyzer.parseEoGFile(
            data: eogData,
            preferredRiotName: "TestMacPlayer",
            activePlaybook: pbJhin,
            timeline: [],
            db: db
        )
        #expect(report != nil)
        #expect(report?.lobbyStandings.count == 8)
        #expect(report?.coachInsightsVI.contains(where: { $0.contains("Soi bể 8 nhà") && $0.contains("Jhin") }) == true)

        let profile = PostGameAnalyzer.personalProfile(from: [report!], limit: 20)
        #expect(profile.gamesCount == 1)
        #expect(profile.avgPlacement == 6.0)

        let fullProfile = PostGameAnalyzer.personalProfile(from: Array(repeating: report!, count: 25))
        #expect(fullProfile.gamesCount == 25)
        let capped20 = PostGameAnalyzer.personalProfile(from: Array(repeating: report!, count: 25), limit: 20)
        #expect(capped20.gamesCount == 20)
    }

    @Test("v5.0 LiveLobbyLogWatcher parses TFT.log self Riot ID, base64 region, 8-player lobby, and QuickSearch Name#TAG")
    func testLiveLobbyLogWatcherAndPlayerQuickSearch() throws {
        let settingsB64 = Data(#"{"default_region":"VN2","patchline":"live"}"#.utf8).base64EncodedString()
        let headerText = "LogInit: Command Line: -riotgamesapi-patchline-id=live -riotgamesapi-settings=\(settingsB64) -locale=vi_VN\n"

        let innerObj: [String: Any] = [
            "counter": 5,
            "phaseName": "CHAMPION_SELECT",
            "queueId": 1100,
            "gameId": 1663296856,
            "championSelectState": [
                "cells": [
                    "alliedTeam": [
                        ["cellId": 0, "puuid": "p0", "gameName": "Amodess", "tagLine": "DTV"],
                        ["cellId": 1, "puuid": "p1", "gameName": "Bà Bướm", "tagLine": "2008"],
                        ["cellId": 2, "puuid": "p2", "gameName": "SSC MeoM3o", "tagLine": "3636"],
                        ["cellId": 3, "puuid": "p3", "gameName": "dungdanhem", "tagLine": "3338"],
                        ["cellId": 4, "puuid": "p4", "gameName": "hoacotphong", "tagLine": "vn2"],
                        ["cellId": 5, "puuid": "p5", "gameName": "ChipBaby", "tagLine": "0501"],
                        ["cellId": 6, "puuid": "p6", "gameName": "ngoc anh ne", "tagLine": "0000"],
                        ["cellId": 7, "puuid": "p7", "gameName": "Khắc Việt", "tagLine": "7631"]
                    ]
                ]
            ]
        ]
        let innerData = try JSONSerialization.data(withJSONObject: innerObj)
        let innerStr = String(data: innerData, encoding: .utf8)!
        let outerObj: [String: Any] = [
            "payload": [
                "resource": "teambuilder/v1/tbdGameDtoV1/tft",
                "payload": innerStr
            ]
        ]
        let outerData = try JSONSerialization.data(withJSONObject: outerObj)
        let outerStr = String(data: outerData, encoding: .utf8)!

        let tailText = """
        [2026.12.06-06.25.37:807] RGIOPRiotGamesApiInternal: chat: Player display name update received: Amodess#DTV
        [2026.12.06-06.29.35:904] RGIOPRiotGamesApiInternal: riot-messaging-service: Got message '\(outerStr)'
        """

        let snap = LiveLobbyLogWatcher.parse(headerText: headerText, tailText: tailText)
        #expect(snap.region == "VN2")
        #expect(snap.selfRiotId == "Amodess#DTV")
        #expect(snap.gameId == "1663296856")
        #expect(snap.queueId == 1100)
        #expect(snap.opponents.count == 7)
        #expect(!snap.opponents.contains(where: { $0.riotId == "Amodess#DTV" }))
        #expect(snap.opponents.contains(where: { $0.riotId == "Bà Bướm#2008" }))
        #expect(snap.opponents.contains(where: { $0.riotId == "SSC MeoM3o#3636" }))

        // QuickSearch Command Palette recognizes Name#TAG lookups
        let db = try MetaDatabase.loadBestAvailable()
        let hits = QuickSearchEngine.search(query: "SSC MeoM3o#3636", category: .all, db: db, playbooks: [])
        #expect(hits.first?.playerLookupQuery == "SSC MeoM3o#3636")
        #expect(hits.first?.badge == "HỒ SƠ")
    }

    @Test("v5.2 Vision ignores 3D arena motion on non-augment stages & precomputed QuickSearch runs sub-millisecond")
    func testArenaMotionSkipAndPrecomputedQuickSearchPerformance() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let service = ScreenVisionService(engine: CoachEngine(db: db))

        func renderFrame(shopBrightness: CGFloat, centerBrightness: CGFloat) -> CGImage {
            let w = 640
            let h = 360
            let cs = CGColorSpaceCreateDeviceRGB()
            let ctx = CGContext(
                data: nil,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            // Static top stage bar background
            ctx.setFillColor(CGColor(red: 0.08, green: 0.10, blue: 0.16, alpha: 1.0))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            // Center 3D arena zone (CoreGraphics y = 120..240 covers yTop ~ 0.33..0.67)
            ctx.setFillColor(CGColor(red: centerBrightness, green: centerBrightness, blue: centerBrightness, alpha: 1.0))
            ctx.fill(CGRect(x: 110, y: 120, width: 420, height: 120))
            // Bottom Shop strip (CoreGraphics y = 6..58)
            ctx.setFillColor(CGColor(red: shopBrightness, green: shopBrightness, blue: shopBrightness, alpha: 1.0))
            ctx.fill(CGRect(x: 150, y: 6, width: 340, height: 52))
            return ctx.makeImage()!
        }

        let imgBase = renderFrame(shopBrightness: 0.22, centerBrightness: 0.15)
        let imgArenaMoved = renderFrame(shopBrightness: 0.22, centerBrightness: 0.85)
        let imgShopMoved = renderFrame(shopBrightness: 0.82, centerBrightness: 0.92)

        let r1 = try service.recognizeHUDAdaptive(from: imgBase, sourceName: "Base3-5", state: VisionScanState())
        var nonAugState = r1.updatedState
        var tel = nonAugState.lastTelemetry ?? GameTelemetry(sourceName: "Base3-5")
        tel.stage = StageCode(major: 3, minor: 5)
        nonAugState.lastTelemetry = tel

        // Stage 3-5 (non-augment): heavy center arena motion with identical shop & top must skip OCR (Path A)
        let r2 = try service.recognizeHUDAdaptive(from: imgArenaMoved, sourceName: "ArenaMove3-5", state: nonAugState)
        #expect(r2.skippedOCR == true)
        #expect(r2.didShopChange == false)

        // Stage 3-5: bottom shop changes simultaneously with arena motion -> fast Shop-only ROI (Path B)
        let r3 = try service.recognizeHUDAdaptive(from: imgShopMoved, sourceName: "ShopChange3-5", state: r2.updatedState)
        #expect(r3.skippedOCR == false)
        #expect(r3.didShopChange == true)

        // Precomputed QuickSearch runs 25 queries rapidly without per-row String.folding allocations
        let queries = ["jhin", "tim", "ornn", "baron", "cay toc he"]
        let playbooks = PlaybookStore.defaultSeedPlaybooks(snapshot: db.snapshot)
        _ = QuickSearchEngine.search(query: "jhin", category: .all, db: db, playbooks: playbooks)
        let clock = ContinuousClock()
        var lastCount = 0
        let elapsed = clock.measure {
            for _ in 0..<5 {
                for q in queries {
                    lastCount = QuickSearchEngine.search(query: q, category: .all, db: db, playbooks: playbooks).count
                }
            }
        }
        #expect(lastCount > 0)
        #if DEBUG
        let budget: Duration = .milliseconds(200)
        #else
        let budget: Duration = .milliseconds(40)
        #endif
        #expect(elapsed < budget)
        #expect(!QuickSearchEngine.search(query: "jhin", category: .all, db: db, playbooks: playbooks).isEmpty)
        #expect(QuickSearchEngine.search(query: "tim", category: .all, db: db, playbooks: playbooks).contains(where: { $0.category == .cashout }))
        #expect(QuickSearchEngine.search(query: "cay toc he", category: .augment, db: db, playbooks: playbooks).contains(where: { $0.id == "aug_DA_TheTraitTree" }))
    }

    @Test("v5.3 StageBuyPlan computes Kẹp splash, Để dành bench holds, temporary holders & 10-slot Smart Team Planner")
    func testStageBuyPlanKeepsSplashHoldsAndSmartPlanner() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let engine = CoachEngine(db: db)

        // 1. Curated Playbook (lilbear-jazz-set19 at Lv 4 / stageIndex 0)
        let curatedPB = db.curatedPlaybooks.first(where: { $0.id == "lilbear-jazz-set19" }) ?? PlaybookStore.defaultSeedPlaybooks(snapshot: db.snapshot)[0]
        let planCurated = engine.buildStageBuyPlan(playbook: curatedPB, stageIndex: 0, shopUnits: [])

        #expect(planCurated.temporaryBoardHolders["DA_Evelynn19"] == "→Smeech")
        #expect(planCurated.temporaryBoardHolders["DA_Gragas19"] == "Tạm")
        let kennenSplash = planCurated.splashUnits.first(where: { $0.unit.apiName == "DA_Kennen19" })
        #expect(kennenSplash?.badgeText == "+Lv5")
        let hasAltOpener = planCurated.splashUnits.contains(where: { $0.badgeText == "Khung phụ" })
        #expect(hasAltOpener)

        let hasZiggsHold = planCurated.holdUnits.contains(where: { $0.unit.apiName == "DA_Ziggs19" })
        #expect(hasZiggsHold)
        let smeechHold = planCurated.holdUnits.first(where: { $0.unit.apiName == "DA_Smeech19" })
        #expect(smeechHold != nil)
        #expect(smeechHold?.badgeText == "★Lv9" || smeechHold?.badgeText == "★Lv10")
        let hasKennenHold = planCurated.holdUnits.contains(where: { $0.unit.apiName == "DA_Kennen19" })
        #expect(!hasKennenHold)

        #expect(planCurated.smartPlannerUnitApis.count == 10)
        let smartCode = TeamCodeCodec.encode(unitApis: planCurated.smartPlannerUnitApis, snapshot: db.snapshot)
        let decodedSmart = TeamCodeCodec.decode(smartCode, snapshot: db.snapshot)
        #expect(decodedSmart?.units.count == 10)

        // 2. Standard MetaComp converted to UserPlaybook
        let metaComp = db.snapshot.comps[2]
        let metaPB = PlaybookStore.makePlaybook(from: metaComp)
        let planMetaBase = engine.buildStageBuyPlan(playbook: metaPB, stageIndex: 0, shopUnits: [])
        #expect(!planMetaBase.splashUnits.isEmpty)
        #expect(!planMetaBase.holdUnits.isEmpty)

        // Live shop priority sorts matched hold unit to the front
        let lastHoldUnit = planMetaBase.holdUnits.last!.unit
        let planMetaShop = engine.buildStageBuyPlan(playbook: metaPB, stageIndex: 0, shopUnits: [lastHoldUnit])
        #expect(planMetaShop.holdUnits.first?.unit.apiName == lastHoldUnit.apiName)
        #expect(planMetaShop.holdUnits.first?.isInLiveShop == true)
    }

    @Test("v5.4 TFTAcademy Hybrid Intelligence enriches 4-layer BIS, Stage-Split Augments, Max Cap & Spatial AR")
    func testTFTAcademyHybridEnrichmentAndSpatialAR() throws {
        let db = try MetaDatabase.loadBestAvailable()

        let unitsWithBIS = db.snapshot.units.filter { $0.curatedBIS != nil && !($0.curatedBIS?.isEmpty ?? true) }
        #expect(unitsWithBIS.count >= 80)

        let ahri = try #require(db.unitsByApi["DA_19_Ahri"])
        let ahriBIS = try #require(ahri.curatedBIS)
        #expect(ahriBIS.coreCraftablesVI.count == 3)
        #expect(ahriBIS.coreCraftablesVI.allSatisfy { !$0.contains("Ấn ") && !$0.contains("Ánh Sáng") })
        #expect(!ahriBIS.radiantsVI.isEmpty)
        #expect(!ahriBIS.artifactsVI.isEmpty)

        let augsWithStages = db.snapshot.augments.filter { !$0.stageTiers.isEmpty }
        #expect(augsWithStages.count >= 200)
        #expect(augsWithStages.contains(where: { $0.stageTiers["2-1"] != nil && $0.stageTiers["4-2"] != nil }))

        let enrichedComps = db.snapshot.comps.filter { $0.stageNotes != nil && !$0.augmentPriority.isEmpty && !$0.carouselPriorityApis.isEmpty }
        #expect(enrichedComps.count >= 45)
        #expect(db.snapshot.comps.contains(where: { $0.proTier == "X" && $0.patchTrend.isSituational }))
        #expect(db.snapshot.comps.contains(where: { !$0.maxCapSwaps.isEmpty }))

        let ahriComp = try #require(db.snapshot.comps.first(where: { $0.id == "430001" }))
        let ahriPB = PlaybookStore.makePlaybook(from: ahriComp)
        #expect(!ahriPB.recommendedAugmentApis.isEmpty)

        let recAugApi = try #require(ahriPB.recommendedAugmentApis.first)
        let recAug = try #require(db.snapshot.augments.first(where: { $0.apiName == recAugApi }))
        let engine = CoachEngine(db: db)
        let tel = GameTelemetry(
            sourceName: "AugTest",
            stage: StageCode(major: 2, minor: 1),
            playerHP: 96,
            level: 4,
            gold: 12,
            matchedAugments: [recAug],
            locatedAugments: [LocatedAugmentCard(augment: recAug, normX: 0.50, normYTop: 0.45)]
        )
        let advice = engine.evaluate(telemetry: tel, playbook: ahriPB)
        #expect(advice.augmentAdvices.first?.synergyNote == "★ Lõi chuẩn Thách Đấu cho bài này!")

        let quickAhri = QuickSearchEngine.search(query: "ahri", category: .unit, db: db, playbooks: [])
        let firstAhri = try #require(quickAhri.first(where: { $0.unitApi == "DA_19_Ahri" }))
        #expect(firstAhri.detailLines.contains(where: { $0.contains("Đồ đúc chuẩn") }))
        #expect(firstAhri.detailLines.contains(where: { $0.contains("Đập Ánh Sáng") }))
    }

    @Test("v5.5 Direct Set 19 Player Engine filters Set 18 pollution and enriches Set 19 comps & Team Planner codes")
    func testDirectSet19PlayerEngineAndLeaderboardParser() throws {
        let db = try MetaDatabase.loadBestAvailable()
        let statsPayload: [String: Any] = [
            "playerInfo": [
                "profileIconId": 7128,
                "name": "SSC Inusaki",
                "tag": "giang",
                "puuid": "mock-puuid-inusaki",
                "rankedLeague": ["GRANDMASTER I", 478],
                "setsRanks": [
                    ["set": 190, "ranked": [1796600000, "GRANDMASTER I", 478, 99], "played": true]
                ]
            ],
            "queueSeasonStats": [
                "1100": ["games": 99, "avgPlace": 3.35, "top4": 71, "win": 32]
            ],
            "matches": [
                [
                    "id": "VN2_S19_1",
                    "patch": 16240,
                    "queueId": 1100,
                    "lpDiff": 38,
                    "info": [
                        "level": 9,
                        "lastRound": 34,
                        "placement": 1,
                        "units": [
                            ["id": "DA_Jhin19", "tier": 2, "items2": ["DA_InfinityEdge", "DA_Component_RecurveBow"]],
                            ["id": "DA_Vladimir19", "tier": 2, "items2": ["DA_WarmogsArmor"]],
                            ["id": "DA_Thresh19", "tier": 2, "items2": []],
                            ["id": "DA_19_Ahri", "tier": 2, "items2": []]
                        ]
                    ]
                ],
                [
                    "id": "VN2_S18_OLD",
                    "patch": 16220,
                    "queueId": 1090,
                    "info": [
                        "level": 8,
                        "lastRound": 29,
                        "placement": 8,
                        "units": [
                            ["id": "DA_18_Kennen", "tier": 2, "items2": []]
                        ]
                    ]
                ]
            ]
        ]
        let statsData = try JSONSerialization.data(withJSONObject: statsPayload)
        let prof = try LivePlayerCloudClient.parseDirectSet19Stats2Payload(
            jsonData: statsData,
            region: "VN2",
            defaultGameName: "SSC Inusaki",
            defaultTagLine: "giang",
            isPureSet19: true,
            db: db
        )

        #expect(prof.schemaVer == 4)
        #expect(prof.riotId == "SSC Inusaki#giang")
        #expect(prof.rankShortBadge == "ĐCT 478")
        #expect(prof.pastSetRanks?.first?.tier == "GRANDMASTER")
        #expect(prof.pastSetRanks?.first?.shortBadge == "ĐCT 478")
        #expect(prof.seasonStats.winRate == 32.3)
        #expect(prof.recentStats.winRate == 100.0)
        #expect(prof.matches.count == 1)
        #expect((prof.matches[0].boardGold ?? 0) > 0)
        #expect(prof.matches[0].stageLabel == "Stage 6-2")
        #expect(prof.matches[0].lpDiff == 38)
        #expect(prof.matches[0].units.first?.items.contains(where: { $0.nameVI == "Cung Gỗ" }) == true)
        #expect(prof.topUnits.allSatisfy { !$0.apiName.contains("18") })
        #expect(prof.gpi?.overall ?? 0 >= 40)

        let lbJson: [String: Any] = [
            "props": [
                "pageProps": [
                    "data": [
                        "thresholds": [500, 200],
                        "entries": [
                            [
                                "num": 0,
                                "playerName": "SSC Inusaki",
                                "tag": "giang",
                                "rank": ["GRANDMASTER I", 478],
                                "games": 99,
                                "top4": 71,
                                "won": 32,
                                "patchGames": 25,
                                "patchTop4": 20,
                                "patchWon": 9,
                                "mostPlayedUnits": ["da_smeech19", "da_19_ahri"]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let lbJsonStr = String(data: try JSONSerialization.data(withJSONObject: lbJson), encoding: .utf8)!
        let htmlData = Data("<html><script id=\"__NEXT_DATA__\" type=\"application/json\">\(lbJsonStr)</script></html>".utf8)
        let lb = try LivePlayerCloudClient.parseDirectLeaderboardNextData(htmlData: htmlData, region: "VN2", limit: 20, db: db)
        #expect(lb.schemaVer == 4)
        #expect(lb.thresholds == [500, 200])
        #expect(lb.entries.first?.riotId == "SSC Inusaki#giang")
        #expect(lb.entries.first?.patchWinRate == 36.0)
        #expect(lb.entries.first?.topUnits.first?.nameVI == "Smeech")
    }
}
