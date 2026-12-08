import { createMetaIndex, evaluateCoachRecommendation, parseObservations } from './vendor/tft-domain/index.mjs';
import { formatErr, invokeCmd, listenEvent, startWindowDrag } from './ipc-bridge.mjs';
import { buildTeamCodeForComp, escapeHtml, renderBoardDrawer, renderCompactStrip, resolveActiveComp, resolvePlaybookForComp, resolveStepForLevel } from './top-dock-board.mjs';
import { renderItemsCarouselDrawer, renderPillHeader, renderTacticalHeader } from './top-dock-chrome.mjs';
import { renderFlexDrawer, renderLobbyDrawer, renderPoolDrawer } from './top-dock-tools.mjs';

const rootEl = document.getElementById('dock-root');
const isMatchActive = (phase) => phase === 'InProgress' || phase === 'GameStart';

const state = {
  bundle: null, metaIndex: null, sensor: null, entitlement: null, pinnedCompId: null,
  selectedLv: 8, lastOcrLv: null, layoutMode: 'pill', activeDrawer: null, wasMatchActive: false,
  mirrored: false, ghostMode: false, telemetry: null, coach: null, dismissedAugKey: null,
  shopApis: new Set(), ownedApis: new Set(), craftedKeys: new Set(),
  flexComponents: ['Kiếm B.F.', 'Gậy Quá Khổ'],
  pool: { unitApi: null, gold: 50, owned: 1, out: 0, goldFromOcr: true },
  lastBoundsKey: ''
};

async function init() {
  if (new URLSearchParams(location.search).get('mode') === 'ar-placeholder') { document.body.innerHTML = ''; return; }
  const [bundle, sensor, flags, entitlement] = await Promise.all([
    invokeCmd('get_bootstrap_bundle'), invokeCmd('get_sensor_snapshot'),
    invokeCmd('get_overlay_flags'), invokeCmd('get_entitlement')
  ]);
  state.bundle = bundle;
  state.metaIndex = createMetaIndex({ snapshot: bundle.snapshot, curatedPlaybooks: bundle.curatedPlaybooks, academySeed: bundle.academy, extras: bundle.extras });
  state.sensor = sensor;
  state.entitlement = entitlement;
  state.ghostMode = Boolean(flags.ghostMode);
  state.pinnedCompId = flags.pinnedCompId || bundle.snapshot?.comps?.[0]?.id || null;
  state.wasMatchActive = isMatchActive(sensor?.phase);
  state.layoutMode = state.wasMatchActive ? 'bar' : 'pill';

  bindRootInteractions();
  bindEvents();
  renderAll();
  const active = resolveActiveComp(state.bundle, state.pinnedCompId);
  invokeCmd('report_ui_boot', { ok: true, detail: active?.title || 'ready' }).catch(() => {});
}

function toggleSet(set, key) { if (set.has(key)) set.delete(key); else set.add(key); }

