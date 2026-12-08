import { COMPONENT_NAME_MAP } from './vendor/tft-domain/index.mjs';
import { cdnUnitSplashUrl, escapeHtml, renderItemImg, renderUnitTile, resolveItemRecord } from './ui-icons.mjs';

export function phaseLabelVI(sensor) {
  if (!sensor || !sensor.lcuConnected) return `${sensor?.region || 'VN2'} • Chờ mở ĐTCL`;
  const qMap = { 1100: 'Xếp Hạng', 1090: 'Thường', 1160: 'Cặp Đôi', 1130: 'Tocker' };
  const qName = qMap[sensor.queueId] ? ` ${qMap[sensor.queueId]}` : '';
  const map = {
    InProgress: `Trong trận${qName}`,
    GameStart: `Đang tải trận${qName}`,
    Matchmaking: `Đang tìm trận${qName}`,
    Lobby: `Sảnh${qName || ' ĐTCL'}`,
    Frontend: 'Sảnh ĐTCL',
    EndOfGame: 'Tổng kết trận'
  };
  return `${map[sensor.phase] || sensor.phase} (${sensor.region || 'VN2'})`;
}

export function renderPillHeader({ comp, sensor, ghostMode }) {
  const tierCls = comp?.tier === 'S' ? 'tier-s' : 'tier-a';
  const statusText = ghostMode ? 'GHOST ON' : phaseLabelVI(sensor);
  return `<div class="dock-header pill-mode" data-drag-region="true">
    <div class="header-left">
      <span class="badge ${tierCls}">${escapeHtml(comp?.tier || 'S')}</span>
      <strong class="comp-name" style="max-width:128px;">${escapeHtml(comp?.title || 'TFTOverlay')}</strong>
      <span class="badge ${sensor?.lcuConnected ? 'ok' : ''}">${escapeHtml(statusText)}</span>
    </div>
    <div class="header-actions" data-no-drag="true">
      <button id="btn-copy-code" class="btn primary">Chép mã</button>
      <button id="btn-hub" class="btn icon-sm" title="Meta Hub (Alt+M)">Hub</button>
      <button id="btn-toggle-pill" class="btn icon-sm" title="Mở thanh chiến thuật">▾</button>
    </div>
  </div>`;
}

export function renderTacticalHeader({ comp, primaryApi, sensor, telemetry, ghostMode }) {
  const tierCls = comp?.tier === 'S' ? 'tier-s' : 'tier-a';
  const teleLine = (telemetry?.stage || telemetry?.playerHP != null || telemetry?.gold != null)
    ? `<span class="live-dot"></span>${escapeHtml(telemetry.stage?.label || '')}${telemetry.playerHP != null ? ` · ${telemetry.playerHP}HP` : ''}${telemetry.gold != null ? ` · ${telemetry.gold}v` : ''}`
    : `<span class="live-dot" style="background:${sensor?.lcuConnected ? 'var(--emerald)' : 'var(--cyan)'}"></span>${escapeHtml(ghostMode ? 'GHOST ON (Alt+G)' : phaseLabelVI(sensor))}`;

  return `<div class="dock-header" data-drag-region="true">
    ${primaryApi ? `<img class="splash-bg" src="${cdnUnitSplashUrl(primaryApi)}" alt="" onerror="this.style.display='none'" />` : ''}
    <div class="header-left">
      <span class="badge ${tierCls}">${escapeHtml(comp?.tier || 'S')}</span>
      <div class="comp-meta">
        <strong class="comp-name">${escapeHtml(comp?.title || 'Chưa chọn bài')}</strong>
        <span class="sub-tele">${teleLine}</span>
      </div>
    </div>
    <div class="header-actions" data-no-drag="true">
      <button id="btn-copy-code" class="btn primary">Chép mã</button>
      <button id="btn-palette" class="btn icon-sm" title="Tìm nhanh Alt+K">🔍</button>
      <button id="btn-hub" class="btn icon-sm" title="Meta Hub Alt+M">Hub</button>
      <button id="btn-toggle-pill" class="btn icon-sm" title="Thu gọn thành thanh nhỏ">▴</button>
    </div>
  </div>`;
}

export function renderItemsCarouselDrawer(playbook, step, comp, metaIndex, craftedKeys = new Set()) {
  const holders = step?.itemHolders?.length
    ? step.itemHolders
    : (playbook?.carries || comp?.carries || []).map((c) => ({ holderApi: c.unitApi, itemsVI: c.itemsVI || [] }));

  const demand = new Map();
  const rowsHtml = holders.slice(0, 4).map((row) => {
    const unit = metaIndex?.unitsByApi?.get(row.holderApi);
    const itemsHtml = (row.itemsVI || []).slice(0, 3).map((itemName, idx) => {
      const key = `${row.holderApi}::${idx}::${itemName}`;
      const done = craftedKeys.has(key);
      const rec = resolveItemRecord(metaIndex, itemName);
      if (!done) for (const c of rec?.compositionVI || []) demand.set(c, (demand.get(c) || 0) + 1);
      const recipeHtml = (rec?.compositionVI || []).slice(0, 2).map((c) => renderItemImg(metaIndex, c, 12)).join('+');
      return `<button class="btn" data-toggle-item="${escapeHtml(key)}" style="display:inline-flex;align-items:center;gap:4px;opacity:${done ? '0.45' : '1'};border-color:${done ? 'var(--emerald)' : 'var(--border)'};">
        ${done ? '✓' : ''}${renderItemImg(metaIndex, itemName, 16)}<span>${escapeHtml(itemName)}</span>
        ${recipeHtml ? `<span style="display:inline-flex;align-items:center;gap:1px;opacity:.85;">(${recipeHtml})</span>` : ''}
      </button>`;
    }).join('');
    return `<div class="card" style="display:flex;gap:8px;align-items:center;">
      ${renderUnitTile({ unit, apiName: row.holderApi, metaIndex, size: 34, showName: true })}
      <div style="display:flex;flex-wrap:wrap;gap:4px;flex:1;">${itemsHtml}</div>
    </div>`;
  }).join('');

  const topCarousel = [...demand.entries()].sort((a, b) => b[1] - a[1]).slice(0, 4);
  const carouselChips = (topCarousel.length ? topCarousel : COMPONENT_NAME_MAP.slice(0, 4).map((c) => [c.nameVI, 1]))
    .map(([name, cnt]) => `<span class="badge tier-a">${renderItemImg(metaIndex, name, 14)} ${escapeHtml(name)} ×${cnt}</span>`)
    .join('');

  return `<div class="card">
      <div style="color:var(--gold);font-weight:700;margin-bottom:5px;">Ưu tiên Đi Chợ (Carousel)</div>
      <div style="display:flex;flex-wrap:wrap;gap:4px;">${carouselChips}</div>
    </div>
    ${rowsHtml || '<div class="card">Chưa có danh sách đồ chuẩn cho bài này.</div>'}`;
}
