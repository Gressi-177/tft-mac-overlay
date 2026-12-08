import {
  COMPONENT_NAME_MAP,
  estimateRolldown,
  nextLikelyOpponentIds,
  rankFlexComps
} from './vendor/tft-domain/index.mjs';
import { escapeHtml, renderItemImg, renderUnitTile } from './ui-icons.mjs';

function renderProTrialGate(entitlement, title) {
  const left = Number(entitlement?.remainingTrialSessions ?? 0);
  return `<div class="card" style="text-align:center;padding:14px;">
    <div style="font-weight:700;color:var(--gold);margin-bottom:5px;">${escapeHtml(title)}</div>
    <div style="color:var(--muted);margin-bottom:9px;">Mở khóa Pro — còn <b>${left}/3</b> lượt dùng thử 40 phút hôm nay.</div>
    <button id="btn-start-trial" class="btn primary" ${left <= 0 ? 'disabled' : ''}>Dùng thử 1 trận (40m)</button>
  </div>`;
}

export function renderFlexDrawer(metaIndex, comp, entitlement, selectedComponents = []) {
  if (!entitlement?.isProActive) return renderProTrialGate(entitlement, 'Xoay Bài Pro — Chọn Mảnh Đồ Thực Tế');

  const pickerHtml = COMPONENT_NAME_MAP.map((c) => `
    <button class="comp-pick-btn" data-add-comp="${escapeHtml(c.nameVI)}" title="Thêm ${escapeHtml(c.nameVI)}">
      ${renderItemImg(metaIndex, c.nameVI, 14)}<span>${escapeHtml(c.shortLabel)}</span>
    </button>`).join('');

  const selectedHtml = selectedComponents.length
    ? selectedComponents.map((name, idx) => `<button class="badge tier-a" data-rem-comp="${idx}" title="Bấm để bỏ">${renderItemImg(metaIndex, name, 12)} ${escapeHtml(name)} ×</button>`).join('')
      + '<button class="btn icon-sm" id="btn-clear-comps">Xoá hết</button>'
    : '<span class="sub-tele">Chọn 2–4 mảnh đồ đang rớt trên sân để chấm điểm bài xoay.</span>';

  const ranked = selectedComponents.length
    ? rankFlexComps({ metaIndex, componentsVI: selectedComponents, limit: 4 })
    : rankFlexComps({ metaIndex, componentsVI: ['Kiếm B.F.', 'Gậy Quá Khổ'], limit: 4 });

  const resultsHtml = ranked.map((r) => {
    const carryApi = r.comp.carries?.[0]?.unitApi || r.comp.unitApis?.[0];
    const carryUnit = metaIndex?.unitsByApi?.get(carryApi);
    return `<div class="card" style="display:flex;justify-content:space-between;align-items:center;gap:8px;">
      ${renderUnitTile({ unit: carryUnit, apiName: carryApi, metaIndex, size: 32, showName: false })}
      <div style="flex:1;min-width:0;">
        <div><b>${escapeHtml(r.comp.title)}</b> <span class="badge tier-a">${Number(r.matchScore)}đ</span></div>
        <div class="sub-tele" style="white-space:normal;">${escapeHtml(r.reasonVI)}</div>
      </div>
      <button class="btn primary" data-pin-id="${escapeHtml(r.comp.id)}">Ghim</button>
    </div>`;
  }).join('');

  return `<div class="card">
      <div style="color:var(--gold);font-weight:700;">Mảnh trang bị đang có (${selectedComponents.length})</div>
      <div style="display:flex;flex-wrap:wrap;gap:4px;margin-top:5px;">${selectedHtml}</div>
      <div class="comp-picker-grid">${pickerHtml}</div>
    </div>
    ${resultsHtml || '<div class="card">Chưa có gợi ý xoay bài phù hợp.</div>'}`;
}

