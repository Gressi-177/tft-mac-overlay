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

    /// Estimates exact binomial hit probability for finding 1+ copy or 3+ copies (2★) of a target carry/unit
    /// given the player's current Level, Gold, and reserve floor (e.g., 50g for slow-roll, 0g for all-in).
    public static func estimateRolldown(
        level: Int,
        gold: Int,
        reserveFloor: Int,
        targetUnit: UnitRecord,
        db: MetaDatabase
    ) -> RolldownEstimate? {
        let tierIndex = min(4, max(0, targetUnit.cost - 1)) // 6/7-cost shares 5-cost shop bracket
        let odds = Self.odds(forLevel: level)
        let tierPct = Double(odds.probabilities[tierIndex])
        guard tierPct > 0 else {
            return RolldownEstimate(
                rollsCount: 0,
                goldBudget: max(0, gold - reserveFloor),
                reserveFloor: reserveFloor,
                targetNameVI: targetUnit.nameVI,
                targetCost: targetUnit.cost,
                poolSize: poolCopies(forCost: targetUnit.cost),
                hitOneProbPercent: 0,
                hitTwoStarProbPercent: 0,
                summaryVI: "Cấp \(level): 0% ra tướng \(targetUnit.cost)v (\(targetUnit.nameVI)) — Chưa nên roll!",
                compactBadgeVI: "0% ở Cấp \(level)"
            )
        }

        let budget = max(0, gold - reserveFloor)
        let rolls = budget / 2
        let poolTotal = poolCopies(forCost: targetUnit.cost)
        guard rolls >= 1 else {
            return RolldownEstimate(
                rollsCount: 0,
                goldBudget: budget,
                reserveFloor: reserveFloor,
                targetNameVI: targetUnit.nameVI,
                targetCost: targetUnit.cost,
                poolSize: poolTotal,
                hitOneProbPercent: 0,
                hitTwoStarProbPercent: 0,
                summaryVI: "Đang giữ \(gold)v (mốc \(reserveFloor)v) • Tướng \(targetUnit.cost)v: \(Int(tierPct))%/ô (Bể \(poolTotal) con)",
                compactBadgeVI: "\(Int(tierPct))%/ô • Bể \(poolTotal)"
            )
        }

        let distinctPoolCount: Int = {
            let matching = db.snapshot.units.filter { u in
                let effectiveCost = u.cost >= 5 ? 5 : u.cost
                let targetBracket = targetUnit.cost >= 5 ? 5 : targetUnit.cost
                return effectiveCost == targetBracket && (!u.isUnlockable || u.apiName == targetUnit.apiName)
            }.count
            return max(8, matching)
        }()

        let singleSlotProb = min(0.25, max(0.0005, (tierPct / 100.0) / Double(distinctPoolCount)))
        let totalSlots = rolls * 5

        // Binomial P(X >= 1) and P(X >= 3)
        let p0 = binomialPMF(n: totalSlots, k: 0, p: singleSlotProb)
        let p1 = binomialPMF(n: totalSlots, k: 1, p: singleSlotProb)
        let p2 = binomialPMF(n: totalSlots, k: 2, p: singleSlotProb)

        let hitOne = max(1, min(99, Int(((1.0 - p0) * 100.0).rounded())))
        let hitTwoStar = max(0, min(99, Int(((1.0 - (p0 + p1 + p2)) * 100.0).rounded())))

        let summary = "Còn \(budget)v dư (~\(rolls) roll): \(hitOne)% chạm \(targetUnit.nameVI) • \(hitTwoStar)% lên 2★ (Bể \(poolTotal))"
        let compact = "\(rolls) roll: \(hitOne)% \(targetUnit.nameVI) • \(hitTwoStar)% 2★"

        return RolldownEstimate(
            rollsCount: rolls,
            goldBudget: budget,
            reserveFloor: reserveFloor,
            targetNameVI: targetUnit.nameVI,
            targetCost: targetUnit.cost,
            poolSize: poolTotal,
            hitOneProbPercent: hitOne,
            hitTwoStarProbPercent: hitTwoStar,
            summaryVI: summary,
            compactBadgeVI: compact
        )
    }

    private static func binomialPMF(n: Int, k: Int, p: Double) -> Double {
        guard k >= 0, k <= n else { return 0.0 }
        let q = 1.0 - p
        if k == 0 { return pow(q, Double(n)) }
        var logComb = 0.0
        for i in 0..<k {
            logComb += log(Double(n - i)) - log(Double(i + 1))
        }
        return exp(logComb + Double(k) * log(p) + Double(n - k) * log(q))
    }
}
