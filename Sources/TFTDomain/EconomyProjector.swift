import Foundation

public struct EconomyProjection: Equatable, Sendable {
    public let anchorStage: String
    public let targetLevel: Int
    public let roundsAway: Int
    public let projectedGoldAfterLevel: Int
    public let projectedGoldIfPressFNow: Int
    public let interestLostIfPressFNow: Int
    public let isBrokeWarning: Bool
    public let headlineVI: String
    public let detailVI: String

    public init(
        anchorStage: String,
        targetLevel: Int,
        roundsAway: Int,
        projectedGoldAfterLevel: Int,
        projectedGoldIfPressFNow: Int,
        interestLostIfPressFNow: Int,
        isBrokeWarning: Bool,
        headlineVI: String,
        detailVI: String
    ) {
        self.anchorStage = anchorStage
        self.targetLevel = targetLevel
        self.roundsAway = roundsAway
        self.projectedGoldAfterLevel = projectedGoldAfterLevel
        self.projectedGoldIfPressFNow = projectedGoldIfPressFNow
        self.interestLostIfPressFNow = interestLostIfPressFNow
        self.isBrokeWarning = isBrokeWarning
        self.headlineVI = headlineVI
        self.detailVI = detailVI
    }
}

public enum EconomyProjector {
    private static let stageTimeline: [(major: Int, minor: Int, goldPerTick: Int)] = [
        (2, 1, 5), (2, 2, 5), (2, 3, 5), (2, 4, 3), (2, 5, 5), (2, 6, 5), (2, 7, 5),
        (3, 1, 5), (3, 2, 5), (3, 3, 5), (3, 4, 3), (3, 5, 5), (3, 6, 5), (3, 7, 5),
        (4, 1, 5), (4, 2, 5), (4, 3, 5), (4, 4, 3), (4, 5, 5), (4, 6, 5), (4, 7, 5),
        (5, 1, 5), (5, 2, 5), (5, 3, 5), (5, 4, 3), (5, 5, 5), (5, 6, 5), (5, 7, 5)
    ]

