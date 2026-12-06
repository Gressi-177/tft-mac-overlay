import Foundation

public struct LevelShopOdds: Equatable, Sendable {
    public let level: Int
    /// Percentages for [1-cost, 2-cost, 3-cost, 4-cost, 5-cost]
    public let probabilities: [Int]

    public init(level: Int, probabilities: [Int]) {
        self.level = level
        self.probabilities = probabilities
    }
}

public struct RolldownEstimate: Equatable, Sendable {
    public let rollsCount: Int
    public let goldBudget: Int
    public let reserveFloor: Int
    public let targetNameVI: String
    public let targetCost: Int
    public let poolSize: Int
    public let remainingPoolCopies: Int
    public let copiesNeeded: Int
    public let targetStarLabel: String
    public let expectedGoldToHit: Int?
    public let shouldPushLevelFirst: Bool
    public let levelVsRollAdviceVI: String?
    public let hitOneProbPercent: Int
    public let hitTwoStarProbPercent: Int
    public let summaryVI: String
    public let compactBadgeVI: String
}

public enum ShopOddsAndMath {
    /// Standard TFT Shop Odds per tactician level (Lv.2 through Lv.11).
    public static let oddsTable: [Int: [Int]] = [
        2:  [100,  0,  0,  0,  0],
        3:  [ 75, 25,  0,  0,  0],
        4:  [ 55, 30, 15,  0,  0],
        5:  [ 45, 33, 20,  2,  0],
        6:  [ 30, 40, 25,  5,  0],
        7:  [ 19, 30, 40, 10,  1],
        8:  [ 18, 25, 32, 22,  3],
        9:  [ 15, 20, 25, 30, 10],
        10: [  5, 10, 20, 40, 25],
        11: [  1,  2, 12, 50, 35]
    ]

    public static func odds(forLevel level: Int) -> LevelShopOdds {
        let clamped = min(11, max(2, level))
        return LevelShopOdds(level: clamped, probabilities: oddsTable[clamped] ?? [18, 25, 32, 22, 3])
    }

    public static func poolCopies(forCost cost: Int) -> Int {
        switch cost {
        case 1: return 30
        case 2: return 25
        case 3: return 18
        case 4: return 10
        case 5: return 9
        default: return 9 // 6/7-cost shared late-game pool
        }
    }

    public static func defaultXPCostToNextLevel(from level: Int) -> Int {
        switch level {
        case ..<5: return 8
        case 5: return 16
        case 6: return 28
        case 7: return 40
        case 8: return 60
        case 9: return 72
        default: return 80
        }
    }

