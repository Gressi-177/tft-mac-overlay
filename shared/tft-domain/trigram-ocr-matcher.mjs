import { COMPONENT_NAME_MAP, normalizeText, toUtf8Bytes, trigrams, boundedUtf8Distance, isUnlockableUnit } from './text-normalizer.mjs';

const IGNORED_AUGMENT_HEADERS = new Set([
  'chon mot nang cap',
  'choose an augment',
  'select an augment',
  'mo phong man hinh dtcl'
]);

export function createMetaIndex({ snapshot, curatedPlaybooks = [], academySeed = null, extras = null }) {
  const stageTiersMap = academySeed?.augmentStageTiers || {};
  const itemProMap = academySeed?.itemProTiers || {};
  const bisMap = academySeed?.unitCuratedBIS || {};

  const units = (snapshot?.units || []).map((u) => ({ ...u, curatedBIS: u.curatedBIS || bisMap[u.apiName] || null }));
  const items = (snapshot?.items || []).map((it) => {
    const rawPro = itemProMap[it.apiName];
    const proTier = it.proTier ?? (typeof rawPro === 'string' ? rawPro : rawPro?.tier) ?? null;
    return { ...it, proTier };
  });
  const augments = (snapshot?.augments || []).map((a) => ({ ...a, stageTiers: a.stageTiers || stageTiersMap[a.apiName] || {} }));
  const traits = snapshot?.traits || [];
  const comps = snapshot?.comps || [];

  const unitsByApi = new Map(units.map((u) => [u.apiName, u]));
  const unitsByNameVI = new Map();
  for (const u of units) if (!unitsByNameVI.has(u.nameVI)) unitsByNameVI.set(u.nameVI, u);

  const itemByNameVI = new Map();
  const itemApiByNameVI = new Map(COMPONENT_NAME_MAP.map((c) => [c.nameVI, c.api]));
  for (const it of items) {
    if (!itemByNameVI.has(it.nameVI) || !String(it.apiName).toLowerCase().includes('radiant')) {
      itemApiByNameVI.set(it.nameVI, it.apiName);
      itemByNameVI.set(it.nameVI, it);
    }
  }
  const traitsByNameVI = new Map(traits.map((t) => [t.nameVI, t]));

  const exactUnitByNorm = new Map();
  const normalizedUnitIndex = [];
  const unitSearchHaystackByApi = new Map();
  const unitNameNormByApi = new Map();
  for (const u of units) {
    const normVI = normalizeText(u.nameVI);
    const normEN = normalizeText(u.nameEN);
    if (normVI && !exactUnitByNorm.has(normVI)) exactUnitByNorm.set(normVI, u);
    if (normEN && !exactUnitByNorm.has(normEN)) exactUnitByNorm.set(normEN, u);
    normalizedUnitIndex.push({ normVI, normEN, utf8VI: toUtf8Bytes(normVI), utf8EN: toUtf8Bytes(normEN), record: u });
    unitNameNormByApi.set(u.apiName, normVI);
    unitSearchHaystackByApi.set(u.apiName, normalizeText(`${u.nameVI} ${u.nameEN || ''} ${(u.traitsVI || []).join(' ')} ${u.unlockVI || ''}`));
  }

  const exactAugmentByNorm = new Map();
  const normalizedAugmentIndex = [];
  const augmentTrigramIndex = new Map();
  const augmentSearchHaystackByApi = new Map();
  const augmentNameNormByApi = new Map();
  for (const a of augments) {
    const normVI = normalizeText(a.nameVI);
    const normEN = normalizeText(a.nameEN);
    const utf8VI = toUtf8Bytes(normVI);
    const utf8EN = toUtf8Bytes(normEN);
    if (normVI && !exactAugmentByNorm.has(normVI)) exactAugmentByNorm.set(normVI, a);
    if (normEN && !exactAugmentByNorm.has(normEN)) exactAugmentByNorm.set(normEN, a);
    const idx = normalizedAugmentIndex.length;
    normalizedAugmentIndex.push({ normVI, normEN, utf8VI, utf8EN, record: a });
    augmentNameNormByApi.set(a.apiName, normVI);
    augmentSearchHaystackByApi.set(a.apiName, normalizeText(`${a.nameVI} ${a.nameEN || ''} ${a.descVI || ''}`));
    for (const tri of new Set([...trigrams(utf8VI), ...trigrams(utf8EN)])) {
      let arr = augmentTrigramIndex.get(tri);
      if (!arr) { arr = []; augmentTrigramIndex.set(tri, arr); }
      arr.push(idx);
    }
  }

  return {
    snapshot: { ...snapshot, units, items, augments, traits, comps },
    curatedPlaybooks, extras, unitsByApi, unitsByNameVI, itemByNameVI, itemApiByNameVI, traitsByNameVI,
    exactUnitByNorm, normalizedUnitIndex, exactAugmentByNorm, normalizedAugmentIndex, augmentTrigramIndex,
    unitSearchHaystackByApi, unitNameNormByApi, augmentSearchHaystackByApi, augmentNameNormByApi
  };
}

