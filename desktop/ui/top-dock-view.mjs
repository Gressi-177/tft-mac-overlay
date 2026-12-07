import { createMetaIndex } from './vendor/tft-domain/index.mjs';
import { formatErr, invokeCmd, listenEvent } from './ipc-bridge.mjs';
import {
  buildTeamCodeForComp,
  renderBoardDrawer,
  renderFlexDrawer,
  renderLobbyDrawer,
  renderPinDrawer,
  renderPoolDrawer,
  resolveActiveComp
} from './top-dock-board.mjs';

const state = {
  bundle: null,
  metaIndex: null,
  sensor: null,
  entitlement: null,
  pinnedCompId: null,
  selectedLv: 8,
  activeDrawer: 'board',
  mirrored: false,
  expanded: true
};

const qs = (id) => document.getElementById(id);

async function init() {
  if (new URLSearchParams(location.search).get('mode') === 'ar-placeholder') {
    document.body.innerHTML = '';
    return;
  }
  const [bundle, sensor, flags, entitlement] = await Promise.all([
    invokeCmd('get_bootstrap_bundle'),
    invokeCmd('get_sensor_snapshot'),
    invokeCmd('get_overlay_flags'),
    invokeCmd('get_entitlement')
  ]);
  state.bundle = bundle;
  state.metaIndex = createMetaIndex({
    snapshot: bundle.snapshot,
    curatedPlaybooks: bundle.curatedPlaybooks,
    academySeed: bundle.academy,
    extras: bundle.extras
  });
  state.sensor = sensor;
  state.entitlement = entitlement;
  state.pinnedCompId = flags.pinnedCompId || bundle.snapshot?.comps?.[0]?.id || null;

  bindStaticActions();
  bindEvents();
  renderAll();
  const active = resolveActiveComp(state.bundle, state.pinnedCompId);
  invokeCmd('report_ui_boot', { ok: true, detail: active?.title || 'ready' }).catch(() => {});
}

function bindStaticActions() {
  qs('btn-collapse').addEventListener('click', async () => {
    state.expanded = !state.expanded;
    qs('dock-body').style.display = state.expanded ? 'block' : 'none';
    qs('btn-collapse').textContent = state.expanded ? '▾' : '▸';
    await invokeCmd('set_top_dock_expanded', { expanded: state.expanded });
  });

  qs('btn-copy-code').addEventListener('click', async () => {
    const comp = resolveActiveComp(state.bundle, state.pinnedCompId);
    const code = buildTeamCodeForComp(comp, state.metaIndex);
    if (code) {
      await invokeCmd('copy_to_clipboard', { text: code });
      qs('btn-copy-code').textContent = 'Đã copy';
      setTimeout(() => { qs('btn-copy-code').textContent = 'Copy'; }, 1400);
    }
  });

  qs('btn-hub').addEventListener('click', () => invokeCmd('open_meta_hub'));
  qs('btn-palette').addEventListener('click', () => invokeCmd('open_quick_palette').catch(() => {}));

  qs('drawer-tabs').addEventListener('click', (ev) => {
    const btn = ev.target.closest('[data-drawer]');
    if (!btn) return;
    state.activeDrawer = btn.dataset.drawer;
    renderAll();
  });

  qs('stage-stepper').addEventListener('click', (ev) => {
    const btn = ev.target.closest('[data-lv]');
    if (!btn) return;
    state.selectedLv = Number(btn.dataset.lv);
    renderAll();
  });

  qs('drawer-content').addEventListener('click', async (ev) => {
    if (ev.target.id === 'btn-mirror') {
      state.mirrored = !state.mirrored;
      renderAll();
      return;
    }
    if (ev.target.id === 'btn-start-trial') {
      state.entitlement = await invokeCmd('start_pro_trial');
      renderAll();
      return;
    }
    const pinBtn = ev.target.closest('[data-pin-id]');
    if (pinBtn) {
      const comp = state.bundle.snapshot.comps.find((c) => c.id === pinBtn.dataset.pinId);
      state.pinnedCompId = pinBtn.dataset.pinId;
      const code = buildTeamCodeForComp(comp, state.metaIndex);
      await invokeCmd('set_pinned_comp', { compId: state.pinnedCompId, teamCode: code });
      renderAll();
    }
  });
}

function bindEvents() {
  listenEvent('riot-sensor-update', (sensor) => {
    state.sensor = sensor;
    renderAll();
  });
  listenEvent('deep-link-received', async (payload) => {
    if (payload?.compId) state.pinnedCompId = payload.compId;
    if (payload?.playbook) state.bundle = await invokeCmd('get_bootstrap_bundle');
    renderAll();
  });
  listenEvent('pinned-comp-changed', (payload) => {
    if (payload?.compId) {
      state.pinnedCompId = payload.compId;
      renderAll();
    }
  });
  listenEvent('ghost-mode-changed', (payload) => {
    qs('lcu-badge').textContent = payload?.enabled ? 'GHOST ON' : sensorLabel(state.sensor);
  });
}

function sensorLabel(sensor) {
  if (!sensor) return 'LCU: Chờ';
  return sensor.lcuConnected ? `LCU: ${sensor.phase}` : `${sensor.region} • Sẵn sàng`;
}

function renderAll() {
  const comp = resolveActiveComp(state.bundle, state.pinnedCompId);
  qs('comp-title').textContent = comp?.title || 'Chưa chọn bài';
  qs('comp-tier').textContent = comp?.tier || 'S';
  qs('comp-tier').className = `badge ${comp?.tier === 'S' ? 'tier-s' : 'tier-a'}`;
  qs('lcu-badge').textContent = sensorLabel(state.sensor);
  qs('lcu-badge').className = `badge ${state.sensor?.lcuConnected ? 'ok' : ''}`;
  qs('fullscreen-warn').style.display = state.sensor?.exclusiveFullscreenWarning ? 'block' : 'none';

  const levels = [4, 5, 6, 7, 8, 9];
  qs('stage-stepper').innerHTML = levels
    .map((lv) => `<button class="tab-btn ${lv === state.selectedLv ? 'active' : ''}" data-lv="${lv}">Lv${lv}</button>`)
    .join('');

  for (const el of qs('drawer-tabs').querySelectorAll('[data-drawer]')) {
    el.classList.toggle('active', el.dataset.drawer === state.activeDrawer);
  }

  let html = '';
  try {
    if (state.activeDrawer === 'board') html = renderBoardDrawer(state.bundle, comp, state.metaIndex, state.selectedLv, state.mirrored, state.pinnedCompId);
    else if (state.activeDrawer === 'flex') html = renderFlexDrawer(state.metaIndex, comp, state.entitlement);
    else if (state.activeDrawer === 'pool') html = renderPoolDrawer(state.metaIndex, comp, state.selectedLv, state.entitlement);
    else if (state.activeDrawer === 'lobby') html = renderLobbyDrawer(state.sensor);
    else html = renderPinDrawer(state.bundle, state.pinnedCompId);
  } catch (err) {
    const esc = (s) => String(s || '').replace(/[&<>"']/g, (m) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[m]);
    html = `<div class="warning-banner">Lỗi hiển thị tab: ${esc(formatErr(err))}</div>`;
  }

  qs('drawer-content').innerHTML = html;
}

init().catch((err) => {
  const esc = (s) => String(s || '').replace(/[&<>"']/g, (m) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[m]);
  const msg = formatErr(err);
  qs('drawer-content').innerHTML = `<div class="warning-banner">Lỗi khởi tạo: ${esc(msg)}</div>`;
  invokeCmd('report_ui_boot', { ok: false, detail: msg }).catch(() => {});
});
