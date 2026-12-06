import Foundation

public struct FlexCompMatch: Identifiable, Equatable, Sendable {
    public var id: String { comp.id }
    public let comp: MetaCompRecord
    public let matchScore: Int
    public let craftableBiSItemsVI: [String]
    public let recommendedSlamNowVI: [String]
    public let leftoverComponentsVI: [String]
    public let carouselPriorityVI: String?
    public let expectedAvPDelta: Double
    public let isContestedWarning: Bool
    public let matchedAugmentVI: String?
    public let matchedOpenerUnitsVI: [String]
    public let reasonVI: String
}

private struct DisjointPartitionResult {
    let score: Double
    let bisItems: [String]
    let slamItems: [String]
    let leftoverNormComponents: [String]
}

public enum FlexLineFinder {
    /// Ranks Meta Comps at 2-1 / 3-2 using Exact Disjoint Component Pairing (zero double-counting),
    /// Carousel Priority Recommendation, Augment/HP context, Contested penalties, and Shop/Opener fit.
    public static func rankComps(
        componentsVI: [String],
        augments: [AugmentRecord],
        shopUnits: [UnitRecord],
        db: MetaDatabase,
        limit: Int = 6,
        contestedCompIds: Set<String> = []
    ) -> [FlexCompMatch] {
        let shopApis = Set(shopUnits.map(\.apiName))
        let hasEconAug = augments.contains { $0.tags.contains("econ") }
        let limitedComponents = Array(componentsVI.prefix(8))

        // Map pair of normalized component strings -> best standard craftable ItemRecord
        let recipeLookup = buildRecipeLookup(db: db)

        var ranked: [FlexCompMatch] = []
        for comp in db.snapshot.comps {
            var score = 38.0

            // 1. Meta baseline strength (tier & avgPlacement)
            switch comp.tier {
            case "S": score += 16.0
            case "A": score += 10.0
            case "B": score += 4.0
            default: break
            }
            score += max(-8.0, min(12.0, (4.45 - comp.avgPlacement) * 14.0))

            // Carry BiS set & core champion names for topHolder check
            var carryBisSet = Set<String>()
            var compCarryNames = Set<String>()
            for c in comp.carries {
                compCarryNames.insert(c.unitNameVI)
                for itName in c.itemsVI {
                    carryBisSet.insert(itName)
                }
            }

            // 2. Exact Disjoint Component Pairing Backtracking (fixes double-counting!)
            let normComps = limitedComponents.map { MetaDatabase.normalize($0) }
            let partition = bestDisjointPairing(
                componentsNorm: normComps,
                carryBisSet: carryBisSet,
                compCarryNames: compCarryNames,
                recipeLookup: recipeLookup
            )

            score += min(46.0, partition.score)
            let matchedBiS = partition.bisItems.sorted()
            let allSlams = partition.slamItems.sorted()

            if matchedBiS.isEmpty && allSlams.isEmpty && !normComps.isEmpty {
                // Partial 1-component fit check when holding only 1 component or non-matching pair
                let normUserSet = Set(normComps)
                var partialCount = 0
                for itName in carryBisSet {
                    if let rec = db.itemByNameVI[itName] {
                        let reqs = Set(rec.compositionVI.map { MetaDatabase.normalize($0) })
                        if !reqs.isDisjoint(with: normUserSet) {
                            partialCount += 1
                        }
                    }
                }
                score += Double(min(3, partialCount)) * 4.5
            }

            // Carousel Next-Component Priority
            let carouselTarget = computeCarouselPriority(
                leftoverNorms: partition.leftoverNormComponents.isEmpty ? normComps : partition.leftoverNormComponents,
                carryBisSet: carryBisSet,
                alreadyCrafted: Set(matchedBiS),
                db: db
            )

            // 3. Augment trait / playstyle synergy
            var compTraits = Set<String>()
            for api in comp.unitApis {
                db.unitsByApi[api]?.traitsVI.forEach { compTraits.insert(MetaDatabase.normalize($0)) }
            }
            var bestAugMatch: String?
            for aug in augments {
                let normAug = MetaDatabase.normalize(aug.nameVI + " " + aug.descVI)
                if compTraits.contains(where: { $0.count >= 3 && normAug.contains($0) }) {
                    score += 14.0
                    bestAugMatch = aug.nameVI
                    break
                } else if comp.style.contains("Fast 9") && aug.tags.contains("econ") {
                    score += 11.0
                    bestAugMatch = aug.nameVI
                } else if comp.style.contains("Reroll") && (normAug.contains("doi lai") || normAug.contains("3 sao")) {
                    score += 11.0
                    bestAugMatch = aug.nameVI
                }
            }

            // 4. Difficulty guard & Contested penalty
            let diff = comp.difficulty(db: db)
            if diff == .hard && !augments.isEmpty && !hasEconAug {
                score -= 12.0
            } else if diff == .easy {
                score += 4.0
            }

            let isContested = contestedCompIds.contains(comp.id)
            if isContested {
                score -= 14.0
            }

            // 5. Early shop/board overlap (including early steps)
            var earlyPool = Set(comp.unitApis)
            if let earlyStep = comp.steps.first {
                earlyStep.unitApis.forEach { earlyPool.insert($0) }
                earlyStep.altOpeners.forEach { alt in alt.unitApis.forEach { earlyPool.insert($0) } }
            }
            let matchedNames = shopApis.intersection(earlyPool).compactMap { db.unitsByApi[$0]?.nameVI }
            score += Double(min(3, matchedNames.count)) * 5.0

            let finalScore = max(15, min(99, Int(score.rounded())))
            let expectedDelta = ((4.50 - comp.avgPlacement) - (matchedBiS.isEmpty ? 0.0 : -0.18 * Double(min(2, matchedBiS.count))) + (isContested ? 0.35 : 0.0))

            var reasons: [String] = []
            if isContested {
                reasons.append("⚠️ Bị tranh bài")
            }
            if !matchedBiS.isEmpty {
                reasons.append("Ghép chuẩn \(matchedBiS.prefix(2).joined(separator: " + "))")
            } else if !allSlams.isEmpty {
                reasons.append("Slam giữ máu: \(allSlams.prefix(2).joined(separator: " + "))")
            }
            if let augMatch = bestAugMatch {
                reasons.append("Hợp lõi \(augMatch)")
            }
            if !matchedNames.isEmpty {
                reasons.append("Có sẵn \(matchedNames.prefix(2).joined(separator: ", "))")
            }
            if reasons.isEmpty {
                reasons.append("\(diff.shortBadge) • TB \(String(format: "%.2f", comp.avgPlacement))")
            }

            ranked.append(
                FlexCompMatch(
                    comp: comp,
                    matchScore: finalScore,
                    craftableBiSItemsVI: matchedBiS,
                    recommendedSlamNowVI: allSlams,
                    leftoverComponentsVI: displayNames(forNorms: partition.leftoverNormComponents),
                    carouselPriorityVI: carouselTarget,
                    expectedAvPDelta: (expectedDelta * 100.0).rounded() / 100.0,
                    isContestedWarning: isContested,
                    matchedAugmentVI: bestAugMatch,
                    matchedOpenerUnitsVI: matchedNames.sorted(),
                    reasonVI: reasons.joined(separator: " • ")
                )
            )
        }

        return ranked
            .sorted {
                if $0.matchScore != $1.matchScore { return $0.matchScore > $1.matchScore }
                return $0.comp.avgPlacement < $1.comp.avgPlacement
            }
            .prefix(limit)
            .map { $0 }
    }