export function renderPoolDrawer(metaIndex, comp, selectedLv, entitlement, poolOpts = {}) {
  if (!entitlement?.isProActive) return renderProTrialGate(entitlement, 'Toán Siêu Bội — Bể Tướng Thực Chiến');

  const compApis = [...new Set([
    ...(comp?.carries || []).map((c) => c.unitApi),
    ...(comp?.steps?.at(-1)?.unitApis || comp?.unitApis || [])
  ])].filter(Boolean).slice(0, 7);

  const targetApi = (poolOpts.unitApi && compApis.includes(poolOpts.unitApi))
    ? poolOpts.unitApi
    : (compApis[0] || metaIndex?.snapshot?.units?.find((u) => u.cost === 4)?.apiName);
  const carry = metaIndex?.unitsByApi?.get(targetApi) || metaIndex?.snapshot?.units?.find((u) => u.cost === 4);

  const gold = Math.max(0, Math.min(200, Number(poolOpts.gold ?? 50)));
  const owned = Math.max(0, Math.min(8, Number(poolOpts.owned ?? 1)));
  const out = Math.max(0, Math.min(20, Number(poolOpts.out ?? 0)));
  const reserveFloor = Number(poolOpts.reserveFloor ?? 10);

  const unitBtns = compApis.map((api) => {
    const u = metaIndex?.unitsByApi?.get(api);
    return `<button class="btn ${api === targetApi ? 'primary' : ''}" data-pool-unit="${escapeHtml(api)}">${escapeHtml(u?.nameVI || api)} (${Number(u?.cost || 1)}v)</button>`;
  }).join('');

  const est = estimateRolldown({
    level: selectedLv,
    gold,
    reserveFloor,
    targetUnit: carry,
    metaIndex,
    ownedCopies: owned,
    contestedCopiesOut: out
  });

  const statHtml = est
    ? `<div class="card">
        <div style="display:flex;align-items:center;gap:8px;margin-bottom:6px;">
          ${renderUnitTile({ unit: carry, apiName: targetApi, metaIndex, size: 34, showName: false })}
          <div>
            <div style="font-weight:700;color:var(--gold);">Toán Siêu Bội: ${escapeHtml(carry?.nameVI || 'Carry')} (Lv${selectedLv})</div>
            <div class="sub-tele">${escapeHtml(est.summaryVI)}</div>
          </div>
        </div>
        <div style="display:flex;flex-wrap:wrap;gap:6px;font-size:11px;">
          <span class="badge ok">Chạm ≥1: ${Number(est.hitOneProbPercent)}%</span>
          <span class="badge tier-a">Lên mốc: ${Number(est.hitTwoStarProbPercent)}%</span>
          ${est.expectedGoldToHit != null ? `<span class="badge">E[Vàng] ~${Number(est.expectedGoldToHit)}v</span>` : ''}
        </div>
      </div>`
    : '<div class="card">Chưa đủ dữ liệu bể tướng cho vị tướng này.</div>';

  return `<div class="card" style="display:flex;flex-direction:column;gap:6px;">
      <div style="display:flex;flex-wrap:wrap;gap:4px;">${unitBtns}</div>
      <div style="display:flex;flex-wrap:wrap;gap:8px;align-items:center;justify-content:space-between;">
        <span class="stepper-ctrl">Vàng: <button data-pool-adj="gold:-10">-</button><b>${gold}v</b><button data-pool-adj="gold:+10">+</button></span>
        <span class="stepper-ctrl">Đã có: <button data-pool-adj="owned:-1">-</button><b>${owned}</b><button data-pool-adj="owned:+1">+</button></span>
        <span class="stepper-ctrl">Bị tranh: <button data-pool-adj="out:-1">-</button><b>${out}</b><button data-pool-adj="out:+1">+</button></span>
      </div>
    </div>
    ${statHtml}`;
}

export function renderLobbyDrawer(sensor, bundle, pinnedCompId, metaIndex) {
  const opps = sensor?.opponents || [];
  const nextIds = new Set(nextLikelyOpponentIds(opps.map((o) => o.riotId), []));
  const lobbyHtml = opps.length
    ? `<div class="card"><div style="color:var(--gold);font-weight:700;margin-bottom:5px;">7 Đối thủ trong trận (${opps.length})</div>
        <div style="display:flex;flex-direction:column;gap:4px;">${opps.map((o) => `<div style="display:flex;justify-content:space-between;align-items:center;">
          <span>${escapeHtml(o.riotId)}</span>
          ${nextIds.has(o.riotId) ? '<span class="badge tier-a">Sắp gặp</span>' : '<span class="badge">Đối thủ</span>'}
        </div>`).join('')}</div></div>`
    : `<div class="card"><div class="sub-tele">Chờ vào trận (tự đọc 7 đối thủ từ TFT.log / LCU). Hiện tại: <b>${escapeHtml(sensor?.phase || 'Idle')}</b></div></div>`;

  const compsHtml = (bundle?.snapshot?.comps || []).slice(0, 12).map((c) => {
    const carryApi = c.carries?.[0]?.unitApi || c.unitApis?.[0];
    const carryUnit = metaIndex?.unitsByApi?.get(carryApi);
    return `<div class="card" style="display:flex;justify-content:space-between;align-items:center;gap:8px;">
      ${renderUnitTile({ unit: carryUnit, apiName: carryApi, metaIndex, size: 30, showName: false })}
      <div style="flex:1;min-width:0;">
        <span class="badge ${c.tier === 'S' ? 'tier-s' : 'tier-a'}">${escapeHtml(c.tier)}</span>
        <b style="margin-left:4px;">${escapeHtml(c.title)}</b>
        <div class="sub-tele">Avg #${Number(c.avgPlacement || 0).toFixed(2)} • Top4 ${Number(c.top4Rate || 0).toFixed(1)}%</div>
      </div>
      <button class="btn ${c.id === pinnedCompId ? 'primary' : ''}" data-pin-id="${escapeHtml(c.id)}">${c.id === pinnedCompId ? 'Đang ghim' : 'Ghim'}</button>
    </div>`;
  }).join('');

  return `${lobbyHtml}${compsHtml}`;
}
