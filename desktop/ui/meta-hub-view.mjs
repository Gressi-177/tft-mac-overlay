import { createMetaIndex, encodeTeamCode, rankFlexComps } from './vendor/tft-domain/index.mjs';
import { fetchCloudPlayerStats, formatErr, invokeCmd } from './ipc-bridge.mjs';

const state = { tab: 'meta', bundle: null, metaIndex: null, sensor: null, flags: null, entitlement: null };
const tabsEl = document.getElementById('hub-tabs');
const contentEl = document.getElementById('hub-content');

async function init() {
  const [bundle, sensor, flags, entitlement] = await Promise.all([
    invokeCmd('get_bootstrap_bundle'),
    invokeCmd('get_sensor_snapshot'),
    invokeCmd('get_overlay_flags'),
    invokeCmd('get_entitlement')
  ]);
  Object.assign(state, {
    bundle,
    sensor,
    flags,
    entitlement,
    metaIndex: createMetaIndex({
      snapshot: bundle.snapshot,
      curatedPlaybooks: bundle.curatedPlaybooks,
      academySeed: bundle.academy,
      extras: bundle.extras
    })
  });
  document.getElementById('btn-open-demo')?.addEventListener('click', () => invokeCmd('open_demo_simulator'));
  tabsEl.addEventListener('click', (ev) => {
    const btn = ev.target.closest('[data-tab]');
    if (!btn) return;
    state.tab = btn.dataset.tab;
    render();
  });
  contentEl.addEventListener('click', handleAction);
  render();
}

async function handleAction(ev) {
  const pin = ev.target.closest('[data-pin-comp]');
  if (pin) {
    const comp = state.bundle.snapshot.comps.find((c) => c.id === pin.dataset.pinComp);
    const apis = comp?.steps?.at(-1)?.unitApis || comp?.unitApis || [];
    const code = comp?.teamCode || encodeTeamCode(apis, state.metaIndex.snapshot);
    await invokeCmd('set_pinned_comp', { compId: comp?.id || null, teamCode: code });
    document.getElementById('hub-status').textContent = `Đã ghim ${comp?.title || ''}`;
    return;
  }
  if (ev.target.id === 'btn-activate-key') {
    const key = document.getElementById('lic-key-input')?.value || '';
    const srv = document.getElementById('lic-srv-input')?.value || state.flags?.serverUrl;
    try {
      await invokeCmd('activate_pro_license', { licenseKey: key, serverUrl: srv });
      state.entitlement = await invokeCmd('get_entitlement');
      render();
    } catch (err) {
      document.getElementById('lic-msg').textContent = String(err);
    }
  } else if (ev.target.id === 'btn-hub-trial') {
    state.entitlement = await invokeCmd('start_pro_trial');
    render();
  } else if (ev.target.id === 'btn-lookup-player') {
    const rid = document.getElementById('lookup-riot-id')?.value?.trim();
    const out = document.getElementById('lookup-result');
    if (rid && out) {
      out.textContent = 'Đang tải...';
      const data = await fetchCloudPlayerStats(state.flags?.serverUrl, rid, state.sensor?.region || 'VN2');
      out.textContent = data ? JSON.stringify(data, null, 2).slice(0, 800) : 'Không tìm thấy hoặc server offline.';
    }
  }
}

function render() {
  for (const el of tabsEl.querySelectorAll('[data-tab]')) el.classList.toggle('active', el.dataset.tab === state.tab);
  const badge = document.getElementById('hub-license-badge');
  badge.textContent = state.entitlement?.isProActive ? 'PRO ACTIVE' : `Free (${Number(state.entitlement?.remainingTrialSessions ?? 0)}/3)`;
  badge.className = `badge ${state.entitlement?.isProActive ? 'ok' : ''}`;

  const renderers = {
    meta: renderMeta,
    builder: renderBuilder,
    units: renderUnits,
    items: renderItems,
    augments: renderAugments,
    flex: renderFlex,
    gpi: renderGpi,
    license: renderLicense,
    lookup: renderLookup
  };
  contentEl.innerHTML = (renderers[state.tab] || renderMeta)();
}

