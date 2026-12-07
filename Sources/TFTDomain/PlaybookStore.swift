import Foundation

public final class PlaybookStore: Sendable {
    public static var storageURL: URL {
        MetaDatabase.appSupportDirectory.appendingPathComponent("user_playbooks_v5.json")
    }

    public static func loadOrSeedDefault(snapshot: MetaSnapshot) -> [UserPlaybook] {
        let list = TFTLocalDatabase.shared.loadUserPlaybooks()
        if !list.isEmpty {
            return list
        }
        let seeded = defaultSeedPlaybooks(snapshot: snapshot)
        try? saveAll(seeded)
        return seeded
    }

    public static func saveAll(_ playbooks: [UserPlaybook]) throws {
        try TFTLocalDatabase.shared.saveUserPlaybooks(playbooks)
    }

    /// Converts any `MetaCompRecord` into an editable `UserPlaybook`, preferring multi-source curated Challenger guides when linked.
    public static func makePlaybook(from comp: MetaCompRecord) -> UserPlaybook {
        let curatedPool = TFTLocalDatabase.shared.loadCuratedPlaybooks()
        if let matchedCurated = curatedPool.first(where: { $0.linkedCompId == comp.id }) {
            var copy = matchedCurated
            copy.updatedAt = Date()
            if copy.proTier == nil { copy.proTier = comp.proTier }
            if copy.patchTrend == .stable && comp.patchTrend != .stable { copy.patchTrend = comp.patchTrend }
            if copy.augmentPriority.isEmpty { copy.augmentPriority = comp.augmentPriority }
            if copy.recommendedAugmentApis.isEmpty { copy.recommendedAugmentApis = comp.recommendedAugmentApis }
            if copy.carouselPriorityApis.isEmpty { copy.carouselPriorityApis = comp.carouselPriorityApis }
            if copy.maxCapSwaps.isEmpty { copy.maxCapSwaps = comp.maxCapSwaps }
            if copy.altBuilds.isEmpty { copy.altBuilds = comp.altBuilds }
            if copy.stageNotes == nil { copy.stageNotes = comp.stageNotes }
            return copy
        }
        let style: PlaystyleKind
        switch comp.style {
        case "Fast 9": style = .fast9
        case "Reroll Cấp 6": style = .reroll6
        case "Reroll Cấp 7": style = .reroll7
        default: style = .fast8
        }

        let carryText = comp.carries
            .map { "\($0.unitNameVI): \($0.itemsVI.joined(separator: ", "))" }
            .joined(separator: " • ")

        let stages: [CompStepPlan] = !comp.steps.isEmpty
            ? comp.steps
            : [
                CompStepPlan(
                    targetLevel: 4, title: "Cấp 4", stageHint: "2-1 → 2-4",
                    levelAction: "2-1 đẩy lên Cấp 4", rollAction: "🚫 CẤM ROLL • Tích 10v", rollTone: "hold",
                    unitApis: Array(comp.unitApis.prefix(4)),
                    checklist: ["Ghép đồ sớm cho tướng rẻ cầm hộ để giữ máu."]
                ),
                CompStepPlan(
                    targetLevel: 6, title: "Cấp 6", stageHint: "3-2 → 3-6",
                    levelAction: "3-2 lên Cấp 6", rollAction: "🚫 CẤM ROLL • Giữ ≥ 50v", rollTone: "hold",
                    unitApis: Array(comp.unitApis.prefix(6)),
                    checklist: ["Giữ đáy 50 vàng lấy lợi tức tối đa."]
                ),
                CompStepPlan(
                    targetLevel: 8, title: "Cấp 8+", stageHint: "4-2+",
                    levelAction: "4-2 lên Cấp 8", rollAction: "🔥 XẢ VÀNG ROLL tìm 2★!", rollTone: "allin",
                    unitApis: comp.unitApis,
                    checklist: ["Hoàn thiện các chủ lực lên 2★ và chuyển đồ sang chủ lực chính."]
                )
            ]

        return UserPlaybook(
            linkedCompId: comp.id,
            title: comp.title,
            authorTag: comp.proTier != nil
                ? "TFTAcademy Hạng \(comp.proTier!) · MetaTFT TB \(String(format: "%.2f", comp.avgPlacement))"
                : "MetaTFT Hạng \(comp.tier) (TB \(String(format: "%.2f", comp.avgPlacement)))",
            tier: comp.tier,
            playstyle: style,
            carries: comp.carries,
            carryItemsSummary: carryText,
            generalNote: comp.stageNotes?.generalVI
                ?? "Lối chơi \(comp.style) • Top 4: \(String(format: "%.1f%%", comp.top4Rate)) • Thắng: \(String(format: "%.1f%%", comp.winRate))",
            stages: stages,
            proTier: comp.proTier,
            patchTrend: comp.patchTrend,
            augmentPriority: comp.augmentPriority,
            recommendedAugmentApis: comp.recommendedAugmentApis,
            carouselPriorityApis: comp.carouselPriorityApis,
            maxCapSwaps: comp.maxCapSwaps,
            altBuilds: comp.altBuilds,
            stageNotes: comp.stageNotes
        )
    }

