import { buildStageBuyPlan, computeActiveTraitBadges, encodeTeamCode } from './vendor/tft-domain/index.mjs';
import { escapeHtml, renderTraitChip, renderUnitTile } from './ui-icons.mjs';

export { escapeHtml };

export function resolveActiveComp(bundle, pinnedCompId) {
  const comps = bundle?.snapshot?.comps || [];
  const curated = [...(bundle?.userPlaybooks || []), ...(bundle?.curatedPlaybooks || [])];
  const byId = comps.find((c) => c.id === pinnedCompId);
  if (byId) return byId;
  const pb = curated.find((p) => p.id === pinnedCompId || p.linkedCompId === pinnedCompId);
  if (pb) return comps.find((c) => c.id === pb.linkedCompId) || comps[0] || null;
  return comps[0] || null;
}

export function resolvePlaybookForComp(bundle, comp, pinnedCompId) {
  const list = [...(bundle?.userPlaybooks || []), ...(bundle?.curatedPlaybooks || [])];
  const hit = list.find((p) => p.id === pinnedCompId || (comp && p.linkedCompId === comp.id));
  if (hit && hit.stages?.length) return hit;
  return {
    id: comp?.id || 'default',
    title: comp?.title || 'Meta Comp',
    playstyle: comp?.style || 'Fast 8',
    carries: comp?.carries || [],
    carouselPriorityApis: comp?.carouselPriorityApis || [],
    stages: (comp?.steps || []).map((s) => ({
      targetLevel: s.targetLevel ?? s.level ?? 8,
      unitApis: s.unitApis || (s.positions || s.board || []).map((p) => p.unitApi),
      positions: s.positions || s.board || [],
      altOpeners: s.altOpeners || [],
      benchHoldApis: s.benchHoldApis || [],
      itemHolders: s.itemHolders || [],
      transitionOutApis: s.transitionOutApis || [],
      rollTone: s.rollTone || 'standard',
      rollAction: s.rollAction || ''
    }))
  };
}

export function resolveStepForLevel(playbook, selectedLv) {
  const stages = playbook?.stages || [];
  let stageIndex = Math.max(0, stages.length - 1);
  let bestDiff = Infinity;
  stages.forEach((s, idx) => {
    const diff = Math.abs(Number(s.targetLevel ?? s.level ?? 8) - selectedLv);
    if (diff < bestDiff) { bestDiff = diff; stageIndex = idx; }
  });
  return { step: stages[stageIndex] || {}, stageIndex };
}

export function resolveUnitItemsForStep(playbook, step, unitApi) {
  const explicit = (step?.itemHolders || []).find((h) => h.holderApi === unitApi);
  if (explicit?.itemsVI?.length) return explicit.itemsVI.slice(0, 3);
  const carry = (playbook?.carries || []).find((c) => c.unitApi === unitApi);
  return carry?.itemsVI ? carry.itemsVI.slice(0, 3) : [];
}

export function renderCompactStrip({
  playbook,
  step,
  metaIndex,
  selectedLv,
  liveLv,
  activeDrawer,
  shopApis = new Set(),
  ownedApis = new Set(),
  augmentBanner = null
}) {
  const carryRank = new Map((playbook.carries || []).map((c, i) => [c.unitApi, i]));
  const rawApis = step.unitApis?.length ? step.unitApis : (step.positions || []).map((p) => p.unitApi);
  const orderedApis = [...new Set(rawApis)].sort((a, b) => {
    const ra = carryRank.has(a) ? carryRank.get(a) : 99;
    const rb = carryRank.has(b) ? carryRank.get(b) : 99;
    if (ra !== rb) return ra - rb;
    return Number(metaIndex?.unitsByApi?.get(b)?.cost || 0) - Number(metaIndex?.unitsByApi?.get(a)?.cost || 0);
  });

  const lvButtons = [4, 5, 6, 7, 8, 9]
    .map((lv) => `<button class="lv-btn ${lv === selectedLv ? 'active' : ''} ${lv === liveLv ? 'live-lv' : ''}" data-lv="${lv}">${lv === liveLv ? '●' : ''}${lv}</button>`)
    .join('');

  const traits = computeActiveTraitBadges(metaIndex, orderedApis).slice(0, 4).map(renderTraitChip).join('');
  const champTiles = orderedApis
    .map((api) => renderUnitTile({
      unit: metaIndex?.unitsByApi?.get(api),
      apiName: api,
      metaIndex,
      itemsVI: resolveUnitItemsForStep(playbook, step, api),
      isInShop: shopApis.has(api),
      isOwned: ownedApis.has(api),
      star: carryRank.has(api) ? 2 : 1,
      size: 36,
      showName: true,
      dataAttr: `role="button" data-toggle-owned="${escapeHtml(api)}"`
    }))
    .join('');

  const augHtml = augmentBanner
    ? `<div class="aug-strip"><span>✨ ${escapeHtml(augmentBanner)}</span><button class="btn icon-sm" id="btn-dismiss-aug">×</button></div>`
    : '';

  const tabs = [['board', '⬡ Bàn 4×7'], ['items', '🛡 Đồ & Chợ'], ['flex', '✨ Xoay Pro'], ['pool', '🎲 Bể Tướng'], ['lobby', '👥 Lobby/Đổi']];
  const navHtml = tabs.map(([id, label]) => `<button class="tab-btn ${activeDrawer === id ? 'active' : ''}" data-drawer="${id}">${label}</button>`).join('');

  return `<div class="tactical-strip">
    <div class="lv-trait-row">
      <div class="lv-pills"><span style="font-size:9px;color:var(--muted);padding:0 3px;">Lv</span>${lvButtons}</div>
      <div class="traits-inline">${traits || `<span class="sub-tele">${escapeHtml(step.rollAction || playbook.playstyle || '')}</span>`}</div>
    </div>
    <div class="champ-strip">${champTiles || '<span class="sub-tele">Chưa có danh sách tướng</span>'}</div>
    ${augHtml}
    <div class="drawer-nav" id="drawer-tabs">${navHtml}</div>
  </div>`;
}

