import Foundation

public enum TeamCodeCodec {
    /// Generates an official Riot Team Planner code (`02` + 10 3-hex-char slots + `TFTSetXX`).
    public static func encode(unitApis: [String], snapshot: MetaSnapshot) -> String {
        let byApi = Dictionary(uniqueKeysWithValues: snapshot.units.map { ($0.apiName, $0) })
        let validUnits = unitApis.compactMap { byApi[$0] }.filter { !$0.code.isEmpty }
        let ordered = validUnits.prefix(10).sorted {
            if $0.cost != $1.cost { return $0.cost < $1.cost }
            return $0.nameVI < $1.nameVI
        }
        var result = "02"
        for i in 0..<10 {
            if i < ordered.count {
                let padded = ordered[i].code.lowercased().paddingLeft(toLength: 3, withPad: "0")
                result += padded
            } else {
                result += "000"
            }
        }
        result += snapshot.tftSet
        return result
    }

    /// Decodes an official Riot Team Planner code (`02...TFTSet19` or `01...`) back into `[UnitRecord]`.
    public static func decode(_ rawCode: String, snapshot: MetaSnapshot) -> (tftSet: String, units: [UnitRecord])? {
        let trimmed = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 28 else { return nil }

        let byCode = Dictionary(
            snapshot.units.filter { !$0.code.isEmpty }.map { ($0.code.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )

        if trimmed.hasPrefix("02"), trimmed.count >= 32 {
            let hexPartStart = trimmed.index(trimmed.startIndex, offsetBy: 2)
            let hexPartEnd = trimmed.index(hexPartStart, offsetBy: 30)
            let hexBody = String(trimmed[hexPartStart..<hexPartEnd]).lowercased()
            let setSuffix = String(trimmed[hexPartEnd...])

            var decodedUnits: [UnitRecord] = []
            for slot in 0..<10 {
                let sIdx = hexBody.index(hexBody.startIndex, offsetBy: slot * 3)
                let eIdx = hexBody.index(sIdx, offsetBy: 3)
                let chunk = String(hexBody[sIdx..<eIdx])
                if chunk != "000" {
                    let stripped = String(chunk.drop(while: { $0 == "0" }))
                    if let u = byCode[chunk] ?? byCode[stripped] {
                        decodedUnits.append(u)
                    }
                }
            }
            guard !decodedUnits.isEmpty else { return nil }
            return (setSuffix.isEmpty ? snapshot.tftSet : setSuffix, decodedUnits)
        }

        return nil
    }

    /// Computes active non-unique traits for a list of unit apiNames.
    public static func computeActiveNonUniqueTraits(unitApis: [String], snapshot: MetaSnapshot) -> [(name: String, count: Int, breakpoint: Int)] {
        let byApi = Dictionary(uniqueKeysWithValues: snapshot.units.map { ($0.apiName, $0) })
        let traitByName = Dictionary(
            snapshot.traits.map { ($0.nameVI, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var counts: [String: Int] = [:]
        var uniqueUnits = Set<String>()
        for api in unitApis where uniqueUnits.insert(api).inserted {
            guard let u = byApi[api] else { continue }
            for tr in u.traitsVI {
                counts[tr, default: 0] += 1
            }
        }

        var active: [(String, Int, Int)] = []
        for (trName, c) in counts {
            guard let tObj = traitByName[trName], !tObj.isUnique else { continue }
            if let minBp = tObj.breakpoints.first, c >= minBp {
                active.append((trName, c, minBp))
            }
        }
        return active.sorted { $0.1 > $1.1 }
    }

    /// Automatically extracts all Unlockable quests required by any stage of a Playbook.
    public static func extractUnlockTasks(for playbook: UserPlaybook, snapshot: MetaSnapshot) -> [UnlockQuestTask] {
        let byApi = Dictionary(uniqueKeysWithValues: snapshot.units.map { ($0.apiName, $0) })
        var seen = Set<String>()
        var tasks: [UnlockQuestTask] = []
        for stage in playbook.stages {
            for api in stage.unitApis where seen.insert(api).inserted {
                if let u = byApi[api], let cond = u.unlockVI, !cond.isEmpty {
                    tasks.append(
                        UnlockQuestTask(
                            unitApi: u.apiName,
                            unitNameVI: u.nameVI,
                            cost: u.cost,
                            requiredLevel: u.unlockLevel,
                            conditionVI: cond
                        )
                    )
                }
            }
        }
        return tasks.sorted { $0.cost < $1.cost }
    }
}

private extension String {
    func paddingLeft(toLength length: Int, withPad pad: Character) -> String {
        if self.count >= length { return self }
        return String(repeating: pad, count: length - self.count) + self
    }
}