export function matchAugment(metaIndex, rawLine) {
  const norm = normalizeText(rawLine);
  if (norm.length < 4 || IGNORED_AUGMENT_HEADERS.has(norm)) return null;
  const exact = metaIndex.exactAugmentByNorm.get(norm);
  if (exact) return exact;

  const normU8 = toUtf8Bytes(norm);
  const candidateCounts = new Map();
  for (const tri of trigrams(normU8)) {
    const posting = metaIndex.augmentTrigramIndex.get(tri);
    if (!posting) continue;
    for (const idx of posting) candidateCounts.set(idx, (candidateCounts.get(idx) || 0) + 1);
  }

  const candidateIndices = candidateCounts.size > 0
    ? [...candidateCounts.entries()].sort((a, b) => b[1] - a[1]).slice(0, 48).map((e) => e[0])
    : metaIndex.normalizedAugmentIndex.map((_, i) => i);

  let best = null;
  const evalIdx = (idx) => {
    const entry = metaIndex.normalizedAugmentIndex[idx];
    for (const [targetStr, targetU8] of [[entry.normVI, entry.utf8VI], [entry.normEN, entry.utf8EN]]) {
      if (targetStr.length < 5) continue;
      if (norm.includes(targetStr) || (norm.length >= 6 && targetStr.includes(norm))) {
        const ratio = Math.min(norm.length, targetStr.length) / Math.max(norm.length, targetStr.length);
        if (ratio >= 0.80 && (!best || ratio > best.score)) best = { score: ratio, record: entry.record };
      } else if (Math.abs(normU8.length - targetU8.length) <= 2) {
        const dist = boundedUtf8Distance(normU8, targetU8, 2);
        if (dist !== null) {
          const sim = 1.0 - dist / Math.max(normU8.length, targetU8.length);
          if (sim >= 0.84 && (!best || sim > best.score)) best = { score: sim, record: entry.record };
        }
      }
    }
  };

  for (const idx of candidateIndices) evalIdx(idx);
  if (!best && candidateCounts.size > 0) {
    for (let i = 0; i < metaIndex.normalizedAugmentIndex.length; i += 1) {
      const e = metaIndex.normalizedAugmentIndex[i];
      if (Math.abs(e.utf8VI.length - normU8.length) <= 2 || Math.abs(e.utf8EN.length - normU8.length) <= 2) evalIdx(i);
    }
  }
  return best ? best.record : null;
}

export function matchShopUnit(metaIndex, rawLine) {
  const norm = normalizeText(rawLine);
  if (norm.length < 3 || norm.length > 22) return null;
  const exact = metaIndex.exactUnitByNorm.get(norm);
  if (exact) return exact;

  const normU8 = toUtf8Bytes(norm);
  for (const entry of metaIndex.normalizedUnitIndex) {
    for (const targetU8 of [entry.utf8VI, entry.utf8EN]) {
      if (targetU8.length >= 4 && Math.abs(normU8.length - targetU8.length) <= 2) {
        if (boundedUtf8Distance(normU8, targetU8, 1) !== null) return entry.record;
      }
    }
  }
  return null;
}

export function computeCompDifficulty(metaIndex, compOrPlaybook) {
  const style = String(compOrPlaybook?.playstyle || compOrPlaybook?.style || '');
  const title = String(compOrPlaybook?.title || '');
  const unitApis = compOrPlaybook?.stages?.length
    ? (compOrPlaybook.stages[compOrPlaybook.stages.length - 1].unitApis || [])
    : (compOrPlaybook?.unitApis || []);

  const sevenCostUnlocks = unitApis.filter((api) => {
    const u = metaIndex.unitsByApi.get(api);
    return u && isUnlockableUnit(u) && u.cost >= 5;
  }).length;
  if (style.includes('Fast 9') || style.toLowerCase() === 'fast9' || sevenCostUnlocks >= 2) return 'hard';
  const unlockCount = unitApis.filter((api) => isUnlockableUnit(metaIndex.unitsByApi.get(api))).length;
  if (title.includes('Lõi Anh Hùng') || unlockCount >= 3) return 'medium';
  return 'easy';
}

export function computeActiveTraitBadges(metaIndex, unitApis) {
  const counts = new Map();
  for (const api of new Set(unitApis || [])) {
    const u = metaIndex.unitsByApi.get(api);
    if (!u) continue;
    for (const tr of u.traitsVI || []) counts.set(tr, (counts.get(tr) || 0) + 1);
  }
  const badges = [];
  for (const [name, count] of counts.entries()) {
    const tr = metaIndex.traitsByNameVI.get(name);
    if (!tr) continue;
    const bps = tr.breakpoints?.length ? tr.breakpoints : [2];
    if (count < bps[0]) continue;
    let tierStyle = 'bronze';
    let order = 4;
    let activeBp = 1;
    if (tr.isUnique) {
      tierStyle = 'unique'; order = 1; activeBp = 1;
    } else {
      let bpIdx = 0;
      for (let i = 0; i < bps.length; i += 1) if (count >= bps[i]) bpIdx = i;
      activeBp = bps[bpIdx];
      if (bps.length === 1) { tierStyle = 'gold'; order = 2; }
      else if (bpIdx === bps.length - 1) { tierStyle = activeBp >= 7 ? 'prismatic' : 'gold'; order = tierStyle === 'prismatic' ? 0 : 2; }
      else if (bpIdx === 0) { tierStyle = 'bronze'; order = 4; }
      else if (bpIdx === 1 && bps.length >= 3) { tierStyle = 'silver'; order = 3; }
      else { tierStyle = 'gold'; order = 2; }
    }
    badges.push({ order, trait: tr, count, activeBp, tierStyle });
  }
  return badges.sort((a, b) => a.order - b.order || b.count - a.count || a.trait.nameVI.localeCompare(b.trait.nameVI));
}
