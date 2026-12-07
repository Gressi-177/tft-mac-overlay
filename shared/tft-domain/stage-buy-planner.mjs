import { isUnlockableUnit } from './text-normalizer.mjs';

function makeTracked(unit, role, badgeText, tooltipVI, shopSet, holdOnlyAbove50Gold = false) {
  return { unit, role, badgeText, tooltipVI, isInLiveShop: shopSet.has(unit.apiName), holdOnlyAbove50Gold };
}

/** Builds stage-aware splash adds, future bench holds, temporary holders, and 10-slot Riot planner roster. */
export function buildStageBuyPlan({ metaIndex, playbook, stageIndex = 0, shopUnits = [] }) {
  const stages = playbook?.stages || [];
  if (!stages.length) return { temporaryBoardHolders: {}, splashUnits: [], holdUnits: [], smartPlannerUnitApis: [] };

  const idx = Math.min(Math.max(0, stageIndex), stages.length - 1);
  const currentStep = stages[idx];
  const finalStep = stages[stages.length - 1];
  const currentBoardSet = new Set(currentStep.unitApis || []);
  const finalBoardSet = new Set(finalStep.unitApis || []);
  const shopSet = new Set((shopUnits || []).map((u) => u.apiName));
  const carrySet = new Set((playbook.carries || []).map((c) => c.unitApi));

  const temporaryBoardHolders = {};
  for (const assign of currentStep.itemHolders || []) {
    if (assign.forCarryNameVI) temporaryBoardHolders[assign.holderApi] = `→${assign.forCarryNameVI}`;
  }
  if (idx < stages.length - 1) {
    const futureOutSet = new Set(stages.slice(idx + 1).flatMap((s) => s.transitionOutApis || []));
    for (const api of currentStep.unitApis || []) {
      if (!temporaryBoardHolders[api] && !carrySet.has(api) && (!finalBoardSet.has(api) || futureOutSet.has(api))) {
        temporaryBoardHolders[api] = 'Tạm';
      }
    }
  }

  const splashUnits = [];
  const seenSplash = new Set();
  const appendSplash = (unit, role, badgeText, tooltipVI) => {
    if (splashUnits.length >= 5 || currentBoardSet.has(unit.apiName) || seenSplash.has(unit.apiName)) return;
    seenSplash.add(unit.apiName);
    splashUnits.push(makeTracked(unit, role, badgeText, tooltipVI, shopSet));
  };

  if (idx + 1 < stages.length) {
    const nextStep = stages[idx + 1];
    const addedNext = (nextStep.unitApis || []).filter((a) => !currentBoardSet.has(a))
      .sort((a, b) => (metaIndex.unitsByApi.get(a)?.cost ?? 9) - (metaIndex.unitsByApi.get(b)?.cost ?? 9) || a.localeCompare(b));

    if (nextStep.targetLevel <= currentStep.targetLevel + 1) {
      const picked = nextStep.targetLevel >= 8 && addedNext.length >= 3
        ? addedNext.filter((a) => { const u = metaIndex.unitsByApi.get(a); return u && !carrySet.has(a) && u.cost <= 3; }).slice(0, 2)
        : addedNext.slice(0, 2);
      for (const api of picked) {
        const u = metaIndex.unitsByApi.get(api);
        if (!u) continue;
        const hint = u.traitsVI?.[0] || null;
        appendSplash(u, { type: 'nextLevelAdd', level: nextStep.targetLevel, traitHint: hint }, `+Lv${nextStep.targetLevel}`, `${u.nameVI} (${u.cost}v) • Kẹp ngay khi lên Cấp ${nextStep.targetLevel}${hint ? ` (kích ${hint})` : ''}`);
      }
    } else if (nextStep.targetLevel === currentStep.targetLevel + 2) {
      const midLv = currentStep.targetLevel + 1;
      const bridge = addedNext.map((a) => metaIndex.unitsByApi.get(a))
        .filter((u) => u && !isUnlockableUnit(u) && !carrySet.has(u.apiName) && u.cost <= Math.min(4, midLv - 1));
      if (bridge[0]) {
        const hint = bridge[0].traitsVI?.[0] || null;
        appendSplash(bridge[0], { type: 'nextLevelAdd', level: midLv, traitHint: hint }, `+Lv${midLv}`, `${bridge[0].nameVI} (${bridge[0].cost}v) • Kẹp cầu nối khi lên Cấp ${midLv}${hint ? ` (kích ${hint})` : ''}`);
      }
      if (currentStep.targetLevel === 4 && bridge[1]) {
        const hint = bridge[1].traitsVI?.[0] || null;
        appendSplash(bridge[1], { type: 'nextLevelAdd', level: nextStep.targetLevel, traitHint: hint }, `+Lv${nextStep.targetLevel}`, `${bridge[1].nameVI} (${bridge[1].cost}v) • Bổ sung ở Cấp ${nextStep.targetLevel}${hint ? ` (kích ${hint})` : ''}`);
      }
    }
  }

  if (currentStep.targetLevel <= 6) {
    for (const alt of currentStep.altOpeners || []) {
      for (const api of alt.unitApis || []) {
        if (splashUnits.length >= 5) break;
        const u = metaIndex.unitsByApi.get(api);
        if (u && !currentBoardSet.has(api)) {
          appendSplash(u, { type: 'flexSplash', reason: alt.label }, 'Khung phụ', `${u.nameVI} (${u.cost}v) • Khung mở bài thay thế: ${alt.label}`);
        }
      }
    }
  }

  if (splashUnits.length < 3 && currentStep.targetLevel <= 8) {
    const traitCounts = new Map();
    for (const api of currentBoardSet) {
      for (const tr of metaIndex.unitsByApi.get(api)?.traitsVI || []) traitCounts.set(tr, (traitCounts.get(tr) || 0) + 1);
    }
    const oneOffTraits = new Set([...traitCounts.entries()].filter(([name, cnt]) => {
      const tr = metaIndex.traitsByNameVI.get(name);
      return cnt >= 1 && tr && !tr.isUnique && (tr.breakpoints || []).includes(cnt + 1);
    }).map(([name]) => name));

    if (oneOffTraits.size > 0) {
      const maxCost = currentStep.targetLevel <= 5 ? 3 : (currentStep.targetLevel <= 7 ? 4 : 5);
      const holdBlock = new Set([...(currentStep.benchHoldApis || []), ...carrySet]);
      const allTargets = new Set(stages.flatMap((s) => s.unitApis || []));
      const cands = [];
      for (const u of metaIndex.snapshot.units) {
        if (currentBoardSet.has(u.apiName) || seenSplash.has(u.apiName) || holdBlock.has(u.apiName) || isUnlockableUnit(u) || u.cost > maxCost) continue;
        const matched = (u.traitsVI || []).find((t) => oneOffTraits.has(t));
        if (matched) cands.push({ unit: u, traitName: matched });
      }
      cands.sort((a, b) => (shopSet.has(a.unit.apiName) ? 0 : 1) - (shopSet.has(b.unit.apiName) ? 0 : 1)
        || (allTargets.has(a.unit.apiName) ? 0 : 1) - (allTargets.has(b.unit.apiName) ? 0 : 1)
        || a.unit.avgPlacement - b.unit.avgPlacement);
      const usedTraits = new Set();
      for (const c of cands) {
        if (splashUnits.length >= 3) break;
        if (!usedTraits.has(c.traitName)) {
          usedTraits.add(c.traitName);
          appendSplash(c.unit, { type: 'flexSplash', reason: `Kích ${c.traitName}` }, `Kẹp ${c.traitName}`, `${c.unit.nameVI} (${c.unit.cost}v) • Kẹp lẻ kích ngay mốc ${c.traitName}`);
        }
      }
      for (const c of cands) {
        if (splashUnits.length >= 3) break;
        appendSplash(c.unit, { type: 'flexSplash', reason: `Kích ${c.traitName}` }, `Kẹp ${c.traitName}`, `${c.unit.nameVI} (${c.unit.cost}v) • Kẹp lẻ kích ngay mốc ${c.traitName}`);
      }
    }
  }

  const sortedSplash = [...splashUnits.filter((x) => x.isInLiveShop), ...splashUnits.filter((x) => !x.isInLiveShop)];
  const earliestBoardLv = new Map();
  const earliestBenchLv = new Map();
  for (const stp of stages.slice(idx + 1)) {
    for (const api of stp.unitApis || []) if (!earliestBoardLv.has(api)) earliestBoardLv.set(api, stp.targetLevel);
    for (const api of stp.benchHoldApis || []) if (!earliestBenchLv.has(api)) earliestBenchLv.set(api, stp.targetLevel);
  }
  const earliestLv = new Map(earliestBoardLv);
  for (const [api, lv] of earliestBenchLv.entries()) if (!earliestLv.has(api)) earliestLv.set(api, lv);
  const splashSet = new Set(sortedSplash.map((x) => x.unit.apiName));
  const explicitHold = new Set(currentStep.benchHoldApis || []);
  const holdApis = [];
  const seenHold = new Set();
  const addHold = (api) => {
    if (!currentBoardSet.has(api) && !splashSet.has(api) && !seenHold.has(api)) { seenHold.add(api); holdApis.push(api); }
  };
  (currentStep.benchHoldApis || []).forEach(addHold);
  for (const c of playbook.carries || []) if (earliestLv.has(c.unitApi)) addHold(c.unitApi);
  for (const stp of stages.slice(idx + 1)) (stp.unitApis || []).forEach(addHold);

  const holdUnits = holdApis.slice(0, 6).map((api) => {
    const u = metaIndex.unitsByApi.get(api);
    if (!u) return null;
    const targetLv = earliestLv.get(api) ?? finalStep.targetLevel;
    const isCarry = carrySet.has(api);
    const holdAbove50 = currentStep.rollTone === 'hold' && u.cost >= 2;
    const tips = [`${u.nameVI} (${u.cost}v) • Dùng từ Cấp ${targetLv}`];
    if (isCarry) tips.push('Chủ lực chính');
    if (u.unlockVI) tips.push(`Mở khóa: ${u.unlockVI}`);
    if (holdAbove50) tips.push('Chỉ mua gom khi tiền vẫn giữ ≥50 vàng');
    return makeTracked(u, { type: 'benchHold', targetLevel: targetLv, isCarry, isUnlockable: isUnlockableUnit(u) }, `${isCarry ? '★' : (isUnlockableUnit(u) ? '🔒' : '')}Lv${targetLv}`, tips.join(' • '), shopSet, holdAbove50);
  }).filter(Boolean).sort((a, b) => (a.isInLiveShop ? 0 : 1) - (b.isInLiveShop ? 0 : 1)
    || (explicitHold.has(a.unit.apiName) ? 0 : 1) - (explicitHold.has(b.unit.apiName) ? 0 : 1)
    || a.role.targetLevel - b.role.targetLevel || (a.role.isCarry ? 0 : 1) - (b.role.isCarry ? 0 : 1) || a.unit.cost - b.unit.cost);

  const smartPlannerUnitApis = [];
  const seenPlanner = new Set();
  const addPlan = (api) => {
    const u = metaIndex.unitsByApi.get(api);
    if (smartPlannerUnitApis.length < 10 && u?.code && !seenPlanner.has(api)) { seenPlanner.add(api); smartPlannerUnitApis.push(api); }
  };
  (currentStep.unitApis || []).forEach(addPlan);
  (currentStep.benchHoldApis || []).forEach(addPlan);
  (stages[idx + 1]?.unitApis || []).forEach(addPlan);
  for (const c of playbook.carries || []) if (currentBoardSet.has(c.unitApi) || earliestLv.has(c.unitApi)) addPlan(c.unitApi);
  for (const stp of stages.slice(idx + 1)) (stp.unitApis || []).forEach(addPlan);

  return { temporaryBoardHolders, splashUnits: sortedSplash, holdUnits, smartPlannerUnitApis };
}
