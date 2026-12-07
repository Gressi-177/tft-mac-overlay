import {
  buildStageBuyPlan,
  estimateRolldown,
  rankFlexComps,
  nextLikelyOpponentIds,
  encodeTeamCode
} from './vendor/tft-domain/index.mjs';

export function resolveActiveComp(bundle, pinnedCompId) {
  const comps = bundle?.snapshot?.comps || [];
  const curated = bundle?.curatedPlaybooks || [];
  const byId = comps.find((c) => c.id === pinnedCompId);
  if (byId) return byId;
  const pb = curated.find((p) => p.id === pinnedCompId || p.linkedCompId === pinnedCompId);
  if (pb) {
    return comps.find((c) => c.id === pb.linkedCompId) || comps[0] || null;
  }
  return comps[0] || null;
}

export function renderBoardDrawer(comp, metaIndex, selectedLv, mirrored) {
  const steps = comp?.steps || [];
  const step = steps.find((s) => s.level === selectedLv) || steps[steps.length - 1];
  const board = step?.board || [];
  const grid = Array.from({ length: 4 }, () => Array(7).fill(null));
  for (const pos of board) {
    const row = Math.max(0, Math.min(3, Number(pos.row || 0)));
    const rawCol = Math.max(0, Math.min(6, Number(pos.col || 0)));
    const col = mirrored ? 6 - rawCol : rawCol;
    const unit = metaIndex?.unitByApi?.[pos.unitApi];
    grid[row][col] = {
      name: (unit?.nameVi || pos.unitApi || '').slice(0, 8),
      cost: unit?.cost || 1,
      star: pos.star || (pos.isCarry ? 2 : 1),
      carry: Boolean(pos.isCarry)
    };
  }

  const rowsHtml = grid
    .map((cells, r) => {
      const colsHtml = cells
        .map((cell) =>
          cell
            ? `<div class="hex-cell filled" style="border-color:${costColor(Number(cell.cost || 1))}"><span>${escapeHtml(cell.name)}</span>${Number(cell.star || 1) > 1 ? `<small style="color:var(--gold)">★${Number(cell.star)}</small>` : ''}</div>`
            : `<div class="hex-cell"></div>`
        )
        .join('');
      return `<div class="hex-row ${r % 2 === 1 ? 'odd' : ''}">${colsHtml}</div>`;
    })
    .join('');

  const buyPlan = buildStageBuyPlan(comp, selectedLv, metaIndex);
  const buyList = buyPlan.buyNowUnits
    .slice(0, 6)
    .map((u) => `<span class="badge">${escapeHtml(u.nameVi)} (${Number(u.cost || 1)}g)</span>`)
    .join('');

  return `
    <div class="card">
      <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:4px;">
        <strong>Đội hình Lv${step?.level || selectedLv} (${board.length} tướng)</strong>
        <button id="btn-mirror" class="btn">⇄ Lật bên</button>
      </div>
      <div class="hex-board">${rowsHtml}</div>
    </div>
    <div class="card">
      <div style="margin-bottom:4px;color:var(--gold);font-weight:700;">Radar Mua & Giữ (Stage ${selectedLv})</div>
      <div style="display:flex;flex-wrap:wrap;gap:4px;">${buyList || '<span class="muted">Đủ khung đội hình</span>'}</div>
    </div>`;
}

export function renderFlexDrawer(metaIndex, comp, entitlement) {
  if (!entitlement?.isProActive) {
    const left = entitlement?.remainingTrialSessions ?? 0;
    return `
      <div class="card" style="text-align:center;padding:16px;">
        <div style="font-weight:700;color:var(--gold);margin-bottom:6px;">Xoay Bài Pro #1</div>
        <div style="color:var(--muted);margin-bottom:10px;">Khóa Pro — còn <b>${left}/3</b> lượt dùng thử 40 phút hôm nay.</div>
        <button id="btn-start-trial" class="btn primary" ${left <= 0 ? 'disabled' : ''}>Dùng thử 1 trận (40m)</button>
      </div>`;
  }
  const carries = (comp?.carries || []).slice(0, 2).map((c) => c.unitApi);
  const ranked = rankFlexComps(metaIndex, { unitApis: carries, componentKeys: ['BF', 'ROD'] }, 4);
  const list = ranked
    .map(
      (r) => `<div class="card" style="display:flex;justify-content:space-between;align-items:center;">
        <div><b>${escapeHtml(r.comp.title)}</b><div style="color:var(--muted);font-size:10px;">${escapeHtml(r.reason)}</div></div>
        <button class="btn" data-pin-id="${escapeHtml(r.comp.id)}">Ghim</button>
      </div>`
    )
    .join('');
  return list || '<div class="card">Chưa có gợi ý xoay bài phù hợp.</div>';
}

export function renderPoolDrawer(metaIndex, comp, selectedLv, entitlement) {
  if (!entitlement?.isProActive) {
    return renderFlexDrawer(metaIndex, comp, entitlement);
  }
  const carryApi = comp?.carries?.[0]?.unitApi || comp?.steps?.[comp.steps.length - 1]?.board?.[0]?.unitApi;
  const carry = metaIndex?.unitByApi?.[carryApi];
  const est = estimateRolldown({
    level: selectedLv,
    unitCost: carry?.cost || 4,
    targetCopies: 3,
    ownedCopies: 1,
    contestedCopies: 2,
    sameCostDeadCopies: 4,
    availableGold: 40
  });
  return `
    <div class="card">
      <div style="font-weight:700;color:var(--gold);margin-bottom:6px;">Toán Siêu Bội: ${escapeHtml(carry?.nameVi || 'Carry chính')}</div>
      <div>Xác suất chạm mốc với 40v (Lv${selectedLv}): <b>${(est.hitProbability * 100).toFixed(1)}%</b></div>
      <div>Kỳ vọng vàng roll: <b>${est.expectedGold}v</b> (${est.expectedRolls} lượt roll)</div>
    </div>`;
}

export function renderLobbyDrawer(sensor) {
  const opps = sensor?.opponents || [];
  if (!opps.length) {
    return `<div class="card">Chờ LCU hoặc TFT.log phát hiện 7 đối thủ trong trận...</div>`;
  }
  const ids = opps.map((o) => o.riotId);
  const nextIds = new Set(nextLikelyOpponentIds(ids, []));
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
  const comps = (bundle?.snapshot?.comps || []).slice(0, 12);
  return comps
    .map(
      (c) => `<div class="card" style="display:flex;justify-content:space-between;align-items:center;">
        <div><span class="badge ${c.tier === 'S' ? 'tier-s' : 'tier-a'}">${escapeHtml(c.tier)}</span> <b>${escapeHtml(c.title)}</b></div>
        <button class="btn ${c.id === pinnedId ? 'primary' : ''}" data-pin-id="${escapeHtml(c.id)}">${c.id === pinnedId ? 'Đang ghim' : 'Ghim'}</button>
      </div>`
    )
    .join('');
}

export function buildTeamCodeForComp(comp, metaIndex) {
  const lastStep = comp?.steps?.[comp.steps.length - 1];
  const apis = (lastStep?.board || []).map((b) => b.unitApi);
  return encodeTeamCode(apis, metaIndex, comp?.teamCode);
}

function costColor(cost) {
  return ({ 1: '#94a3b8', 2: '#34d399', 3: '#38bdf8', 4: '#c084fc', 5: '#f0b232' })[cost] || '#94a3b8';
}

export function escapeHtml(str) {
  return String(str || '').replace(/[&<>"']/g, (m) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[m]);
}