    private static func pairKey(_ a: String, _ b: String) -> String {
        a <= b ? "\(a)|\(b)" : "\(b)|\(a)"
    }

    private static func buildRecipeLookup(db: MetaDatabase) -> [String: ItemRecord] {
        var map: [String: ItemRecord] = [:]
        for item in db.snapshot.items where item.compositionVI.count == 2 && !item.apiName.lowercased().contains("radiant") {
            let k = pairKey(MetaDatabase.normalize(item.compositionVI[0]), MetaDatabase.normalize(item.compositionVI[1]))
            if let existing = map[k] {
                if item.avgPlacement < existing.avgPlacement {
                    map[k] = item
                }
            } else {
                map[k] = item
            }
        }
        return map
    }

    /// Recursive exact disjoint partition solver over <= 8 components (`< 0.05ms`).
    private static func bestDisjointPairing(
        componentsNorm: [String],
        carryBisSet: Set<String>,
        compCarryNames: Set<String>,
        recipeLookup: [String: ItemRecord]
    ) -> DisjointPartitionResult {
        guard !componentsNorm.isEmpty else {
            return DisjointPartitionResult(score: 0, bisItems: [], slamItems: [], leftoverNormComponents: [])
        }
        guard componentsNorm.count >= 2 else {
            return DisjointPartitionResult(score: 0, bisItems: [], slamItems: [], leftoverNormComponents: componentsNorm)
        }

        var used = [Bool](repeating: false, count: componentsNorm.count)
        var bestScore = -1.0
        var bestBiS: [String] = []
        var bestSlam: [String] = []
        var bestLeftover: [String] = componentsNorm

        var curBiS: [String] = []
        var curSlam: [String] = []

        func dfs(startIdx: Int, curScore: Double) {
            var first = startIdx
            while first < componentsNorm.count && used[first] {
                first += 1
            }
            if first >= componentsNorm.count {
                if curScore > bestScore {
                    bestScore = curScore
                    bestBiS = curBiS
                    bestSlam = curSlam
                    bestLeftover = componentsNorm.indices.filter { !used[$0] }.map { componentsNorm[$0] }
                }
                return
            }

            // Branch 1: Pair `first` with any unused `j`
            used[first] = true
            var triedPairs = Set<String>()
            for j in (first + 1)..<componentsNorm.count where !used[j] {
                let k = pairKey(componentsNorm[first], componentsNorm[j])
                if !triedPairs.insert(k).inserted { continue }
                guard let item = recipeLookup[k] else { continue }

                used[j] = true
                let isBiS = carryBisSet.contains(item.nameVI)
                let isTempoHolder = !Set(item.topHoldersVI).isDisjoint(with: compCarryNames) || item.avgPlacement <= 4.26
                let itemScore: Double
                if isBiS {
                    itemScore = 24.0 + max(0.0, (4.45 - item.avgPlacement) * 6.0)
                    curBiS.append(item.nameVI)
                    curSlam.append(item.nameVI)
                } else if isTempoHolder {
                    itemScore = 11.5
                    curSlam.append(item.nameVI)
                } else {
                    itemScore = 2.0
                    curSlam.append(item.nameVI)
                }

                dfs(startIdx: first + 1, curScore: curScore + itemScore)

                if isBiS { curBiS.removeLast() }
                curSlam.removeLast()
                used[j] = false
            }

            // Branch 2: Leave `first` uncrafted (single component)
            used[first] = false
            dfs(startIdx: first + 1, curScore: curScore)
        }

        dfs(startIdx: 0, curScore: 0.0)
        return DisjointPartitionResult(
            score: max(0.0, bestScore),
            bisItems: bestBiS,
            slamItems: bestSlam,
            leftoverNormComponents: bestLeftover
        )
    }

