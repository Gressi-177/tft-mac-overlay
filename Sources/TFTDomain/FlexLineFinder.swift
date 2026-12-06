import Foundation

public struct FlexCompMatch: Identifiable, Equatable, Sendable {
    public var id: String { comp.id }
    public let comp: MetaCompRecord
    public let matchScore: Int
    public let craftableBiSItemsVI: [String]
    public let matchedAugmentVI: String?
    public let matchedOpenerUnitsVI: [String]
    public let reasonVI: String
}

public enum FlexLineFinder {
    /// Ranks Meta Comps at 2-1 / 3-2 from the player's available item components, scanned augments, and shop units.
    public static func rankComps(
        componentsVI: [String],
        augments: [AugmentRecord],
        shopUnits: [UnitRecord],
        db: MetaDatabase,
        limit: Int = 6
    ) -> [FlexCompMatch] {
        let craftableMap = craftableItemNames(from: componentsVI, db: db)
        let shopApis = Set(shopUnits.map(\.apiName))
        let hasEconAug = augments.contains { $0.tags.contains("econ") }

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

            // 2. Craftable BiS items for the comp's carries
            var matchedBiS: [String] = []
            var carryBisSet = Set<String>()
            for c in comp.carries {
                for itName in c.itemsVI {
                    carryBisSet.insert(itName)
                }
            }
            for itemName in carryBisSet where craftableMap.contains(itemName) {
                matchedBiS.append(itemName)
            }
            if !matchedBiS.isEmpty {
                score += Double(min(3, matchedBiS.count)) * 18.0
            } else if !componentsVI.isEmpty {
                // Partial 1-component fit check
                let normUserComps = Set(componentsVI.map { MetaDatabase.normalize($0) })
                var partialCount = 0
                for itName in carryBisSet {
                    if let rec = db.itemByNameVI[itName] {
                        let reqs = Set(rec.compositionVI.map { MetaDatabase.normalize($0) })
                        if !reqs.isDisjoint(with: normUserComps) {
                            partialCount += 1
                        }
                    }
                }
                score += Double(min(3, partialCount)) * 3.5
            }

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

            // 4. Difficulty guard when player lacks an Econ augment for Fast 9
            let diff = comp.difficulty(db: db)
            if diff == .hard && !augments.isEmpty && !hasEconAug {
                score -= 12.0
            } else if diff == .easy {
                score += 4.0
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
            var reasons: [String] = []
            if !matchedBiS.isEmpty {
                reasons.append("Ghép sẵn \(matchedBiS.prefix(2).joined(separator: ", "))")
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
                    craftableBiSItemsVI: matchedBiS.sorted(),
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

    private static func craftableItemNames(from componentsVI: [String], db: MetaDatabase) -> Set<String> {
        guard componentsVI.count >= 2 else { return [] }
        var counts: [String: Int] = [:]
        for c in componentsVI {
            let norm = MetaDatabase.normalize(c)
            counts[norm, default: 0] += 1
        }
        var craftable = Set<String>()
        for item in db.snapshot.items where item.compositionVI.count == 2 && !item.apiName.lowercased().contains("radiant") {
            let c1 = MetaDatabase.normalize(item.compositionVI[0])
            let c2 = MetaDatabase.normalize(item.compositionVI[1])
            if c1 == c2 {
                if (counts[c1] ?? 0) >= 2 {
                    craftable.insert(item.nameVI)
                }
            } else if (counts[c1] ?? 0) >= 1 && (counts[c2] ?? 0) >= 1 {
                craftable.insert(item.nameVI)
            }
        }
        return craftable
    }
}