    /// Projects compound interest gold trajectory to the next key rolldown/level spike
    /// and warns when pressing [F] breaks an interest bracket or leaves insufficient roll gold.
    public static func projectToNextSpike(
        stage: StageCode?,
        level: Int?,
        gold: Int?,
        playstyle: PlaystyleKind
    ) -> EconomyProjection? {
        guard let stage, let curGold = gold else { return nil }
        let curLv = level ?? inferredLevel(stage: stage)

        let target: (major: Int, minor: Int, lv: Int)? = {
            if stage.major == 2 && stage.minor < 7 {
                return (3, 2, 6)
            }
            if stage.major < 4 || (stage.major == 4 && stage.minor < 2) {
                switch playstyle {
                case .reroll6:
                    return stage.major <= 2 ? (3, 2, 6) : nil
                case .reroll7:
                    return (4, 1, 7)
                case .fast8, .flex, .fast9:
                    return (4, 2, 8)
                }
            }
            if stage.major == 4 && stage.minor < 6 && playstyle == .fast9 {
                return (5, 1, 9)
            }
            return nil
        }()

        guard let spike = target else { return nil }
        guard let curIdx = stageTimeline.firstIndex(where: { $0.major == stage.major && $0.minor == stage.minor }),
              let targetIdx = stageTimeline.firstIndex(where: { $0.major == spike.major && $0.minor == spike.minor }),
              targetIdx > curIdx else {
            return nil
        }

        let roundsAway = targetIdx - curIdx
        var simHold = curGold
        var simPressF = max(0, curGold - 4)
        for idx in curIdx..<targetIdx {
            let base = stageTimeline[idx].goldPerTick
            simHold += base + min(5, simHold / 10)
            if curGold >= 4 {
                simPressF += base + min(5, simPressF / 10)
            }
        }

        // Remaining XP cost to reach spike.lv minus passive 2 XP per combat round
        let rawXPNeeded = cumulativeXPNeeded(from: curLv, to: spike.lv)
        let passiveXP = roundsAway * 2
        let remainingXP = max(0, rawXPNeeded - passiveXP)
        let fPressesNeeded = Int(ceil(Double(remainingXP) / 4.0))
        let xpGoldCostHold = fPressesNeeded * 4
        let xpGoldCostAfterF = max(0, xpGoldCostHold - 4)

        let postLevelHold = max(0, simHold - xpGoldCostHold)
        let postLevelAfterF = curGold >= 4 ? max(0, simPressF - xpGoldCostAfterF) : postLevelHold

        let grossDiff = simHold - simPressF
        let interestLost = curGold >= 4 ? max(0, grossDiff - 4) : 0
        let anchorLabel = "\(spike.major)-\(spike.minor)"
        let brokeWarning = (spike.lv >= 8 && postLevelHold < 24) || (spike.lv == 7 && postLevelHold < 18)

        let headline: String
        if brokeWarning {
            headline = "⚠️ Đứt vốn \(anchorLabel): Dự kiến Lv.\(spike.lv) chỉ còn ~\(postLevelHold)v!"
        } else if interestLost >= 1 && (curGold % 10) < 4 {
            headline = "💡 Mốc \(anchorLabel) còn ~\(postLevelHold)v • Bấm F giờ mất -\(interestLost)v lãi!"
        } else {
            headline = "💰 Dự phóng \(anchorLabel): Lên Lv.\(spike.lv) dư ~\(postLevelHold)v"
        }

        let detail: String
        if brokeWarning {
            detail = "Còn \(roundsAway) vòng tới \(anchorLabel) (Lv.\(spike.lv)): Tổng tích dự kiến \(simHold)v, trừ \(xpGoldCostHold)v lên cấp chỉ còn \(postLevelHold)v để roll. Hạn chế bấm F sớm nếu chưa cần giữ chuỗi!"
        } else if interestLost >= 1 && (curGold % 10) < 4 {
            detail = "Đang giữ \(curGold)v (lãi +\(min(5, curGold / 10))v). Bấm F ngay gãy mốc \( (curGold / 10) * 10 )v làm hụt \(interestLost)v đến \(anchorLabel) (còn \(postLevelAfterF)v thay vì \(postLevelHold)v)."
        } else {
            detail = "Còn \(roundsAway) vòng tới \(anchorLabel): giữ lãi đều bạn sẽ lên Cấp \(spike.lv) với ~\(postLevelHold)v (~(\(postLevelHold / 2)) lượt roll)."
        }

        return EconomyProjection(
            anchorStage: anchorLabel,
            targetLevel: spike.lv,
            roundsAway: roundsAway,
            projectedGoldAfterLevel: postLevelHold,
            projectedGoldIfPressFNow: postLevelAfterF,
            interestLostIfPressFNow: interestLost,
            isBrokeWarning: brokeWarning,
            headlineVI: headline,
            detailVI: detail
        )
    }

    private static func inferredLevel(stage: StageCode) -> Int {
        switch (stage.major, stage.minor) {
        case (2, 1...4): return 4
        case (2, _): return 5
        case (3, 1...5): return 6
        case (3, _): return 7
        case (4, 1...5): return 8
        default: return 9
        }
    }

    private static func cumulativeXPNeeded(from curLv: Int, to targetLv: Int) -> Int {
        guard curLv < targetLv else { return 0 }
        // Standard Riot XP thresholds per level: 4->5(10), 5->6(20), 6->7(36), 7->8(48), 8->9(76), 9->10(84)
        let costPerStep: [Int: Int] = [3: 6, 4: 10, 5: 20, 6: 36, 7: 48, 8: 76, 9: 84]
        var total = 0
        for lv in curLv..<targetLv {
            total += costPerStep[lv] ?? 48
        }
        return total
    }
}