    /// Computes exact without-replacement Hypergeometric Bag-Depletion probabilities,
    /// Expected Gold (`E[Gold]`) to finish `2★`/`3★`, and compares `[F] Level First` vs `[D] Roll Now`.
    public static func estimateRolldown(
        level: Int,
        gold: Int,
        reserveFloor: Int,
        targetUnit: UnitRecord,
        db: MetaDatabase,
        ownedCopies: Int = 0,
        contestedCopiesOut: Int = 0,
        wantThreeStar: Bool = false,
        xpGoldToNextLevel: Int? = nil
    ) -> RolldownEstimate? {
        let clampedLevel = min(11, max(2, level))
        let tierIndex = min(4, max(0, targetUnit.cost - 1)) // 6/7-cost shares 5-cost shop bracket
        let odds = Self.odds(forLevel: clampedLevel)
        let tierPct = Double(odds.probabilities[tierIndex])
        let poolTotal = poolCopies(forCost: targetUnit.cost)

        let clampedOwned = max(0, min(poolTotal, ownedCopies))
        let clampedContested = max(0, min(poolTotal - clampedOwned, contestedCopiesOut))
        let remainingCopies = max(0, poolTotal - clampedOwned - clampedContested)
        let goalCopies = wantThreeStar ? 9 : 3
        let targetStarLabel = wantThreeStar ? "3★" : "2★"
        let copiesNeeded = max(1, goalCopies - clampedOwned)
        let budget = max(0, gold - reserveFloor)
        let rolls = budget / 2

        let distinctPoolCount: Int = {
            let matching = db.snapshot.units.filter { u in
                let effectiveCost = u.cost >= 5 ? 5 : u.cost
                let targetBracket = targetUnit.cost >= 5 ? 5 : targetUnit.cost
                return effectiveCost == targetBracket && (!u.isUnlockable || u.apiName == targetUnit.apiName)
            }.count
            return max(8, matching)
        }()
        let totalCostPoolCopies = max(remainingCopies + 1, distinctPoolCount * poolTotal - clampedOwned - clampedContested)

        // Pool completely depleted case
        if remainingCopies == 0 {
            return RolldownEstimate(
                rollsCount: rolls,
                goldBudget: budget,
                reserveFloor: reserveFloor,
                targetNameVI: targetUnit.nameVI,
                targetCost: targetUnit.cost,
                poolSize: poolTotal,
                remainingPoolCopies: 0,
                copiesNeeded: copiesNeeded,
                targetStarLabel: targetStarLabel,
                expectedGoldToHit: nil,
                shouldPushLevelFirst: false,
                levelVsRollAdviceVI: "⛔ Hết sạch bể \(targetUnit.nameVI) — Xoay sang chủ lực khác!",
                hitOneProbPercent: 0,
                hitTwoStarProbPercent: 0,
                summaryVI: "⛔ HẾT BỂ \(targetUnit.nameVI) (0/\(poolTotal) con còn lại) — Ngừng roll, xoay bài ngay!",
                compactBadgeVI: "⛔ Hết bể \(targetUnit.nameVI) (0/\(poolTotal))"
            )
        }

        // Next-level push comparison
        let xpCost = xpGoldToNextLevel ?? defaultXPCostToNextLevel(from: clampedLevel)

        guard tierPct > 0 else {
            let nextOdds = clampedLevel < 10 ? Self.odds(forLevel: clampedLevel + 1).probabilities[tierIndex] : 0
            return RolldownEstimate(
                rollsCount: 0,
                goldBudget: budget,
                reserveFloor: reserveFloor,
                targetNameVI: targetUnit.nameVI,
                targetCost: targetUnit.cost,
                poolSize: poolTotal,
                remainingPoolCopies: remainingCopies,
                copiesNeeded: copiesNeeded,
                targetStarLabel: targetStarLabel,
                expectedGoldToHit: nil,
                shouldPushLevelFirst: nextOdds > 0,
                levelVsRollAdviceVI: nextOdds > 0 ? "⬆️ Lên Cấp \(clampedLevel + 1) mới mở tỉ lệ ra \(targetUnit.cost)v (\(nextOdds)%/ô)" : nil,
                hitOneProbPercent: 0,
                hitTwoStarProbPercent: 0,
                summaryVI: "Cấp \(clampedLevel): 0% ra tướng \(targetUnit.cost)v (\(targetUnit.nameVI)) — Chưa nên roll!",
                compactBadgeVI: "0% ở Cấp \(clampedLevel)"
            )
        }

        let expectedGold = computeExpectedGoldToHit(
            tierPct: tierPct,
            remainingCopies: remainingCopies,
            totalCostPoolCopies: totalCostPoolCopies,
            copiesNeeded: copiesNeeded
        )

        guard rolls >= 1 else {
            return RolldownEstimate(
                rollsCount: 0,
                goldBudget: budget,
                reserveFloor: reserveFloor,
                targetNameVI: targetUnit.nameVI,
                targetCost: targetUnit.cost,
                poolSize: poolTotal,
                remainingPoolCopies: remainingCopies,
                copiesNeeded: copiesNeeded,
                targetStarLabel: targetStarLabel,
                expectedGoldToHit: expectedGold,
                shouldPushLevelFirst: false,
                levelVsRollAdviceVI: expectedGold.map { "E[Gold] \(targetStarLabel) ~ \($0)v" },
                hitOneProbPercent: 0,
                hitTwoStarProbPercent: 0,
                summaryVI: "Giữ \(gold)v (mốc \(reserveFloor)v) • Bể \(targetUnit.nameVI) còn \(remainingCopies)/\(poolTotal) • Cần TB ~\(expectedGold ?? 0)v lên \(targetStarLabel)",
                compactBadgeVI: "Còn \(remainingCopies)/\(poolTotal) • TB ~\(expectedGold ?? 0)v"
            )
        }

        let (hitOne, hitUpgrade) = simulateBagDepletion(
            rolls: rolls,
            tierPct: tierPct,
            remainingCopies: remainingCopies,
            totalCostPoolCopies: totalCostPoolCopies,
            copiesNeeded: copiesNeeded
        )

        var pushFirst = false
        var lvVsRollText: String? = nil
        if clampedLevel < 10 {
            let nextLv = clampedLevel + 1
            let nextTierPct = Double(Self.odds(forLevel: nextLv).probabilities[tierIndex])
            let remBudgetAfterXP = budget - xpCost
            if remBudgetAfterXP >= 6 && nextTierPct > 0 {
                let (nextOne, nextUpgrade) = simulateBagDepletion(
                    rolls: remBudgetAfterXP / 2,
                    tierPct: nextTierPct,
                    remainingCopies: remainingCopies,
                    totalCostPoolCopies: totalCostPoolCopies,
                    copiesNeeded: copiesNeeded
                )
                if nextUpgrade >= hitUpgrade + 4 || (hitUpgrade < 18 && nextOne >= hitOne + 6) {
                    pushFirst = true
                    lvVsRollText = "⬆️ Bấm F lên Cấp \(nextLv) rồi Roll (\(hitUpgrade)% ➔ \(nextUpgrade)% \(targetStarLabel))"
                } else {
                    lvVsRollText = "🎲 Roll tại Cấp \(clampedLevel) lợi hơn (\(hitUpgrade)% vs \(nextUpgrade)% nếu lên Lv.\(nextLv))"
                }
            }
        }

        let eGoldTag = expectedGold.map { " • TB ~\($0)v" } ?? ""
        let poolWarningTag = remainingCopies < copiesNeeded ? " ⚠️ Thiếu bể!" : ""
        let summary: String
        if let lvAdv = lvVsRollText, pushFirst {
            summary = "\(rolls) roll (\(remainingCopies)/\(poolTotal) con): \(hitOne)% chạm • \(hitUpgrade)% \(targetStarLabel)\(eGoldTag) • \(lvAdv)"
        } else {
            summary = "Dư \(budget)v (~\(rolls) roll): \(hitOne)% chạm \(targetUnit.nameVI) • \(hitUpgrade)% \(targetStarLabel) (Bể còn \(remainingCopies)/\(poolTotal)\(eGoldTag))\(poolWarningTag)"
        }

        let compact: String
        if remainingCopies < copiesNeeded {
            compact = "⚠️ Thiếu bể! (\(remainingCopies)/\(copiesNeeded) con)"
        } else if let eGold = expectedGold {
            compact = "\(rolls) roll: \(hitUpgrade)% \(targetStarLabel) • TB ~\(eGold)v"
        } else {
            compact = "\(rolls) roll: \(hitOne)% \(targetUnit.nameVI) • \(hitUpgrade)% \(targetStarLabel)"
        }

        return RolldownEstimate(
            rollsCount: rolls,
            goldBudget: budget,
            reserveFloor: reserveFloor,
            targetNameVI: targetUnit.nameVI,
            targetCost: targetUnit.cost,
            poolSize: poolTotal,
            remainingPoolCopies: remainingCopies,
            copiesNeeded: copiesNeeded,
            targetStarLabel: targetStarLabel,
            expectedGoldToHit: expectedGold,
            shouldPushLevelFirst: pushFirst,
            levelVsRollAdviceVI: lvVsRollText,
            hitOneProbPercent: hitOne,
            hitTwoStarProbPercent: hitUpgrade,
            summaryVI: summary,
            compactBadgeVI: compact
        )
    }

