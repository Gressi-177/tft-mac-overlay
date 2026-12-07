import {
  AUGMENT_SLOT_OFFSETS_1080,
  augmentCardBox,
  createMetaIndex,
  defaultCalibrationProfile,
  evaluateCoachRecommendation,
  hudScale,
  parseObservations,
  refineHudCalibration,
  resolutionKey,
  shopCardBox
} from './vendor/tft-domain/index.mjs';
import { formatErr, invokeCmd, listenEvent } from './ipc-bridge.mjs';

const canvas = document.getElementById('ar-canvas');
const toolbar = document.getElementById('cal-toolbar');

const state = {
  bundle: null,
  metaIndex: null,
  sensor: null,
  pinnedCompId: null,
  calibrationMode: false,
  profile: defaultCalibrationProfile(),
  lastResKey: '',
  lastMarkers: [],
  dragging: null
};

async function init() {
  const [bundle, sensor, flags] = await Promise.all([
    invokeCmd('get_bootstrap_bundle'),
    invokeCmd('get_sensor_snapshot'),
    invokeCmd('get_overlay_flags')
  ]);
  state.bundle = bundle;
  state.metaIndex = createMetaIndex({
    snapshot: bundle.snapshot,
    curatedPlaybooks: bundle.curatedPlaybooks,
    academySeed: bundle.academy,
    extras: bundle.extras
  });
  state.sensor = sensor;
  state.pinnedCompId = flags.pinnedCompId || bundle.curatedPlaybooks?.[0]?.id || bundle.snapshot?.comps?.[0]?.id || null;
  state.calibrationMode = Boolean(flags.calibrationMode);
  syncSavedProfileIfResChanged();

  listenEvent('vision-scan-update', handleVisionUpdate);
  listenEvent('riot-sensor-update', (s) => {
    state.sensor = s;
    if (!state.calibrationMode) syncSavedProfileIfResChanged();
  });
  listenEvent('pinned-comp-changed', (p) => { if (p?.compId) state.pinnedCompId = p.compId; });
  listenEvent('calibration-mode-changed', (p) => {
    state.calibrationMode = Boolean(p?.enabled);
    state.dragging = null;
    render();
  });

  document.getElementById('btn-cal-save').addEventListener('click', saveCalibration);
  document.getElementById('btn-cal-reset').addEventListener('click', () => {
    state.profile = defaultCalibrationProfile();
    render();
  });
  bindCalibrationDragOnce();
  render();
}

function currentResKey() {
  const w = state.sensor?.gameWindow?.width || window.innerWidth || 1920;
  const h = state.sensor?.gameWindow?.height || window.innerHeight || 1080;
  const uiScaleRatio = (Number(state.sensor?.uiScale) || 100) / 100;
  return resolutionKey(w, h, uiScaleRatio);
}

function syncSavedProfileIfResChanged() {
  const key = currentResKey();
  if (key === state.lastResKey) return;
  state.lastResKey = key;
  const saved = state.bundle?.calibrations?.[key];
  state.profile = saved && typeof saved === 'object'
    ? { ...defaultCalibrationProfile(), ...saved }
    : defaultCalibrationProfile();
}

function resolveActivePlaybook() {
  const list = [...(state.bundle?.userPlaybooks || []), ...(state.bundle?.curatedPlaybooks || [])];
  const direct = list.find((p) => p.id === state.pinnedCompId || p.linkedCompId === state.pinnedCompId);
  if (direct) return direct;
  const comp = (state.bundle?.snapshot?.comps || []).find((c) => c.id === state.pinnedCompId) || state.bundle?.snapshot?.comps?.[0];
  return {
    id: comp?.id || 'default',
    title: comp?.title || 'Meta Comp',
    playstyle: comp?.style || 'Fast 8',
    stages: (comp?.steps || []).map((s) => ({
      targetLevel: s.level || 8,
      unitApis: (s.board || []).map((b) => b.unitApi),
      rollTone: s.rollTone || 'standard'
    })),
    carries: comp?.carries || []
  };
}