    private static func computeCarouselPriority(
        leftoverNorms: [String],
        carryBisSet: Set<String>,
        alreadyCrafted: Set<String>,
        db: MetaDatabase
    ) -> String? {
        guard !leftoverNorms.isEmpty else { return nil }
        let leftoverSet = Set(leftoverNorms)
        var bestPartner: (shortName: String, resultItem: String, avgPlace: Double)?

        for bisName in carryBisSet where !alreadyCrafted.contains(bisName) {
            guard let rec = db.itemByNameVI[bisName], rec.compositionVI.count == 2 else { continue }
            let n0 = MetaDatabase.normalize(rec.compositionVI[0])
            let n1 = MetaDatabase.normalize(rec.compositionVI[1])
            let missingNorm: String?
            if leftoverSet.contains(n0) {
                missingNorm = n1
            } else if leftoverSet.contains(n1) {
                missingNorm = n0
            } else {
                missingNorm = nil
            }
            if let missingNorm {
                let short = shortLabel(forNorm: missingNorm)
                if bestPartner == nil || rec.avgPlacement < bestPartner!.avgPlace {
                    bestPartner = (short, rec.nameVI, rec.avgPlacement)
                }
            }
        }

        guard let bestPartner else { return nil }
        return "Chợ nhặt \(bestPartner.shortName) ➔ \(bestPartner.resultItem)"
    }

    private static func shortLabel(forNorm norm: String) -> String {
        for entry in MetaDatabase.componentNameMap {
            if MetaDatabase.normalize(entry.nameVI) == norm {
                return entry.shortLabel
            }
        }
        return norm.capitalized
    }

    private static func displayNames(forNorms norms: [String]) -> [String] {
        norms.map { norm in
            for entry in MetaDatabase.componentNameMap {
                if MetaDatabase.normalize(entry.nameVI) == norm {
                    return entry.nameVI
                }
            }
            return norm
        }
    }
}