export function renderBoardDrawer(bundle, comp, metaIndex, selectedLv, mirrored, pinnedCompId, shopApis = new Set(), ownedApis = new Set()) {
  const playbook = resolvePlaybookForComp(bundle, comp, pinnedCompId);
  const { step, stageIndex } = resolveStepForLevel(playbook, selectedLv);
  const positions = step.positions || step.board || [];
  const carryApis = new Set((playbook.carries || []).map((c) => c.unitApi));
  const grid = Array.from({ length: 4 }, () => Array(7).fill(null));

  for (const pos of positions) {
    const row = Math.max(0, Math.min(3, Number(pos.row ?? 0)));
    const rawCol = Math.max(0, Math.min(6, Number(pos.col ?? 0)));
    const col = mirrored ? 6 - rawCol : rawCol;
    grid[row][col] = { api: pos.unitApi, unit: metaIndex?.unitsByApi?.get(pos.unitApi), star: Number(pos.star || (carryApis.has(pos.unitApi) ? 2 : 1)) };
  }

  const rowsHtml = grid
    .map((cells, r) => `<div class="hex-row ${r % 2 === 1 ? 'odd' : ''}">${cells
      .map((cell) => cell
        ? `<div class="hex-cell filled">${renderUnitTile({ unit: cell.unit, apiName: cell.api, metaIndex, isInShop: shopApis.has(cell.api), isOwned: ownedApis.has(cell.api), star: cell.star, size: 34, showName: false })}</div>`
        : '<div class="hex-cell"></div>')
      .join('')}</div>`)
    .join('');

  const buyPlan = buildStageBuyPlan({ metaIndex, playbook, stageIndex });
  const radarHtml = [...(buyPlan.splashUnits || []), ...(buyPlan.holdUnits || [])].slice(0, 6)
    .map((it) => `<span class="badge">${escapeHtml(it.unit?.nameVI || '')} (${Number(it.unit?.cost || 1)}v • ${escapeHtml(it.badgeText || '')})</span>`)
    .join('');

  return `<div class="card">
      <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:4px;">
        <strong>Sơ đồ 4×7 · Lv${Number(step.targetLevel ?? selectedLv)} (${positions.length} tướng)</strong>
        <button id="btn-mirror" class="btn">⇄ Lật bên</button>
      </div>
      <div class="hex-board">${rowsHtml}</div>
    </div>
    <div class="card">
      <div style="margin-bottom:4px;color:var(--gold);font-weight:700;">Radar Mua & Giữ (Lv${Number(step.targetLevel ?? selectedLv)})</div>
      <div style="display:flex;flex-wrap:wrap;gap:4px;">${radarHtml || '<span class="sub-tele">Đủ khung đội hình chuẩn</span>'}</div>
    </div>`;
}

export function buildTeamCodeForComp(comp, metaIndex) {
  if (comp?.teamCode) return comp.teamCode;
  const lastStep = comp?.steps?.[comp.steps.length - 1];
  const apis = lastStep?.unitApis || comp?.unitApis || [];
  return encodeTeamCode(apis, metaIndex?.snapshot);
}
