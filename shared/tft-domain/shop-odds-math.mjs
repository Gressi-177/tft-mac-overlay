import { isUnlockableUnit } from './text-normalizer.mjs';

export const ODDS_TABLE = {
  2: [100, 0, 0, 0, 0],
  3: [75, 25, 0, 0, 0],
  4: [55, 30, 15, 0, 0],
  5: [45, 33, 20, 2, 0],
  6: [30, 40, 25, 5, 0],
  7: [19, 30, 40, 10, 1],
  8: [18, 25, 32, 22, 3],
  9: [15, 20, 25, 30, 10],
  10: [5, 10, 20, 40, 25],
  11: [1, 2, 12, 50, 35]
};

export function getLevelShopOdds(level) {
  const clamped = Math.min(11, Math.max(2, level));
  return { level: clamped, probabilities: ODDS_TABLE[clamped] || [18, 25, 32, 22, 3] };
}

export function getPoolCopies(cost) {
  if (cost === 1) return 30;
  if (cost === 2) return 25;
  if (cost === 3) return 18;
  if (cost === 4) return 10;
  return 9;
}

export function defaultXpCostToNextLevel(level) {
  if (level < 5) return 8;
  if (level === 5) return 16;
  if (level === 6) return 28;
  if (level === 7) return 40;
  if (level === 8) return 60;
  if (level === 9) return 72;
  return 80;
}

/** Exact sequential without-replacement slot chain DP over Riot's finite champion pool. */
export function simulateBagDepletion({ rolls, tierPct, remainingCopies, totalCostPoolCopies, copiesNeeded }) {
  if (rolls <= 0 || remainingCopies <= 0 || tierPct <= 0) return { hitOnePct: 0, hitTargetPct: 0 };
  const maxTrack = Math.min(remainingCopies, Math.max(3, copiesNeeded));
  const dp = new Float64Array(maxTrack + 1);
  dp[0] = 1.0;

  const tierRatio = tierPct / 100.0;
  const totalSlots = rolls * 5;
  for (let s = 0; s < totalSlots; s += 1) {
    for (let h = maxTrack - 1; h >= 0; h -= 1) {
      const pState = dp[h];
      if (pState <= 1e-12) continue;
      const remUnit = Math.max(0, remainingCopies - h);
      const remPool = Math.max(1, totalCostPoolCopies - h);
      const pHit = Math.min(0.45, tierRatio * (remUnit / remPool));
      dp[h + 1] += pState * pHit;
      dp[h] = pState * (1.0 - pHit);
    }
  }

  const hitOnePct = Math.max(1, Math.min(99, Math.round((1.0 - dp[0]) * 100)));
  if (remainingCopies < copiesNeeded) return { hitOnePct, hitTargetPct: 0 };
  let targetProb = 0;
  for (let i = copiesNeeded; i <= maxTrack; i += 1) targetProb += dp[i];
  return { hitOnePct, hitTargetPct: Math.max(0, Math.min(99, Math.round(targetProb * 100))) };
}

export function computeExpectedGoldToHit({ tierPct, remainingCopies, totalCostPoolCopies, copiesNeeded }) {
  if (tierPct <= 0 || remainingCopies < copiesNeeded) return null;
  const tierRatio = tierPct / 100.0;
  let expectedSlots = 0.0;
  for (let h = 0; h < copiesNeeded; h += 1) {
    const remUnit = Math.max(1, remainingCopies - h);
    const remPool = Math.max(1, totalCostPoolCopies - h);
    const pSlot = Math.min(0.45, Math.max(0.0002, tierRatio * (remUnit / remPool)));
    expectedSlots += 1.0 / pSlot;
  }
  const evenGold = Math.max(2, Math.ceil((expectedSlots * 0.4) / 2.0) * 2);
  return Math.min(300, evenGold);
}