const esc = (s) => String(s || '').replace(/[&<>"']/g, (m) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[m]);
const renderMeta = () => (state.bundle?.snapshot?.comps || []).slice(0, 24).map((c) => `
  <div class="card" style="display:flex;justify-content:space-between;align-items:center;">
    <div><span class="badge ${c.tier === 'S' ? 'tier-s' : 'tier-a'}">${esc(c.tier)}</span> <b>${esc(c.title)}</b>
    <div style="color:var(--muted);font-size:11px;">Avg #${Number(c.avgPlacement || 0).toFixed(2)} • Top4 ${Number(c.top4Rate || 0).toFixed(1)}%</div></div>
    <button class="btn primary" data-pin-comp="${esc(c.id)}">Ghim vào Overlay</button>
  </div>`).join('');

const renderBuilder = () => {
  const pbList = state.bundle?.userPlaybooks || [];
  return `<div class="card"><b>Sổ tay Bài tủ (${pbList.length})</b><div style="color:var(--muted);margin-top:4px;">Hỗ trợ import trực tiếp từ Web Team Builder via <code>tftoverlay://import</code>.</div></div>` +
    pbList.slice(0, 12).map((p) => `<div class="card"><b>${esc(p.title)}</b> • ${esc(p.playstyle || 'Standard')}</div>`).join('');
};

const renderUnits = () => (state.bundle?.snapshot?.units || []).slice(0, 30).map((u) => `
  <div class="card" style="display:flex;justify-content:space-between;"><span><b>${esc(u.nameVI || u.nameVi)}</b> (${Number(u.cost || 1)}v)</span><span>Avg #${Number(u.avgPlacement || 0).toFixed(2)}</span></div>`).join('');

const renderItems = () => (state.bundle?.snapshot?.items || []).slice(0, 30).map((i) => `
  <div class="card" style="display:flex;justify-content:space-between;"><span><b>${esc(i.nameVI || i.nameVi)}</b> (${esc(i.category)})</span><span class="badge">${esc(i.tier)}</span></div>`).join('');

const renderAugments = () => (state.bundle?.snapshot?.augments || []).slice(0, 30).map((a) => `
  <div class="card" style="display:flex;justify-content:space-between;"><span><b>${esc(a.nameVI || a.nameVi)}</b> (${esc(a.rarity)})</span><span class="badge">${esc(a.tier)}</span></div>`).join('');

const renderFlex = () => rankFlexComps({ metaIndex: state.metaIndex, componentsVI: ['Kiếm B.F.', 'Gậy Quá Khổ'], limit: 6 }).map((r) => `
  <div class="card" style="display:flex;justify-content:space-between;align-items:center;"><div><b>${esc(r.comp.title)}</b><div style="color:var(--muted);">${esc(r.reasonVI)}</div></div><button class="btn" data-pin-comp="${esc(r.comp.id)}">Ghim</button></div>`).join('');

const renderGpi = () => {
  const hist = state.bundle?.matchHistory || [];
  return hist.length ? hist.map((m) => `<div class="card">Hạng #${Number(m.placement || 0)} • GPI ${Number(m.gpiOverall || 0).toFixed(1)}</div>`).join('') : '<div class="card">Chưa có lịch sử GPI — sẽ tự động phân tích khi kết thúc trận LCU / TFTEoGStats.</div>';
};

const renderLicense = () => `
  <div class="card" style="display:flex;flex-direction:column;gap:8px;max-width:520px;">
    <b>Kích hoạt TFTOverlay Pro (Windows/macOS)</b>
    <div style="font-size:11px;color:var(--muted);">Hardware ID: <code>${esc(state.flags?.hardwareId)}</code></div>
    <input id="lic-srv-input" class="input-field" value="${esc(state.flags?.serverUrl || 'http://127.0.0.1:4310')}" />
    <input id="lic-key-input" class="input-field" placeholder="TFTP-XXXX-XXXX-XXXX-XXXX" />
    <div style="display:flex;gap:8px;">
      <button id="btn-activate-key" class="btn primary">Kích hoạt Key</button>
      <button id="btn-hub-trial" class="btn">Dùng thử 1 trận (${Number(state.entitlement?.remainingTrialSessions ?? 0)}/3)</button>
    </div>
    <div id="lic-msg" style="color:var(--gold);font-size:11px;"></div>
  </div>`;

const renderLookup = () => `
  <div class="card" style="display:flex;gap:8px;align-items:center;">
    <input id="lookup-riot-id" class="input-field" placeholder="Tên#TAG (VD: Challenger#VN2)" value="${esc(state.sensor?.selfRiotId || '')}" />
    <button id="btn-lookup-player" class="btn primary">Tra cứu</button>
  </div>
  <pre id="lookup-result" class="card" style="white-space:pre-wrap;color:var(--muted);"></pre>`;

init().catch((err) => { contentEl.innerHTML = `<div class="warning-banner">${esc(formatErr(err))}</div>`; });
