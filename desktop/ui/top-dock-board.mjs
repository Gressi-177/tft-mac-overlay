import {
  buildStageBuyPlan,
  encodeTeamCode,
  estimateRolldown,
  nextLikelyOpponentIds,
  rankFlexComps
} from './vendor/tft-domain/index.mjs';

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
    stages: (comp?.steps || []).map((s) => ({
      targetLevel: s.targetLevel ?? s.level ?? 8,
      unitApis: s.unitApis || (s.positions || []).map((p) => p.unitApi),
      positions: s.positions || s.board || [],
      altOpeners: s.altOpeners || [],
      benchHoldApis: s.benchHoldApis || [],
      itemHolders: s.itemHolders || [],
      transitionOutApis: s.transitionOutApis || [],
      rollTone: s.rollTone || 'standard'
    }))
  };
}

export function renderBoardDrawer(bundle, comp, metaIndex, selectedLv, mirrored, pinnedCompId) {
  const playbook = resolvePlaybookForComp(bundle, comp, pinnedCompId);
  const stages = playbook.stages || [];
  let stageIndex = Math.max(0, stages.length - 1);
  let bestDiff = Infinity;
  stages.forEach((s, idx) => {
    const lv = Number(s.targetLevel ?? s.level ?? 8);
    const diff = Math.abs(lv - selectedLv);
    if (diff < bestDiff) { bestDiff = diff; stageIndex = idx; }
  });
  const step = stages[stageIndex] || {};
  const positions = step.positions || step.board || [];
  const carryApis = new Set((playbook.carries || []).map((c) => c.unitApi));

  const grid = Array.from({ length: 4 }, () => Array(7).fill(null));
  for (const pos of positions) {
    const row = Math.max(0, Math.min(3, Number(pos.row ?? 0)));
    const rawCol = Math.max(0, Math.min(6, Number(pos.col ?? 0)));
    const col = mirrored ? 6 - rawCol : rawCol;
    const unit = metaIndex?.unitsByApi?.get(pos.unitApi);
    grid[row][col] = {
      name: (unit?.nameVI || pos.unitApi || '').slice(0, 8),
      cost: unit?.cost || 1,
      star: Number(pos.star || (carryApis.has(pos.unitApi) ? 2 : 1))
    };
  }

  const rowsHtml = grid
    .map((cells, r) => {
      const colsHtml = cells
        .map((cell) =>
          cell
            ? `<div class="hex-cell filled" style="border-color:${costColor(Number(cell.cost || 1))}"><span>${escapeHtml(cell.name)}</span>${cell.star > 1 ? `<small style="color:var(--gold)">★${cell.star}</small>` : ''}</div>`
            : '<div class="hex-cell"></div>'
        )
        .join('');
      return `<div class="hex-row ${r % 2 === 1 ? 'odd' : ''}">${colsHtml}</div>`;
    })
    .join('');

  const buyPlan = buildStageBuyPlan({ metaIndex, playbook, stageIndex });
  const radarItems = [...(buyPlan.splashUnits || []), ...(buyPlan.holdUnits || [])].slice(0, 6);
  const buyList = radarItems
    .map((it) => `<span class="badge">${escapeHtml(it.unit?.nameVI || '')} (${Number(it.unit?.cost || 1)}v • ${escapeHtml(it.badgeText || '')})</span>`)
    .join('');

  return `
    <div class="card">
      <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:4px;">
        <strong>Đội hình Lv${Number(step.targetLevel ?? selectedLv)} (${positions.length} tướng)</strong>
        <button id="btn-mirror" class="btn">⇄ Lật bên</button>
      </div>
      <div class="hex-board">${rowsHtml}</div>
    </div>
    <div class="card">
      <div style="margin-bottom:4px;color:var(--gold);font-weight:700;">Radar Mua & Giữ (Lv${Number(step.targetLevel ?? selectedLv)})</div>
      <div style="display:flex;flex-wrap:wrap;gap:4px;">${buyList || '<span style="color:var(--muted)">Đủ khung đội hình</span>'}</div>
    </div>`;
}