function bindRootInteractions() {
  rootEl.addEventListener('mousedown', (ev) => {
    if (ev.button !== 0 || ev.target.closest('button, select, input, [data-no-drag]')) return;
    if (ev.target.closest('[data-drag-region]')) invokeCmd('start_top_dock_drag').catch(() => startWindowDrag());
  });

  rootEl.addEventListener('click', async (ev) => {
    const t = ev.target;
    if (t.closest('#btn-toggle-pill')) {
      state.layoutMode = state.layoutMode === 'pill' ? 'bar' : 'pill';
      if (state.layoutMode === 'pill') state.activeDrawer = null;
      return renderAll();
    }
    if (t.closest('#btn-copy-code')) {
      const code = buildTeamCodeForComp(resolveActiveComp(state.bundle, state.pinnedCompId), state.metaIndex);
      if (code) {
        await invokeCmd('copy_to_clipboard', { text: code });
        const btn = t.closest('#btn-copy-code');
        btn.textContent = '✓ Đã chép';
        setTimeout(() => { btn.textContent = 'Chép mã'; }, 1200);
      }
      return;
    }
    if (t.closest('#btn-hub')) return invokeCmd('open_meta_hub');
    if (t.closest('#btn-palette')) return invokeCmd('open_quick_palette').catch(() => {});
    if (t.closest('#btn-mirror')) { state.mirrored = !state.mirrored; return renderAll(); }
    if (t.closest('#btn-dismiss-aug')) { state.dismissedAugKey = state.telemetry?.stage?.label || 'aug'; return renderAll(); }
    if (t.closest('#btn-start-trial')) { state.entitlement = await invokeCmd('start_pro_trial'); return renderAll(); }
    if (t.closest('#btn-clear-comps')) { state.flexComponents = []; return renderAll(); }

    const lvBtn = t.closest('[data-lv]');
    if (lvBtn) { state.selectedLv = Number(lvBtn.dataset.lv); return renderAll(); }
    const tabBtn = t.closest('[data-drawer]');
    if (tabBtn) {
      state.activeDrawer = state.activeDrawer === tabBtn.dataset.drawer ? null : tabBtn.dataset.drawer;
      state.layoutMode = state.activeDrawer ? 'drawer' : 'bar';
      return renderAll();
    }
    const ownedEl = t.closest('[data-toggle-owned]');
    if (ownedEl) { toggleSet(state.ownedApis, ownedEl.dataset.toggleOwned); return renderAll(); }
    const itemBtn = t.closest('[data-toggle-item]');
    if (itemBtn) { toggleSet(state.craftedKeys, itemBtn.dataset.toggleItem); return renderAll(); }
    const addComp = t.closest('[data-add-comp]');
    if (addComp && state.flexComponents.length < 8) { state.flexComponents.push(addComp.dataset.addComp); return renderAll(); }
    const remComp = t.closest('[data-rem-comp]');
    if (remComp) { state.flexComponents.splice(Number(remComp.dataset.remComp), 1); return renderAll(); }
    const poolUnit = t.closest('[data-pool-unit]');
    if (poolUnit) { state.pool.unitApi = poolUnit.dataset.poolUnit; return renderAll(); }
    const poolAdj = t.closest('[data-pool-adj]');
    if (poolAdj) {
      const [field, delta] = poolAdj.dataset.poolAdj.split(':');
      if (field === 'gold') { state.pool.goldFromOcr = false; state.pool.gold = Math.max(0, Math.min(200, state.pool.gold + Number(delta))); }
      if (field === 'owned') state.pool.owned = Math.max(0, Math.min(8, state.pool.owned + Number(delta)));
      if (field === 'out') state.pool.out = Math.max(0, Math.min(20, state.pool.out + Number(delta)));
      return renderAll();
    }
    const pinBtn = t.closest('[data-pin-id]');
    if (pinBtn) {
      state.pinnedCompId = pinBtn.dataset.pinId;
      state.pool.unitApi = null;
      const comp = resolveActiveComp(state.bundle, state.pinnedCompId);
      await invokeCmd('set_pinned_comp', { compId: state.pinnedCompId, teamCode: buildTeamCodeForComp(comp, state.metaIndex) });
      return renderAll();
    }
  });
}

function bindEvents() {
  listenEvent('riot-sensor-update', (sensor) => {
    state.sensor = sensor;
    const activeNow = isMatchActive(sensor?.phase);
    if (activeNow && !state.wasMatchActive) { state.layoutMode = 'bar'; state.activeDrawer = null; }
    else if (!activeNow && state.wasMatchActive) { state.layoutMode = 'pill'; state.activeDrawer = null; state.shopApis.clear(); }
    state.wasMatchActive = activeNow;
    renderAll();
  });

  listenEvent('vision-scan-update', (payload) => {
    if (!state.metaIndex || !payload?.observations || payload.skippedOcr) return;
    const tele = parseObservations(state.metaIndex, payload.observations, payload.sourceName || 'live');
    state.telemetry = tele;
    state.shopApis = new Set((tele.shopUnits || []).map((u) => u.apiName));
    if (tele.level >= 4 && tele.level <= 10 && tele.level !== state.lastOcrLv) {
      state.lastOcrLv = tele.level;
      state.selectedLv = Math.min(9, tele.level);
    }
    if (tele.gold != null && state.pool.goldFromOcr) state.pool.gold = tele.gold;
    const comp = resolveActiveComp(state.bundle, state.pinnedCompId);
    state.coach = evaluateCoachRecommendation({ metaIndex: state.metaIndex, telemetry: tele, playbook: resolvePlaybookForComp(state.bundle, comp, state.pinnedCompId) });
    renderAll();
  });

  listenEvent('deep-link-received', async (p) => {
    if (p?.compId) state.pinnedCompId = p.compId;
    if (p?.playbook) state.bundle = await invokeCmd('get_bootstrap_bundle');
    renderAll();
  });
  listenEvent('pinned-comp-changed', (p) => { if (p?.compId) { state.pinnedCompId = p.compId; renderAll(); } });
  listenEvent('ghost-mode-changed', (p) => { state.ghostMode = Boolean(p?.enabled); renderAll(); });
}

