import { COMPONENT_NAME_MAP, normalizeText } from './text-normalizer.mjs';
import { computeCompDifficulty } from './trigram-ocr-matcher.mjs';

const pairKey = (a, b) => (a <= b ? `${a}|${b}` : `${b}|${a}`);

function buildRecipeLookup(items) {
  const map = new Map();
  for (const item of items || []) {
    if ((item.compositionVI || []).length !== 2 || String(item.apiName).toLowerCase().includes('radiant')) continue;
    const k = pairKey(normalizeText(item.compositionVI[0]), normalizeText(item.compositionVI[1]));
    const existing = map.get(k);
    if (!existing || item.avgPlacement < existing.avgPlacement) map.set(k, item);
  }
  return map;
}

/** Exact recursive DFS disjoint component partition solver over <= 8 components. */
function bestDisjointPairing(componentsNorm, carryBisSet, compCarryNames, recipeLookup) {
  if (!componentsNorm.length) return { score: 0, bisItems: [], slamItems: [], leftoverNormComponents: [] };
  if (componentsNorm.length < 2) return { score: 0, bisItems: [], slamItems: [], leftoverNormComponents: componentsNorm };

  const used = new Array(componentsNorm.length).fill(false);
  let bestScore = -1.0;
  let bestBiS = [];
  let bestSlam = [];
  let bestLeftover = [...componentsNorm];
  const curBiS = [];
  const curSlam = [];

  function dfs(startIdx, curScore) {
    let first = startIdx;
    while (first < componentsNorm.length && used[first]) first += 1;
    if (first >= componentsNorm.length) {
      if (curScore > bestScore) {
        bestScore = curScore;
        bestBiS = [...curBiS];
        bestSlam = [...curSlam];
        bestLeftover = componentsNorm.filter((_, idx) => !used[idx]);
      }
      return;
    }

    used[first] = true;
    const triedPairs = new Set();
    for (let j = first + 1; j < componentsNorm.length; j += 1) {
      if (used[j]) continue;
      const k = pairKey(componentsNorm[first], componentsNorm[j]);
      if (triedPairs.has(k)) continue;
      triedPairs.add(k);
      const item = recipeLookup.get(k);
      if (!item) continue;

      used[j] = true;
      const isBiS = carryBisSet.has(item.nameVI);
      const isTempo = (item.topHoldersVI || []).some((h) => compCarryNames.has(h)) || item.avgPlacement <= 4.26;
      let itemScore = 2.0;
      if (isBiS) {
        itemScore = 24.0 + Math.max(0.0, (4.45 - item.avgPlacement) * 6.0);
        curBiS.push(item.nameVI);
      } else if (isTempo) {
        itemScore = 11.5;
      }
      curSlam.push(item.nameVI);
      dfs(first + 1, curScore + itemScore);
      if (isBiS) curBiS.pop();
      curSlam.pop();
      used[j] = false;
    }
    used[first] = false;
    dfs(first + 1, curScore);
  }

  dfs(0, 0.0);
  return { score: Math.max(0.0, bestScore), bisItems: bestBiS, slamItems: bestSlam, leftoverNormComponents: bestLeftover };
}

function shortLabel(norm) {
  const hit = COMPONENT_NAME_MAP.find((c) => normalizeText(c.nameVI) === norm);
  return hit ? hit.shortLabel : norm;
}

function displayNames(norms) {
  return norms.map((n) => COMPONENT_NAME_MAP.find((c) => normalizeText(c.nameVI) === n)?.nameVI || n);
}

function computeCarouselPriority(leftoverNorms, carryBisSet, alreadyCrafted, itemByNameVI) {
  if (!leftoverNorms.length) return null;
  const leftoverSet = new Set(leftoverNorms);
  let best = null;
  for (const bisName of carryBisSet) {
    if (alreadyCrafted.has(bisName)) continue;
    const rec = itemByNameVI.get(bisName);
    if (!rec || (rec.compositionVI || []).length !== 2) continue;
    const n0 = normalizeText(rec.compositionVI[0]);
    const n1 = normalizeText(rec.compositionVI[1]);
    const missing = leftoverSet.has(n0) ? n1 : (leftoverSet.has(n1) ? n0 : null);
    if (missing && (!best || rec.avgPlacement < best.avgPlace)) {
      best = { shortName: shortLabel(missing), resultItem: rec.nameVI, avgPlace: rec.avgPlacement };
    }
  }
  return best ? `Chợ nhặt ${best.shortName} ➔ ${best.resultItem}` : null;
}