/** Computes exact without-replacement rolldown odds, E[Gold], and Level-First vs Roll-Now EV. */
export function estimateRolldown({
  level, gold, reserveFloor, targetUnit, metaIndex,
  ownedCopies = 0, contestedCopiesOut = 0, wantThreeStar = false, xpGoldToNextLevel = null
}) {
  if (!targetUnit) return null;
  const clampedLevel = Math.min(11, Math.max(2, level));
  const tierIndex = Math.min(4, Math.max(0, targetUnit.cost - 1));
  const tierPct = getLevelShopOdds(clampedLevel).probabilities[tierIndex];
  const poolSize = getPoolCopies(targetUnit.cost);

  const clampedOwned = Math.max(0, Math.min(poolSize, ownedCopies));
  const clampedContested = Math.max(0, Math.min(poolSize - clampedOwned, contestedCopiesOut));
  const remainingPoolCopies = Math.max(0, poolSize - clampedOwned - clampedContested);
  const targetStarLabel = wantThreeStar ? '3★' : '2★';
  const copiesNeeded = Math.max(1, (wantThreeStar ? 9 : 3) - clampedOwned);
  const goldBudget = Math.max(0, gold - reserveFloor);
  const rollsCount = Math.floor(goldBudget / 2);

  const targetBracket = targetUnit.cost >= 5 ? 5 : targetUnit.cost;
  const matching = (metaIndex?.snapshot?.units || []).filter((u) => {
    const effCost = u.cost >= 5 ? 5 : u.cost;
    return effCost === targetBracket && (!isUnlockableUnit(u) || u.apiName === targetUnit.apiName);
  }).length;
  const totalCostPoolCopies = Math.max(remainingPoolCopies + 1, Math.max(8, matching) * poolSize - clampedOwned - clampedContested);

  const base = {
    rollsCount, goldBudget, reserveFloor, targetNameVI: targetUnit.nameVI,
    targetCost: targetUnit.cost, poolSize, remainingPoolCopies, copiesNeeded, targetStarLabel
  };

  if (remainingPoolCopies === 0) {
    return {
      ...base, rollsCount, expectedGoldToHit: null, shouldPushLevelFirst: false,
      levelVsRollAdviceVI: `⛔ Hết sạch bể ${targetUnit.nameVI} — Xoay sang chủ lực khác!`,
      hitOneProbPercent: 0, hitTwoStarProbPercent: 0,
      summaryVI: `⛔ HẾT BỂ ${targetUnit.nameVI} (0/${poolSize} con còn lại) — Ngừng roll, xoay bài ngay!`,
      compactBadgeVI: `⛔ Hết bể ${targetUnit.nameVI} (0/${poolSize})`
    };
  }

  if (tierPct <= 0) {
    const nextOdds = clampedLevel < 10 ? getLevelShopOdds(clampedLevel + 1).probabilities[tierIndex] : 0;
    return {
      ...base, rollsCount: 0, expectedGoldToHit: null, shouldPushLevelFirst: nextOdds > 0,
      levelVsRollAdviceVI: nextOdds > 0 ? `⬆️ Lên Cấp ${clampedLevel + 1} mới mở tỉ lệ ra ${targetUnit.cost}v (${nextOdds}%/ô)` : null,
      hitOneProbPercent: 0, hitTwoStarProbPercent: 0,
      summaryVI: `Cấp ${clampedLevel}: 0% ra tướng ${targetUnit.cost}v (${targetUnit.nameVI}) — Chưa nên roll!`,
      compactBadgeVI: `0% ở Cấp ${clampedLevel}`
    };
  }

  const expectedGoldToHit = computeExpectedGoldToHit({ tierPct, remainingCopies: remainingPoolCopies, totalCostPoolCopies, copiesNeeded });
  if (rollsCount < 1) {
    return {
      ...base, rollsCount: 0, expectedGoldToHit, shouldPushLevelFirst: false,
      levelVsRollAdviceVI: expectedGoldToHit !== null ? `E[Gold] ${targetStarLabel} ~ ${expectedGoldToHit}v` : null,
      hitOneProbPercent: 0, hitTwoStarProbPercent: 0,
      summaryVI: `Giữ ${gold}v (mốc ${reserveFloor}v) • Bể ${targetUnit.nameVI} còn ${remainingPoolCopies}/${poolSize} • Cần TB ~${expectedGoldToHit ?? 0}v lên ${targetStarLabel}`,
      compactBadgeVI: `Còn ${remainingPoolCopies}/${poolSize} • TB ~${expectedGoldToHit ?? 0}v`
    };
  }

  const { hitOnePct, hitTargetPct } = simulateBagDepletion({ rolls: rollsCount, tierPct, remainingCopies: remainingPoolCopies, totalCostPoolCopies, copiesNeeded });
  const xpCost = xpGoldToNextLevel ?? defaultXpCostToNextLevel(clampedLevel);
  let shouldPushLevelFirst = false;
  let levelVsRollAdviceVI = null;
  if (clampedLevel < 10) {
    const nextLv = clampedLevel + 1;
    const nextTierPct = getLevelShopOdds(nextLv).probabilities[tierIndex];
    const remBudget = goldBudget - xpCost;
    if (remBudget >= 6 && nextTierPct > 0) {
      const nextSim = simulateBagDepletion({ rolls: Math.floor(remBudget / 2), tierPct: nextTierPct, remainingCopies: remainingPoolCopies, totalCostPoolCopies, copiesNeeded });
      if (nextSim.hitTargetPct >= hitTargetPct + 4 || (hitTargetPct < 18 && nextSim.hitOnePct >= hitOnePct + 6)) {
        shouldPushLevelFirst = true;
        levelVsRollAdviceVI = `⬆️ Lên Cấp ${nextLv} rồi Roll (${hitTargetPct}% ➔ ${nextSim.hitTargetPct}% ${targetStarLabel})`;
      } else {
        levelVsRollAdviceVI = `🎲 Roll tại Cấp ${clampedLevel} lợi hơn (${hitTargetPct}% vs ${nextSim.hitTargetPct}% nếu lên Lv.${nextLv})`;
      }
    }
  }

  const eTag = expectedGoldToHit !== null ? ` • TB ~${expectedGoldToHit}v` : '';
  const poolWarn = remainingPoolCopies < copiesNeeded ? ' ⚠️ Thiếu bể!' : '';
  const summaryVI = shouldPushLevelFirst && levelVsRollAdviceVI
    ? `${rollsCount} roll (${remainingPoolCopies}/${poolSize} con): ${hitOnePct}% chạm • ${hitTargetPct}% ${targetStarLabel}${eTag} • ${levelVsRollAdviceVI}`
    : `Dư ${goldBudget}v (~${rollsCount} roll): ${hitOnePct}% chạm ${targetUnit.nameVI} • ${hitTargetPct}% ${targetStarLabel} (Bể còn ${remainingPoolCopies}/${poolSize}${eTag})${poolWarn}`;
  const compactBadgeVI = remainingPoolCopies < copiesNeeded
    ? `⚠️ Thiếu bể! (${remainingPoolCopies}/${copiesNeeded} con)`
    : (expectedGoldToHit !== null ? `${rollsCount} roll: ${hitTargetPct}% ${targetStarLabel} • TB ~${expectedGoldToHit}v` : `${rollsCount} roll: ${hitOnePct}% ${targetUnit.nameVI} • ${hitTargetPct}% ${targetStarLabel}`);

  return { ...base, expectedGoldToHit, shouldPushLevelFirst, levelVsRollAdviceVI, hitOneProbPercent: hitOnePct, hitTwoStarProbPercent: hitTargetPct, summaryVI, compactBadgeVI };
}