    /// Exact sequential without-replacement slot chain DP over Riot's finite champion pool.
    private static func simulateBagDepletion(
        rolls: Int,
        tierPct: Double,
        remainingCopies: Int,
        totalCostPoolCopies: Int,
        copiesNeeded: Int
    ) -> (hitOnePct: Int, hitTargetPct: Int) {
        guard rolls > 0, remainingCopies > 0, tierPct > 0 else {
            return (0, 0)
        }
        let maxTrack = min(remainingCopies, max(3, copiesNeeded))
        var dp = [Double](repeating: 0.0, count: maxTrack + 1)
        dp[0] = 1.0

        let tierRatio = tierPct / 100.0
        let totalSlots = rolls * 5
        for _ in 0..<totalSlots {
            for h in stride(from: maxTrack - 1, through: 0, by: -1) {
                let pState = dp[h]
                guard pState > 1e-12 else { continue }
                let remUnit = max(0, remainingCopies - h)
                let remPool = max(1, totalCostPoolCopies - h)
                let pHit = min(0.45, tierRatio * Double(remUnit) / Double(remPool))
                dp[h + 1] += pState * pHit
                dp[h] = pState * (1.0 - pHit)
            }
        }

        let probAtLeastOne = 1.0 - dp[0]
        let hitOne = max(1, min(99, Int((probAtLeastOne * 100.0).rounded())))

        guard remainingCopies >= copiesNeeded else {
            return (hitOne, 0)
        }
        let hitTargetProb = dp[copiesNeeded...maxTrack].reduce(0.0, +)
        let hitTarget = max(0, min(99, Int((hitTargetProb * 100.0).rounded())))
        return (hitOne, hitTarget)
    }

    private static func computeExpectedGoldToHit(
        tierPct: Double,
        remainingCopies: Int,
        totalCostPoolCopies: Int,
        copiesNeeded: Int
    ) -> Int? {
        guard tierPct > 0, remainingCopies >= copiesNeeded else { return nil }
        let tierRatio = tierPct / 100.0
        var expectedSlots = 0.0
        for h in 0..<copiesNeeded {
            let remUnit = Double(max(1, remainingCopies - h))
            let remPool = Double(max(1, totalCostPoolCopies - h))
            let pSlot = min(0.45, max(0.0002, tierRatio * (remUnit / remPool)))
            expectedSlots += 1.0 / pSlot
        }
        let rawGold = expectedSlots * (2.0 / 5.0)
        // Round up to nearest 2g roll increment
        let evenGold = max(2, Int(ceil(rawGold / 2.0)) * 2)
        return min(300, evenGold)
    }
}