async function handleVisionUpdate(payload) {
  if (!state.metaIndex || !payload?.observations || payload.skippedOcr || state.calibrationMode) return;
  const telemetry = parseObservations(state.metaIndex, payload.observations, payload.sourceName || 'live');
  telemetry.detectedShopBounds = payload.detectedShopBounds || null;
  state.profile = refineHudCalibration({
    profile: state.profile,
    telemetry,
    winW: payload.frameWidth || 1280,
    winH: payload.frameHeight || 720
  });
  const coach = evaluateCoachRecommendation({
    metaIndex: state.metaIndex,
    telemetry,
    playbook: resolveActivePlaybook()
  });
  state.lastMarkers = (coach.spatialMarkers || []).map((m) => ({
    normX: m.normX,
    name: m.augment?.nameVI || m.augment?.apiName || '',
    verdict: m.isTrap ? 'BẪY LÕI · NÉ NGAY' : (m.rank === 1 ? '#1 KHUYÊN CHỌN' : `#${m.rank} • ${m.statLine || ''}`),
    isTrap: Boolean(m.isTrap),
    isBest: m.rank === 1 && !m.isTrap
  }));
  await invokeCmd('set_augment_ar_active', { active: state.lastMarkers.length > 0 });
  render();
}

function render() {
  toolbar.style.display = state.calibrationMode ? 'flex' : 'none';
  const w = window.innerWidth || 1280;
  const h = window.innerHeight || 720;

  if (state.calibrationMode) {
    renderCalibrationBoxes(w, h);
    return;
  }
  canvas.innerHTML = state.lastMarkers
    .slice(0, 3)
    .map((item) => {
      const box = augmentCardBox({ normX: item.normX, winW: w, winH: h, profile: state.profile });
      const cls = item.isTrap ? 'trap' : (item.isBest ? 'pick' : '');
      return `<div class="ar-badge ${cls}" style="left:${box.badgeX}px;top:${Math.max(44, box.badgeY)}px;">
        <div style="font-size:10px;color:var(--gold);font-weight:700;">${esc(item.verdict)}</div>
        <div style="font-size:12px;font-weight:700;">${esc(item.name)}</div>
      </div>`;
    })
    .join('');
}

function renderCalibrationBoxes(w, h) {
  const scale = hudScale(w, h);
  let html = '';
  for (let i = 0; i < 3; i += 1) {
    const normX = (w * 0.5 + AUGMENT_SLOT_OFFSETS_1080[i] * scale) / Math.max(1, w);
    const b = augmentCardBox({ normX, winW: w, winH: h, profile: state.profile });
    html += `<div class="cal-box" data-cal="aug" style="left:${b.frameCenterX - b.frameWidth * 0.5}px;top:${b.frameCenterY - b.frameHeight * 0.5}px;width:${b.frameWidth}px;height:${b.frameHeight}px;">Lõi ${i + 1}</div>`;
  }
  for (let i = 0; i < 5; i += 1) {
    const b = shopCardBox({ slotIndex: i, winW: w, winH: h, profile: state.profile });
    html += `<div class="cal-box" data-cal="shop" style="left:${b.frameCenterX - b.frameWidth * 0.5}px;top:${b.frameCenterY - b.frameHeight * 0.5}px;width:${b.frameWidth}px;height:${b.frameHeight}px;">Shop ${i + 1}</div>`;
  }
  canvas.innerHTML = html;
}

function bindCalibrationDragOnce() {
  canvas.addEventListener('pointerdown', (ev) => {
    const box = ev.target.closest('[data-cal]');
    if (!box || !state.calibrationMode) return;
    state.dragging = { kind: box.dataset.cal, startY: ev.clientY, origShop: state.profile.shopOffsetY || 0, origAug: state.profile.augmentOffsetY || 0 };
  });
  window.addEventListener('pointermove', (ev) => {
    if (!state.dragging || !state.calibrationMode) return;
    const scale = Math.max(0.2, hudScale(window.innerWidth || 1280, window.innerHeight || 720));
    const dy1080 = (ev.clientY - state.dragging.startY) / scale;
    if (state.dragging.kind === 'shop') state.profile.shopOffsetY = Math.max(-160, Math.min(160, state.dragging.origShop + dy1080));
    else state.profile.augmentOffsetY = Math.max(-220, Math.min(220, state.dragging.origAug + dy1080));
    render();
  });
  window.addEventListener('pointerup', () => { state.dragging = null; });
}

async function saveCalibration() {
  const key = currentResKey();
  await invokeCmd('save_hud_calibration', { resolutionKey: key, profile: state.profile });
  toolbar.querySelector('.badge').textContent = `Đã lưu ${key}`;
}

const esc = (s) => String(s || '').replace(/[&<>"']/g, (m) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[m]);
init().catch((err) => { canvas.innerHTML = `<div class="warning-banner">${esc(formatErr(err))}</div>`; });
