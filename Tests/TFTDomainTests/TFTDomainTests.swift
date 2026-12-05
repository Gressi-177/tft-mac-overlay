import Testing
import Foundation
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
            if case let .augmentCard(_, rank, _, _) = $0.payload { return rank == 1 }
            return false
        }
        #expect(bestAugMarker != nil)
        #expect(abs((bestAugMarker?.normX ?? 0) - 0.70) < 0.01)
    }
}