    /// Creates a multi-step `UserPlaybook` from a pasted Riot Team Planner code (`02...`).
    public static func makePlaybookFromTeamCode(
        title: String,
        teamCode: String,
        playstyle: PlaystyleKind,
        note: String,
        snapshot: MetaSnapshot
    ) -> UserPlaybook? {
        guard let decoded = TeamCodeCodec.decode(teamCode, snapshot: snapshot) else {
            return nil
        }
        let ordered = decoded.units.sorted { ($0.cost, $0.nameVI) < ($1.cost, $1.nameVI) }
        let apis = ordered.map(\.apiName)
        let db = MetaDatabase(snapshot: snapshot)

        let autoCarries: [CarryBuild] = ordered
            .filter { !$0.bestItemsVI.isEmpty }
            .sorted { ($0.cost, $0.pickRate) > ($1.cost, $1.pickRate) }
            .prefix(3)
            .map { CarryBuild(unitApi: $0.apiName, unitNameVI: $0.nameVI, itemsVI: Array($0.bestItemsVI.prefix(3))) }

        let b4 = Array(apis.prefix(4))
        let b6 = Array(apis.prefix(6))
        let b8 = Array(apis.prefix(8))

        let stages: [CompStepPlan] = [
            CompStepPlan(
                targetLevel: 4, title: "Cấp 4", stageHint: "2-1 → 2-4",
                levelAction: "2-1 đẩy lên Cấp 4", rollAction: "🚫 CẤM ROLL • Tích 10v", rollTone: "hold",
                unitApis: b4,
                positions: UserPlaybook.autoPositions(for: b4, db: db),
                checklist: ["Ra các tướng rẻ nhất của bài trước, ghép đồ cho tướng 1-2v cầm hộ giữ máu."]
            ),
            CompStepPlan(
                targetLevel: 6, title: "Cấp 6", stageHint: "3-2 → 3-6",
                levelAction: "3-2 bấm F lên Cấp 6",
                rollAction: playstyle == .reroll6 ? "♻️ Slow-roll trên 50v kiếm 3★" : "🚫 CẤM ROLL • Giữ ≥ 50v",
                rollTone: playstyle == .reroll6 ? "slow" : "hold",
                unitApis: b6,
                positions: UserPlaybook.autoPositions(for: b6, db: db),
                benchHoldApis: Array(apis.dropFirst(6).prefix(3)),
                checklist: ["Giữ mốc 50 vàng lấy lợi tức +5v mỗi vòng."]
            ),
            CompStepPlan(
                targetLevel: apis.count >= 9 ? 9 : 8,
                title: "Đội Hình Đích", stageHint: "Stage 4-2+",
                levelAction: "Lên Cấp \(apis.count >= 9 ? "8 → 9" : "8") xoay bài",
                rollAction: "🔥 XẢ VÀNG ROLL nâng chủ lực 2★!",
                rollTone: "allin",
                unitApis: apis,
                positions: UserPlaybook.autoPositions(for: apis, db: db),
                transitionInApis: Array(Set(apis).subtracting(b8)),
                checklist: [note.isEmpty ? "Hoàn thiện toàn bộ tướng lên 2★ và chuyển đồ cho chủ lực đắt tiền." : note]
            )
        ]

        return UserPlaybook(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Bài tủ: \(decoded.units.suffix(2).map(\.nameVI).joined(separator: " & "))"
                : title,
            authorTag: "Nhập từ Mã",
            playstyle: playstyle,
            carries: autoCarries,
            carryItemsSummary: autoCarries.map { "\($0.unitNameVI): \($0.itemsVI.joined(separator: ", "))" }.joined(separator: " • "),
            generalNote: note,
            stages: stages
        )
    }