export function renderFlexDrawer(metaIndex, comp, entitlement) {
  if (!entitlement?.isProActive) {
    const left = Number(entitlement?.remainingTrialSessions ?? 0);
    return `
      <div class="card" style="text-align:center;padding:16px;">
        <div style="font-weight:700;color:var(--gold);margin-bottom:6px;">Xoay Bài Pro #1</div>
        <div style="color:var(--muted);margin-bottom:10px;">Khóa Pro — còn <b>${left}/3</b> lượt dùng thử 40 phút hôm nay.</div>
        <button id="btn-start-trial" class="btn primary" ${left <= 0 ? 'disabled' : ''}>Dùng thử 1 trận (40m)</button>
      </div>`;
  }
  const ranked = rankFlexComps({ metaIndex, componentsVI: ['Kiếm B.F.', 'Gậy Quá Khổ'], limit: 4 });
  return ranked
    .map(
      (r) => `<div class="card" style="display:flex;justify-content:space-between;align-items:center;">
        <div><b>${escapeHtml(r.comp.title)}</b> <span class="badge tier-a">${Number(r.matchScore)}đ</span>
        <div style="color:var(--muted);font-size:10px;">${escapeHtml(r.reasonVI)}</div></div>
        <button class="btn" data-pin-id="${escapeHtml(r.comp.id)}">Ghim</button>
      </div>`
    )
    .join('') || '<div class="card">Chưa có gợi ý xoay bài phù hợp.</div>';
}

export function renderPoolDrawer(metaIndex, comp, selectedLv, entitlement) {
  if (!entitlement?.isProActive) return renderFlexDrawer(metaIndex, comp, entitlement);
  const carryApi = comp?.carries?.[0]?.unitApi || comp?.unitApis?.[0];
  const carry = metaIndex?.unitsByApi?.get(carryApi) || metaIndex?.snapshot?.units?.find((u) => u.cost === 4);
  const est = estimateRolldown({
    level: selectedLv,
    gold: 50,
    reserveFloor: 10,
    targetUnit: carry,
    metaIndex,
    ownedCopies: 1,
    contestedCopiesOut: 2
  });
  if (!est) return '<div class="card">Chưa đủ dữ liệu bể tướng cho chủ lực này.</div>';
  return `
    <div class="card">
      <div style="font-weight:700;color:var(--gold);margin-bottom:6px;">Toán Siêu Bội: ${escapeHtml(carry?.nameVI || 'Carry chính')}</div>
      <div>${escapeHtml(est.summaryVI)}</div>
      <div style="color:var(--muted);margin-top:4px;">Chạm 1 con: <b>${Number(est.hitOneProbPercent)}%</b> • Lên mốc: <b>${Number(est.hitTwoStarProbPercent)}%</b>${est.expectedGoldToHit != null ? ` • E[Gold] ~<b>${Number(est.expectedGoldToHit)}v</b>` : ''}</div>
    </div>`;
}

export function renderLobbyDrawer(sensor) {
  const opps = sensor?.opponents || [];
  if (!opps.length) return '<div class="card">Chờ LCU hoặc TFT.log phát hiện 7 đối thủ trong trận...</div>';
  const nextIds = new Set(nextLikelyOpponentIds(opps.map((o) => o.riotId), []));
  return opps
    .map(
      (o) => `<div class="card" style="display:flex;justify-content:space-between;align-items:center;">
        <span>${escapeHtml(o.riotId)}</span>
        ${nextIds.has(o.riotId) ? '<span class="badge tier-a">Sắp gặp</span>' : '<span class="badge">Đối thủ</span>'}
      </div>`
    )
    .join('');
}

export function renderPinDrawer(bundle, pinnedId) {
  return (bundle?.snapshot?.comps || []).slice(0, 12).map(
    (c) => `<div class="card" style="display:flex;justify-content:space-between;align-items:center;">
      <div><span class="badge ${c.tier === 'S' ? 'tier-s' : 'tier-a'}">${escapeHtml(c.tier)}</span> <b>${escapeHtml(c.title)}</b></div>
      <button class="btn ${c.id === pinnedId ? 'primary' : ''}" data-pin-id="${escapeHtml(c.id)}">${c.id === pinnedId ? 'Đang ghim' : 'Ghim'}</button>
    </div>`
  ).join('');
}

export function buildTeamCodeForComp(comp, metaIndex) {
  if (comp?.teamCode) return comp.teamCode;
  const lastStep = comp?.steps?.[comp.steps.length - 1];
  const apis = lastStep?.unitApis || comp?.unitApis || [];
  return encodeTeamCode(apis, metaIndex?.snapshot);
}

function costColor(cost) {
  return ({ 1: '#94a3b8', 2: '#34d399', 3: '#38bdf8', 4: '#c084fc', 5: '#f0b232' })[cost] || '#94a3b8';
}

export function escapeHtml(str) {
  return String(str || '').replace(/[&<>"']/g, (m) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[m]);
}