export function rankFlexComps({ componentsVI = [], augments = [], shopUnits = [], metaIndex, limit = 6, contestedCompIds = new Set() }) {
  const shopApis = new Set((shopUnits || []).filter(Boolean).map((u) => u.apiName).filter(Boolean));
  const hasEconAug = (augments || []).some((a) => (a.tags || []).includes('econ'));
  const normComps = componentsVI.slice(0, 8).map(normalizeText);
  const recipeLookup = buildRecipeLookup(metaIndex.snapshot.items);
  const contestedSet = contestedCompIds instanceof Set ? contestedCompIds : new Set(contestedCompIds || []);
  const tierPts = { S: 16, A: 10, B: 4 };
  const diffBadge = { easy: 'Dễ', medium: 'Vừa', hard: 'Khó' };

  const ranked = [];
  for (const comp of metaIndex.snapshot.comps || []) {
    let score = 38.0 + (tierPts[comp.tier] || 0) + Math.max(-8.0, Math.min(12.0, (4.45 - comp.avgPlacement) * 14.0));
    const carryBisSet = new Set();
    const compCarryNames = new Set();
    for (const c of comp.carries || []) {
      compCarryNames.add(c.unitNameVI);
      for (const it of c.itemsVI || []) carryBisSet.add(it);
    }

    const part = bestDisjointPairing(normComps, carryBisSet, compCarryNames, recipeLookup);
    score += Math.min(46.0, part.score);
    const matchedBiS = [...part.bisItems].sort();
    const allSlams = [...part.slamItems].sort();

    if (!matchedBiS.length && !allSlams.length && normComps.length) {
      const userSet = new Set(normComps);
      let partial = 0;
      for (const itName of carryBisSet) {
        const rec = metaIndex.itemByNameVI.get(itName);
        if (rec && (rec.compositionVI || []).some((c) => userSet.has(normalizeText(c)))) partial += 1;
      }
      score += Math.min(3, partial) * 4.5;
    }

    const carouselPriorityVI = computeCarouselPriority(
      part.leftoverNormComponents.length ? part.leftoverNormComponents : normComps,
      carryBisSet, new Set(matchedBiS), metaIndex.itemByNameVI
    );

    const compTraits = new Set();
    for (const api of comp.unitApis || []) {
      for (const tr of metaIndex.unitsByApi.get(api)?.traitsVI || []) compTraits.add(normalizeText(tr));
    }
    let matchedAugmentVI = null;
    for (const aug of augments || []) {
      const nAug = normalizeText(`${aug.nameVI} ${aug.descVI || ''}`);
      if ([...compTraits].some((t) => t.length >= 3 && nAug.includes(t))) {
        score += 14.0; matchedAugmentVI = aug.nameVI; break;
      }
      if (String(comp.style).includes('Fast 9') && (aug.tags || []).includes('econ')) {
        score += 11.0; matchedAugmentVI = aug.nameVI;
      } else if (String(comp.style).includes('Reroll') && (nAug.includes('doi lai') || nAug.includes('3 sao'))) {
        score += 11.0; matchedAugmentVI = aug.nameVI;
      }
    }

    const diff = computeCompDifficulty(metaIndex, comp);
    if (diff === 'hard' && augments?.length && !hasEconAug) score -= 12.0;
    else if (diff === 'easy') score += 4.0;

    const isContestedWarning = contestedSet.has(comp.id);
    if (isContestedWarning) score -= 14.0;

    const earlyPool = new Set(comp.unitApis || []);
    const s0 = comp.steps?.[0];
    if (s0) {
      for (const api of s0.unitApis || []) earlyPool.add(api);
      for (const alt of s0.altOpeners || []) for (const api of alt.unitApis || []) earlyPool.add(api);
    }
    const matchedOpenerUnitsVI = [...shopApis].filter((a) => earlyPool.has(a))
      .map((a) => metaIndex.unitsByApi.get(a)?.nameVI).filter(Boolean).sort();
    score += Math.min(3, matchedOpenerUnitsVI.length) * 5.0;

    const matchScore = Math.max(15, Math.min(99, Math.round(score)));
    const expectedAvPDelta = Math.round(((4.50 - comp.avgPlacement) - (matchedBiS.length ? -0.18 * Math.min(2, matchedBiS.length) : 0) + (isContestedWarning ? 0.35 : 0)) * 100) / 100;
    const reasons = [];
    if (isContestedWarning) reasons.push('⚠️ Bị tranh bài');
    if (matchedBiS.length) reasons.push(`Ghép chuẩn ${matchedBiS.slice(0, 2).join(' + ')}`);
    else if (allSlams.length) reasons.push(`Slam giữ máu: ${allSlams.slice(0, 2).join(' + ')}`);
    if (matchedAugmentVI) reasons.push(`Hợp lõi ${matchedAugmentVI}`);
    if (matchedOpenerUnitsVI.length) reasons.push(`Có sẵn ${matchedOpenerUnitsVI.slice(0, 2).join(', ')}`);
    if (!reasons.length) reasons.push(`${diffBadge[diff]} • TB ${comp.avgPlacement.toFixed(2)}`);

    ranked.push({
      id: comp.id, comp, matchScore, craftableBiSItemsVI: matchedBiS, recommendedSlamNowVI: allSlams,
      leftoverComponentsVI: displayNames(part.leftoverNormComponents), carouselPriorityVI,
      expectedAvPDelta, isContestedWarning, matchedAugmentVI, matchedOpenerUnitsVI, reasonVI: reasons.join(' • ')
    });
  }
  return ranked.sort((a, b) => b.matchScore - a.matchScore || a.comp.avgPlacement - b.comp.avgPlacement).slice(0, limit);
}