function syncBounds(hasAugBanner) {
  const [w, h] = state.layoutMode === 'pill' ? [360, 40] : (state.layoutMode === 'drawer' ? [468, 476] : [468, hasAugBanner ? 196 : 168]);
  const key = `${w}x${h}`;
  if (key !== state.lastBoundsKey) {
    state.lastBoundsKey = key;
    invokeCmd('set_top_dock_bounds', { width: w, height: h }).catch(() => {});
  }
}

function renderAll() {
  const comp = resolveActiveComp(state.bundle, state.pinnedCompId);
  const playbook = resolvePlaybookForComp(state.bundle, comp, state.pinnedCompId);
  const { step } = resolveStepForLevel(playbook, state.selectedLv);
  const primaryApi = playbook.carries?.[0]?.unitApi || step.unitApis?.[0] || '';

  if (state.layoutMode === 'pill') {
    syncBounds(false);
    rootEl.innerHTML = renderPillHeader({ comp, sensor: state.sensor, ghostMode: state.ghostMode });
    return;
  }

  const topAug = state.coach?.augmentAdvices?.[0];
  const augKey = state.telemetry?.stage?.label || 'aug';
  const augmentBanner = (topAug && state.dismissedAugKey !== augKey)
    ? `Lõi #1: ${topAug.augment?.nameVI || topAug.augment?.apiName || ''} (${topAug.verdictVI || 'Nên chọn'})` : null;

  syncBounds(Boolean(augmentBanner));
  const warnHtml = state.sensor?.exclusiveFullscreenWarning
    ? '<div class="warning-banner" style="margin:5px 9px 0;">Game đang ở Fullscreen độc quyền — hãy chuyển sang <b>Toàn màn hình</b> chuẩn.</div>' : '';
  const stripHtml = renderCompactStrip({
    playbook, step, metaIndex: state.metaIndex, selectedLv: state.selectedLv, liveLv: state.lastOcrLv,
    activeDrawer: state.activeDrawer, shopApis: state.shopApis, ownedApis: state.ownedApis, augmentBanner
  });

  let drawerHtml = '';
  if (state.layoutMode === 'drawer' && state.activeDrawer) {
    try {
      if (state.activeDrawer === 'board') drawerHtml = renderBoardDrawer(state.bundle, comp, state.metaIndex, state.selectedLv, state.mirrored, state.pinnedCompId, state.shopApis, state.ownedApis);
      else if (state.activeDrawer === 'items') drawerHtml = renderItemsCarouselDrawer(playbook, step, comp, state.metaIndex, state.craftedKeys);
      else if (state.activeDrawer === 'flex') drawerHtml = renderFlexDrawer(state.metaIndex, comp, state.entitlement, state.flexComponents);
      else if (state.activeDrawer === 'pool') drawerHtml = renderPoolDrawer(state.metaIndex, comp, state.selectedLv, state.entitlement, state.pool);
      else drawerHtml = renderLobbyDrawer(state.sensor, state.bundle, state.pinnedCompId, state.metaIndex);
    } catch (err) {
      drawerHtml = `<div class="warning-banner">Lỗi hiển thị tab: ${escapeHtml(formatErr(err))}</div>`;
    }
  }

  rootEl.innerHTML = `${renderTacticalHeader({ comp, primaryApi, sensor: state.sensor, telemetry: state.telemetry, ghostMode: state.ghostMode })}${warnHtml}${stripHtml}${drawerHtml ? `<div class="scroll-body">${drawerHtml}</div>` : ''}`;
}

init().catch((err) => {
  const msg = formatErr(err);
  rootEl.innerHTML = `<div class="warning-banner" style="margin:8px;">Lỗi khởi tạo: ${escapeHtml(msg)}</div>`;
  invokeCmd('report_ui_boot', { ok: false, detail: msg }).catch(() => {});
});