    public static func defaultSeedPlaybooks(snapshot: MetaSnapshot) -> [UserPlaybook] {
        let bundled = TFTLocalDatabase.loadBundledCuratedPlaybooks()
        if !bundled.isEmpty {
            return bundled
        }

        let lilbearCarries: [CarryBuild] = [
            CarryBuild(unitApi: "DA_Smeech19", unitNameVI: "Smeech", itemsVI: ["Móng Vuốt Sterak", "Áo Choàng Bóng Tối", "Quyền Năng Khổng Lồ"]),
            CarryBuild(unitApi: "DA_Sona19", unitNameVI: "Sona", itemsVI: ["Bùa Xanh", "Mũ Thích Nghi", "Trượng Hư Vô"]),
            CarryBuild(unitApi: "DA_Rell19", unitNameVI: "Rell", itemsVI: ["Thú Tượng Thạch Giáp", "Giáp Máu Warmog", "Vương Miện Hoàng Gia"]),
            CarryBuild(unitApi: "DA_Rakan19", unitNameVI: "Rakan", itemsVI: ["Găng Đạo Tặc"])
        ]

        let earlyHolders: [ItemHolderAssignment] = [
            ItemHolderAssignment(holderApi: "DA_Evelynn19", forCarryNameVI: "Smeech", itemsVI: ["Móng Vuốt Sterak", "Áo Choàng Bóng Tối", "Quyền Năng Khổng Lồ"]),
            ItemHolderAssignment(holderApi: "DA_Lillia19", forCarryNameVI: "Rell", itemsVI: ["Thú Tượng Thạch Giáp", "Giáp Máu Warmog", "Vương Miện Hoàng Gia"]),
            ItemHolderAssignment(holderApi: "DA_Neeko19", forCarryNameVI: "Sona", itemsVI: ["Bùa Xanh", "Mũ Thích Nghi", "Trượng Hư Vô"])
        ]

        var list: [UserPlaybook] = [
            UserPlaybook(
                id: "lilbear-jazz-set19",
                title: "Top #1 TW Lilbear: Exodia Jazz & 7 Vàng",
                authorTag: "PRO Lilbear (TB 2.10 • 61.5% Win)",
                playstyle: .fast9,
                carries: lilbearCarries,
                carryItemsSummary: "Smeech: Sterak + Áo Choàng BT + Quyền Năng • Sona: Bùa Xanh + Mũ Thích Nghi + Trượng Hư Vô • Rell: Thú Tượng + Giáp Máu",
                generalNote: "Cầm tay chỉ việc 6 bước từ Cấp 4 đến Cấp 10.",
                stages: [
                    // STEP 1: LEVEL 4 (2-1 -> 2-4)
                    CompStepPlan(
                        targetLevel: 4,
                        title: "Cấp 4",
                        stageHint: "2-1 → 2-4",
                        levelAction: "2-1 bấm F lên Cấp 4",
                        rollAction: "🚫 CẤM ROLL • Tích mốc 10 vàng",
                        rollTone: "hold",
                        unitApis: ["DA_Lillia19", "DA_Gragas19", "DA_Evelynn19", "DA_Neeko19"],
                        positions: [
                            PlacedUnit(unitApi: "DA_Evelynn19", row: 0, col: 1),
                            PlacedUnit(unitApi: "DA_Lillia19", row: 0, col: 3),
                            PlacedUnit(unitApi: "DA_Gragas19", row: 0, col: 4),
                            PlacedUnit(unitApi: "DA_Neeko19", row: 3, col: 0)
                        ],
                        altOpeners: [
                            AltOpenerBoard(
                                label: "Sett + Ezreal",
                                unitApis: ["DA_Sett19", "DA_Kennen19", "DA_Ezreal19", "DA_Neeko19"],
                                positions: [
                                    PlacedUnit(unitApi: "DA_Sett19", row: 0, col: 2),
                                    PlacedUnit(unitApi: "DA_Kennen19", row: 0, col: 4),
                                    PlacedUnit(unitApi: "DA_Neeko19", row: 3, col: 0),
                                    PlacedUnit(unitApi: "DA_Ezreal19", row: 3, col: 1)
                                ]
                            ),
                            AltOpenerBoard(
                                label: "Zoe + Ashe",
                                unitApis: ["DA_Illaoi19", "DA_Renekton19", "DA_Zoe19", "DA_Ashe19"],
                                positions: [
                                    PlacedUnit(unitApi: "DA_Illaoi19", row: 0, col: 2),
                                    PlacedUnit(unitApi: "DA_Renekton19", row: 0, col: 4),
                                    PlacedUnit(unitApi: "DA_Zoe19", row: 3, col: 0),
                                    PlacedUnit(unitApi: "DA_Ashe19", row: 3, col: 1)
                                ]
                            )
                        ],
                        benchHoldApis: ["DA_Kennen19", "DA_Ziggs19"],
                        itemHolders: earlyHolders,
                        checklist: [
                            "Vòng 2-1 đặt 3 tướng K/DA (Lillia, Neeko, Gragas) vào sân ➔ Qua vòng 2-2 Evelynn tự hiện trong shop, mua ngay cho cầm đồ Smeech!",
                            "Đủ mảnh món nào trong bảng Đồ bên dưới là GHÉP LUÔN đè máu (đừng ngâm mảnh lẻ!).",
                            "Bấm xem biểu tượng hệ Collab ván này gồm tướng nào — thấy tướng rẻ có Collab nhớ mua kẹp tích mốc 20 lần."
                        ]
                    ),

                    // STEP 2: LEVEL 5 (2-5 -> 3-1)
                    CompStepPlan(
                        targetLevel: 5,
                        title: "Cấp 5",
                        stageHint: "2-5 → 3-1",
                        levelAction: "Sau chợ 2-4 bấm F lên Cấp 5",
                        rollAction: "🚫 CẤM ROLL • Tích 20 → 40 vàng",
                        rollTone: "hold",
                        unitApis: ["DA_Lillia19", "DA_Kennen19", "DA_Gragas19", "DA_Evelynn19", "DA_Neeko19"],
                        positions: [
                            PlacedUnit(unitApi: "DA_Evelynn19", row: 0, col: 1),
                            PlacedUnit(unitApi: "DA_Lillia19", row: 0, col: 2),
                            PlacedUnit(unitApi: "DA_Kennen19", row: 0, col: 3),
                            PlacedUnit(unitApi: "DA_Gragas19", row: 0, col: 4),
                            PlacedUnit(unitApi: "DA_Neeko19", row: 3, col: 0)
                        ],
                        benchHoldApis: ["DA_Ziggs19", "DA_Ekko19", "DA_Bard19", "DA_Galio19"],
                        itemHolders: earlyHolders,
                        transitionInApis: ["DA_Kennen19"],
                        checklist: [
                            "Bỏ thêm Kennen vào Hàng 1 kích Vệ Sĩ (2) giữ máu cực tốt.",
                            "Mẹo quan trọng: Thấy Ziggs (1 vàng) tự ra trong shop nhớ mua 1 con cất góc hàng chờ (làm chìa khóa kích đủ 9 hệ ở Cấp 9!)."
                        ]
                    ),

                    // STEP 3: LEVEL 6-7 (3-2 -> 4-1)
                    CompStepPlan(
                        targetLevel: 6,
                        title: "Cấp 6-7",
                        stageHint: "3-2 → 3-7",
                        levelAction: "3-2 lên Cấp 6 • 3-6 lên Cấp 7",
                        rollAction: "🚫 CẤM ROLL • Giữ cứng ≥ 50 vàng!",
                        rollTone: "hold",
                        unitApis: ["DA_Lillia19", "DA_Kennen19", "DA_Gragas19", "DA_Ekko19", "DA_Evelynn19", "DA_Neeko19"],
                        positions: [
                            PlacedUnit(unitApi: "DA_Evelynn19", row: 0, col: 1),
                            PlacedUnit(unitApi: "DA_Lillia19", row: 0, col: 2),
                            PlacedUnit(unitApi: "DA_Kennen19", row: 0, col: 3),
                            PlacedUnit(unitApi: "DA_Gragas19", row: 0, col: 4),
                            PlacedUnit(unitApi: "DA_Ekko19", row: 0, col: 5),
                            PlacedUnit(unitApi: "DA_Neeko19", row: 3, col: 0)
                        ],
                        benchHoldApis: ["DA_Ziggs19", "DA_Bard19", "DA_Galio19", "DA_KSante19", "DA_Leona19", "DA_Mel19"],
                        itemHolders: earlyHolders,
                        transitionInApis: ["DA_Ekko19"],
                        checklist: [
                            "Thêm Ekko kích Dũng Sĩ + Phi Thường (lên 7 ở 3-6 thì nhét thêm 1 tướng Collab để tích nốt mốc 20/20).",
                            "CHỈ mua cất các tướng ở mục 'Hàng chờ gom sẵn' khi túi tiền của bạn vẫn còn ≥ 50 vàng! CHƯA bỏ chúng vào sân vội!"
                        ]
                    ),

                    // STEP 4: LEVEL 8 (4-1 / 4-2 -> 4-6)
                    CompStepPlan(
                        targetLevel: 8,
                        title: "Cấp 8",
                        stageHint: "4-1 → 4-6",
                        levelAction: "4-1 hoặc 4-2 bấm F lên Cấp 8",
                        rollAction: "Máu ≥65: CẤM ROLL • Máu <65: Roll giữ 30v",
                        rollTone: "slow",
                        unitApis: ["DA_Lillia19", "DA_Gragas19", "DA_Ekko19", "DA_Galio19", "DA_KSante19", "DA_Leona19", "DA_Evelynn19", "DA_Neeko19"],
                        positions: [
                            PlacedUnit(unitApi: "DA_Evelynn19", row: 0, col: 0),
                            PlacedUnit(unitApi: "DA_Leona19", row: 0, col: 2),
                            PlacedUnit(unitApi: "DA_Galio19", row: 0, col: 3),
                            PlacedUnit(unitApi: "DA_KSante19", row: 0, col: 4),
                            PlacedUnit(unitApi: "DA_Ekko19", row: 0, col: 5),
                            PlacedUnit(unitApi: "DA_Gragas19", row: 1, col: 2),
                            PlacedUnit(unitApi: "DA_Lillia19", row: 1, col: 4),
                            PlacedUnit(unitApi: "DA_Neeko19", row: 3, col: 0)
                        ],
                        benchHoldApis: ["DA_Ziggs19", "DA_Bard19", "DA_Mel19", "DA_Rell19", "DA_DrMundo19"],
                        itemHolders: [
                            ItemHolderAssignment(holderApi: "DA_Evelynn19", forCarryNameVI: "Smeech", itemsVI: ["Móng Vuốt Sterak", "Áo Choàng Bóng Tối", "Quyền Năng Khổng Lồ"]),
                            ItemHolderAssignment(holderApi: "DA_Leona19", forCarryNameVI: "Rell", itemsVI: ["Thú Tượng Thạch Giáp", "Giáp Máu Warmog", "Vương Miện Hoàng Gia"]),
                            ItemHolderAssignment(holderApi: "DA_Neeko19", forCarryNameVI: "Sona", itemsVI: ["Bùa Xanh", "Mũ Thích Nghi", "Trượng Hư Vô"])
                        ],
                        transitionOutApis: ["DA_Kennen19"],
                        transitionInApis: ["DA_Galio19", "DA_KSante19", "DA_Leona19"],
                        checklist: [
                            "🟢 ĐÈN XANH (Máu ≥ 65): CẤM ROLL! Nếu thua 3 vòng liên tiếp ở Cấp 8 bạn sẽ TỰ MỞ KHÓA RAKAN (7v) miễn phí, chờ 4-5 / 4-7 lên thẳng Cấp 9!",
                            "🟡 ĐÈN VÀNG (Máu 42–64): Roll nhẹ 10–20v (giữ đáy 30v) nâng Leona 2★ / Galio 2★ cầm máu rồi vòng 5-1 bấm lên Cấp 9.",
                            "🔴 ĐÈN ĐỎ (Máu ≤ 41): Xả cạn vàng ở Cấp 8 nâng toàn bàn lên 2★ cứu mạng trước!"
                        ]
                    ),

                    // STEP 5: LEVEL 9 — 9 TRAITS UNLOCK SMEECH -> ROLL 2*!
                    CompStepPlan(
                        targetLevel: 9,
                        title: "Cấp 9 (Mở Smeech)",
                        stageHint: "4-5 / 5-1",
                        levelAction: "Bấm F lên Cấp 9 (còn ≥ 30v)",
                        rollAction: "🔥 1 vòng mở Smeech ➔ XẢ VÀNG ROLL 2★!",
                        rollTone: "allin",
                        unitApis: ["DA_Neeko19", "DA_Ziggs19", "DA_Gragas19", "DA_Bard19", "DA_Ekko19", "DA_Galio19", "DA_KSante19", "DA_Leona19", "DA_Mel19"],
                        positions: [
                            PlacedUnit(unitApi: "DA_Gragas19", row: 0, col: 1),
                            PlacedUnit(unitApi: "DA_Ekko19", row: 0, col: 2),
                            PlacedUnit(unitApi: "DA_Leona19", row: 0, col: 3),
                            PlacedUnit(unitApi: "DA_Galio19", row: 0, col: 4),
                            PlacedUnit(unitApi: "DA_KSante19", row: 0, col: 5),
                            PlacedUnit(unitApi: "DA_Neeko19", row: 3, col: 0),
                            PlacedUnit(unitApi: "DA_Ziggs19", row: 3, col: 1),
                            PlacedUnit(unitApi: "DA_Bard19", row: 3, col: 5),
                            PlacedUnit(unitApi: "DA_Mel19", row: 3, col: 6)
                        ],
                        benchHoldApis: ["DA_Evelynn19", "DA_Rell19", "DA_DrMundo19", "DA_Rakan19", "DA_Viego19"],
                        itemHolders: [
                            ItemHolderAssignment(holderApi: "DA_Smeech19", forCarryNameVI: nil, itemsVI: ["Móng Vuốt Sterak", "Áo Choàng Bóng Tối", "Quyền Năng Khổng Lồ"]),
                            ItemHolderAssignment(holderApi: "DA_Rell19", forCarryNameVI: nil, itemsVI: ["Thú Tượng Thạch Giáp", "Giáp Máu Warmog", "Vương Miện Hoàng Gia"]),
                            ItemHolderAssignment(holderApi: "DA_Mel19", forCarryNameVI: "Sona", itemsVI: ["Bùa Xanh", "Mũ Thích Nghi", "Trượng Hư Vô"])
                        ],
                        transitionOutApis: ["DA_Lillia19", "DA_Evelynn19"],
                        transitionInApis: ["DA_Ziggs19", "DA_Bard19", "DA_Mel19"],
                        checklist: [
                            "NHỊP 1 (1 vòng duy nhất): Xếp đúng 9 tướng trên bàn cờ 4×7 vào sân đánh 1 vòng (tròn 9 hệ!) ➔ Qua vòng sau Smeech tự xuất hiện trong shop!",
                            "NHỊP 2 (Vòng kế tiếp): XẢ TOÀN BỘ VÀNG Ở CẤP 9 mua Smeech 2★ + Rell 2★ + Mundo 2★ + Rakan! Bán Evelynn tháo đồ lắp cho Smeech, tháo đồ Tank lắp cho Rell!",
                            "⚠️ LUẬT SỐNG CÒN: Chưa nâng được Smeech 2★ + Rell 2★ thì TUYỆT ĐỐI KHÔNG BẤM LÊN CẤP 10!"
                        ]
                    ),

                    // STEP 6: LEVEL 10 — FINAL EXODIA CAP!
                    CompStepPlan(
                        targetLevel: 10,
                        title: "Cấp 10 (Đích)",
                        stageHint: "5-5 / 6-1+",
                        levelAction: "Khi Cấp 9 đã thắng đều ➔ Lên Cấp 10",
                        rollAction: "🔥 Mua Sona (7v) + Nâng full 2★!",
                        rollTone: "allin",
                        unitApis: ["DA_Galio19", "DA_KSante19", "DA_Viego19", "DA_Leona19", "DA_DrMundo19", "DA_Nunu19", "DA_Rell19", "DA_Rakan19", "DA_Smeech19", "DA_Sona19"],
                        positions: [
                            PlacedUnit(unitApi: "DA_Smeech19", row: 0, col: 0),
                            PlacedUnit(unitApi: "DA_Rell19", row: 0, col: 1),
                            PlacedUnit(unitApi: "DA_DrMundo19", row: 0, col: 2),
                            PlacedUnit(unitApi: "DA_Leona19", row: 0, col: 3),
                            PlacedUnit(unitApi: "DA_Galio19", row: 0, col: 4),
                            PlacedUnit(unitApi: "DA_KSante19", row: 0, col: 5),
                            PlacedUnit(unitApi: "DA_Viego19", row: 0, col: 6),
                            PlacedUnit(unitApi: "DA_Rakan19", row: 1, col: 1),
                            PlacedUnit(unitApi: "DA_Nunu19", row: 1, col: 3),
                            PlacedUnit(unitApi: "DA_Sona19", row: 3, col: 6)
                        ],
                        itemHolders: [
                            ItemHolderAssignment(holderApi: "DA_Smeech19", forCarryNameVI: nil, itemsVI: ["Móng Vuốt Sterak", "Áo Choàng Bóng Tối", "Quyền Năng Khổng Lồ"]),
                            ItemHolderAssignment(holderApi: "DA_Sona19", forCarryNameVI: nil, itemsVI: ["Bùa Xanh", "Mũ Thích Nghi", "Trượng Hư Vô"]),
                            ItemHolderAssignment(holderApi: "DA_Rell19", forCarryNameVI: nil, itemsVI: ["Thú Tượng Thạch Giáp", "Giáp Máu Warmog", "Vương Miện Hoàng Gia"]),
                            ItemHolderAssignment(holderApi: "DA_Rakan19", forCarryNameVI: nil, itemsVI: ["Găng Đạo Tặc"])
                        ],
                        transitionOutApis: ["DA_Neeko19", "DA_Ziggs19", "DA_Gragas19", "DA_Bard19", "DA_Ekko19", "DA_Mel19"],
                        transitionInApis: ["DA_Smeech19", "DA_Rell19", "DA_DrMundo19", "DA_Nunu19", "DA_Rakan19", "DA_Viego19", "DA_Sona19"],
                        checklist: [
                            "Đặt Sona góc Hàng 4 (chọn ban nhạc K/DA hoặc Heartsteel), chuyển bộ đồ phép sang cho Sona.",
                            "Nhét mọi Găng Đạo Tặc & Ấn dư cho Rakan để phân thân Boy Band nhân đôi trang bị!",
                            "Mỗi vòng soi nhà địch: Đặt Smeech đứng ngoài cùng Hàng 1 CÙNG CÁNH với chủ lực góc của địch để lướt thẳng vào hạ sát!"
                        ]
                    )
                ]
            )
        ]

        if let fast8 = snapshot.comps.first(where: { $0.style == "Fast 8" }) {
            list.append(makePlaybook(from: fast8))
        }
        if let reroll = snapshot.comps.first(where: { $0.style.contains("Reroll") }) {
            list.append(makePlaybook(from: reroll))
        }
        return list
    }
}
