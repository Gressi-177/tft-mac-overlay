const state = {
  user: null,
  hasActivePro: false,
  plans: [],
  sandboxAllowed: true,
  activeView: 'comps',
  db: {
    tftSet: 'TFTSet19',
    totalMatchesAnalyzed: 1563682,
    counts: { comps: 0, units: 0, items: 0, augments: 0, artifacts: 0, encounters: 0 },
    components: [],
    comps: [],
    units: [],
    items: [],
    artifacts: [],
    augments: [],
    traits: [],
    encounters: [],
    cashoutTables: [],
    earlyOpeners: []
  },
  compFilters: { query: '', tier: 'all', style: 'all', dmg: 'all', trait: 'all', sort: 'avg' },
  expandedComps: new Map(), // compId -> stepIndex
  unitFilters: { query: '', cost: 'all', tier: 'all', sort: 'avg' },
  itemFilters: { query: '', component: 'all', category: 'all', mode: 'list' },
  augmentFilters: { query: '', rarity: 'all', round: 'all' },
  cashoutId: 'truedamage_bling',
  builder: {
    cells: new Map(), // "r-c" -> { apiName, star3, items: [] }
    selectedCellKey: null,
    paletteMode: 'units',
    paletteQuery: ''
  },
  flexComponents: [],
  flexHeldUnitApis: [],
  flexUnitQuery: '',
  flexSelectedCompId: null,
  smeechConfig: { lv: 9, mode: 'smeech', emblems: 0, maxCost: 5 },
  ornnView: { mode: 'artifacts', query: '', selectedId: null },
  authMode: 'register',
  pendingPlanIdAfterAuth: null,
  currentOrder: null
};

const VIEW_LABELS = {
  comps: 'Đội Hình Meta',
  openers: 'Giàn Trận Đầu Game (Stage 2)',
  builder: 'Tạo Đội Hình Lục Giác 4×7',
  flex: 'Gợi Ý Xoay Bài Pro (3 Cột)',
  smeech: 'Giải Bài Đa Tộc Hệ (Smeech & Jazz)',
  'ornn-aug': 'Đồ Tạo Tác Ornn & Lõi Meta',
  gpi: 'Phân Tích Phong Độ 5 Trục (GPI)',
  database: 'Thư Viện Mùa 19 & Ma Trận Đồ',
  mac: 'TFTOverlay macOS App',
  'mac-app': 'TFTOverlay macOS Native App',
  pricing: 'Nâng Cấp TFTOverlay Plus',
  account: 'Tài Khoản & Bản Quyền'
};

function esc(str) {
  return String(str ?? '')
    .replaceAll('&', '&amp;').replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&#39;');
}

function norm(str) {
  return String(str ?? '')
    .replaceAll('đ', 'd').replaceAll('Đ', 'd')
    .normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim();
}

function showToast(msg) {
  const el = document.getElementById('web-toast');
  el.textContent = msg;
  el.classList.remove('hidden');
  setTimeout(() => el.classList.add('hidden'), 2600);
}

async function api(url, opts = {}) {
  const res = await fetch(url, {
    credentials: 'same-origin',
    headers: { 'Content-Type': 'application/json', ...(opts.headers || {}) },
    ...opts
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`);
  return data;
}

function formatVND(amount) {
  return amount ? `${Number(amount).toLocaleString('vi-VN')}đ` : '0đ';
}

function computeActiveTraitsClient(unitObjects) {
  const traitByName = new Map((state.db.traits || []).map((t) => [t.nameVI, t]));
  const seen = new Set();
  const counts = new Map();
  for (const u of unitObjects || []) {
    if (!u || !u.apiName || seen.has(u.apiName)) continue;
    seen.add(u.apiName);
    for (const tr of u.traitsVI || []) counts.set(tr, (counts.get(tr) || 0) + 1);
  }
  const out = [];
  for (const [nameVI, count] of counts.entries()) {
    const t = traitByName.get(nameVI);
    if (!t) continue;
    const bps = Array.isArray(t.breakpoints) && t.breakpoints.length ? t.breakpoints : [2];
    if (count < bps[0]) continue;
    let tierStyle = 'bronze', tierOrder = 4, activeBp = bps[0];
    if (t.isUnique) {
      tierStyle = 'unique'; tierOrder = 1; activeBp = 1;
    } else {
      let bpIdx = 0;
      for (let i = 0; i < bps.length; i++) if (count >= bps[i]) bpIdx = i;
      activeBp = bps[bpIdx];
      if (bps.length === 1) { tierStyle = 'gold'; tierOrder = 2; }
      else if (bpIdx === bps.length - 1) { tierStyle = bps[bpIdx] >= 7 ? 'prismatic' : 'gold'; tierOrder = tierStyle === 'prismatic' ? 0 : 2; }
      else if (bpIdx === 0) { tierStyle = 'bronze'; tierOrder = 4; }
      else if (bpIdx === 1 && bps.length >= 3) { tierStyle = 'silver'; tierOrder = 3; }
      else { tierStyle = 'gold'; tierOrder = 2; }
    }
    out.push({ apiName: t.apiName, nameVI, descVI: t.descVI || '', count, activeBp, breakpoints: bps, tierStyle, tierOrder, iconUrl: t.iconUrl });
  }
  return out.sort((a, b) => a.tierOrder - b.tierOrder || b.count - a.count);
}

function renderTraitHexPill(tr, compact = false) {
  return `
    <span class="trait-hex-pill ${esc(tr.tierStyle)}" data-tip-trait="${esc(tr.nameVI)}">
      <span class="trait-hex-icon ${esc(tr.tierStyle)}">
        ${tr.iconUrl ? `<img src="${esc(tr.iconUrl)}" alt="${esc(tr.nameVI)}" loading="lazy"/>` : ''}
      </span>
      <span>${tr.count}${compact ? '' : ' ' + esc(tr.nameVI)}</span>
    </span>
  `;
}

function renderHexUnit(u, items = [], { threeStar = false, onBoard = false, isCarry = false } = {}) {
  return `
    <div class="moba-hex-tile" data-tip-unit="${esc(u.apiName)}">
      ${threeStar ? `<div class="hex-stars">★★★</div>` : ''}
      <div class="moba-hex-outer cost-${esc(u.cost)} ${isCarry || u.isCarry ? 'carry-glow' : ''}" ${onBoard ? 'style="width:46px;height:50px;"' : ''}>
        <div class="moba-hex-inner">
          <img src="${esc(u.iconUrl)}" alt="${esc(u.nameVI)}" loading="lazy" />
        </div>
      </div>
      ${items.length ? `<div class="hex-items-row">${items.slice(0, 3).filter((i) => i.iconUrl).map((i) => `<img src="${esc(i.iconUrl)}" alt="${esc(i.nameVI)}" data-tip-item="${esc(i.nameVI)}" />`).join('')}</div>` : ''}
      <div class="hex-name">${esc(u.nameVI)}</div>
    </div>
  `;
}

const EMPTY_HEX_SVG = `<svg class="hc-empty-hex-svg" viewBox="0 0 46 50" aria-hidden="true"><polygon class="hc-empty-poly" points="23,1.5 44,13 44,37 23,48.5 2,37 2,13"/></svg>`;

function renderHoneycombBoard(positions, unitLookupMap, { unitItemsMap = null, threeStarSet = new Set(), carrySet = new Set(), onCellClick = null, selectedKey = null } = {}) {
  const posMap = new Map();
  for (const p of positions || []) posMap.set(`${p.row}-${p.col}`, p.unitApi);
  let html = '';
  for (let r = 0; r < 4; r++) {
    let rowHtml = '';
    for (let c = 0; c < 7; c++) {
      const key = `${r}-${c}`;
      const apiName = posMap.get(key);
      const u = apiName ? unitLookupMap.get(apiName) : null;
      const clickAttr = onCellClick ? `data-cell-key="${key}"` : '';
      if (u) {
        const items = unitItemsMap ? (unitItemsMap.get(apiName) || []) : (u.items || []);
        rowHtml += `<div class="hc-cell ${selectedKey === key ? 'selected-cell' : ''}" ${clickAttr}>${renderHexUnit(u, items, { threeStar: threeStarSet.has(apiName), onBoard: true, isCarry: carrySet.has(apiName) || u.isCarry })}</div>`;
      } else {
        rowHtml += `<div class="hc-cell" ${clickAttr}><div class="hc-empty-hex-wrap ${selectedKey === key ? 'selected' : ''}">${EMPTY_HEX_SVG}${onCellClick ? '<span class="hc-plus">+</span>' : ''}</div></div>`;
      }
    }
    html += `<div class="hc-row ${r % 2 === 1 ? 'stagger' : ''}">${rowHtml}</div>`;
  }
  return `<div class="honeycomb-board">${html}</div>`;
}

// NAVIGATION & GLOBAL SEARCH
function switchView(viewName) {
  state.activeView = viewName;
  hideTooltip();
  document.querySelectorAll('.nav-tab').forEach((t) => t.classList.toggle('active', t.dataset.view === viewName));
  document.querySelectorAll('.rail-btn[data-view]').forEach((t) => t.classList.toggle('active', t.dataset.view === viewName));
  document.querySelectorAll('.app-view').forEach((s) => s.classList.toggle('hidden', s.id !== `view-${viewName}`));
  document.getElementById('topbar-view-label').textContent = VIEW_LABELS[viewName] || 'TFTOverlay';
  window.scrollTo({ top: 0, behavior: 'instant' });
}

document.getElementById('app-nav-tabs').addEventListener('click', (e) => {
  const btn = e.target.closest('.nav-tab');
  if (btn) switchView(btn.dataset.view);
});
document.querySelector('.moba-rail').addEventListener('click', (e) => {
  const btn = e.target.closest('.rail-btn[data-view]');
  if (btn) switchView(btn.dataset.view);
});
document.getElementById('rail-home-btn').addEventListener('click', () => switchView('comps'));
document.getElementById('brand-home-link').addEventListener('click', (e) => { e.preventDefault(); switchView('comps'); });
document.getElementById('sidebar-plus-card').addEventListener('click', () => switchView('pricing'));
document.getElementById('btn-goto-pricing')?.addEventListener('click', () => switchView('pricing'));
document.getElementById('hero-btn-builder')?.addEventListener('click', () => switchView('builder'));
document.getElementById('hero-btn-smeech')?.addEventListener('click', () => switchView('smeech'));
document.getElementById('hero-btn-openers')?.addEventListener('click', () => switchView('openers'));

const globalSearchEl = document.getElementById('global-search');
const globalPopEl = document.getElementById('global-search-popover');
document.getElementById('rail-btn-search').addEventListener('click', () => globalSearchEl.focus());
document.addEventListener('keydown', (e) => {
  if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
    e.preventDefault();
    globalSearchEl.focus();
  }
});

globalSearchEl.addEventListener('input', (e) => {
  const q = norm(e.target.value);
  if (q.length < 2) { globalPopEl.classList.add('hidden'); return; }
  const hits = [];
  for (const c of state.db.comps) if (norm(c.title).includes(q)) hits.push({ label: c.title, tag: `Đội hình · Tier ${c.tier}`, view: 'comps', query: c.title });
  for (const u of state.db.units) if (norm(u.nameVI).includes(q)) hits.push({ label: `${u.nameVI} (${u.cost}v)`, tag: 'Tướng', view: 'database', dbtab: 'units', query: u.nameVI });
  for (const a of state.db.artifacts) if (norm(a.nameVI).includes(q)) hits.push({ label: a.nameVI, tag: 'Tạo Tác Ornn', view: 'ornn-aug', id: a.apiName });
  for (const aug of state.db.augments) if (norm(aug.nameVI).includes(q)) hits.push({ label: aug.nameVI, tag: `Lõi · ${aug.tier}`, view: 'database', dbtab: 'augments', query: aug.nameVI });
  globalPopEl.innerHTML = hits.slice(0, 10).map((h, i) => `
    <div class="gs-item" data-gs-idx="${i}"><span>${esc(h.label)}</span><span class="moba-tag">${esc(h.tag)}</span></div>
  `).join('') || `<div class="gs-item muted">Không có kết quả cho "${esc(e.target.value)}"</div>`;
  globalPopEl._hits = hits.slice(0, 10);
  globalPopEl.classList.remove('hidden');
});
globalPopEl.addEventListener('click', (e) => {
  const row = e.target.closest('.gs-item');
  if (!row || !globalPopEl._hits) return;
  const hit = globalPopEl._hits[Number(row.dataset.gsIdx)];
  if (!hit) return;
  globalPopEl.classList.add('hidden');
  switchView(hit.view);
  if (hit.view === 'comps') {
    state.compFilters.query = hit.query;
    document.getElementById('comps-search').value = hit.query;
    renderCompsList();
  } else if (hit.view === 'database') {
    activateDbTab(hit.dbtab);
  } else if (hit.view === 'ornn-aug') {
    state.ornnView.mode = 'artifacts'; state.ornnView.selectedId = hit.id; renderOrnnAugView();
  }
});

// FLOATING MOBALYTICS GAME TOOLTIP ENGINE
const tooltipEl = document.getElementById('moba-tooltip');
function hideTooltip() { tooltipEl.classList.add('hidden'); }
function positionTooltip(x, y) {
  const w = 304, h = tooltipEl.offsetHeight || 190;
  const left = Math.min(window.innerWidth - w - 12, x + 16);
  const top = Math.min(window.innerHeight - h - 12, Math.max(12, y - 16));
  tooltipEl.style.left = `${Math.max(12, left)}px`;
  tooltipEl.style.top = `${top}px`;
}

document.addEventListener('mouseover', (e) => {
  const uEl = e.target.closest('[data-tip-unit]');
  const iEl = e.target.closest('[data-tip-item]');
  const tEl = e.target.closest('[data-tip-trait]');
  const aEl = e.target.closest('[data-tip-aug]');
  let html = '';

  if (iEl) {
    const nm = iEl.dataset.tipItem;
    const it = state.db.items.find((x) => x.nameVI === nm);
    if (!it) return;
    html = `
      <div class="tip-body">
        <div style="display:flex;align-items:center;gap:9px;">
          <img src="${esc(it.iconUrl)}" style="width:36px;height:36px;border-radius:7px;border:1px solid var(--gold);" alt=""/>
          <div>
            <strong style="font-size:13px;color:var(--gold-bright);">${esc(it.nameVI)}</strong>
            <div class="muted" style="font-size:11px;">${esc(it.category)} · Tier ${esc(it.tier)} · TB ${Number(it.avgPlacement).toFixed(2)}</div>
          </div>
        </div>
        ${(it.recipe || []).length === 2 ? `<div class="recipe-pill" style="margin-top:8px;"><img src="${esc(it.recipe[0].iconUrl || '')}" alt=""/><span>${esc(it.recipe[0].nameVI)}</span><span>+</span><img src="${esc(it.recipe[1].iconUrl || '')}" alt=""/><span>${esc(it.recipe[1].nameVI)}</span></div>` : ''}
        <div class="tip-desc">${esc(it.descVI)}</div>
      </div>
    `;
  } else if (uEl) {
    const apiName = uEl.dataset.tipUnit;
    const u = state.db.units.find((x) => x.apiName === apiName);
    if (!u) return;
    html = `
      <div class="tip-hero" style="background-image:url('${esc(u.splashUrl || u.iconUrl)}')">
        <div class="tip-hero-inner">
          <div>
            <strong style="font-size:15px;">${esc(u.nameVI)}</strong>
            <div style="font-size:11px;color:var(--cyan);">${esc((u.traitsVI || []).join(' · '))}</div>
          </div>
          <span class="moba-tag" style="color:var(--gold-bright);border-color:var(--gold);">${u.cost} Vàng</span>
        </div>
      </div>
      <div class="tip-body">
        <div style="display:flex;justify-content:space-between;font-size:11.5px;margin-bottom:6px;">
          <span>TB Hạng: <strong class="metric-good">${Number(u.avgPlacement).toFixed(2)}</strong></span>
          <span>Top 4: <strong>${Math.round(u.top4Rate)}%</strong></span>
          <span>Thắng: <strong>${Number(u.winRate).toFixed(1)}%</strong></span>
        </div>
        ${u.unlockVI ? `<div style="color:var(--gold-bright);font-size:11px;margin-bottom:6px;">Mở khóa: ${esc(u.unlockVI)}</div>` : ''}
        <div class="item-icons-row">${(u.bestItems || []).slice(0, 3).map((b) => `<img src="${esc(b.iconUrl || '')}" title="${esc(b.nameVI)}" alt=""/>`).join('')}</div>
      </div>
    `;
  } else if (tEl) {
    const tr = (state.db.traits || []).find((x) => x.nameVI === tEl.dataset.tipTrait);
    if (!tr) return;
    html = `
      <div class="tip-body">
        <div style="display:flex;align-items:center;gap:8px;">
          <span class="trait-hex-icon gold">${tr.iconUrl ? `<img src="${esc(tr.iconUrl)}" alt=""/>` : ''}</span>
          <div>
            <strong style="font-size:13px;">${esc(tr.nameVI)}</strong>
            <div class="muted" style="font-size:11px;">Mốc kích hoạt: ${esc((tr.breakpoints || []).join(' / '))}</div>
          </div>
        </div>
        <div class="tip-desc">${esc(tr.descVI)}</div>
      </div>
    `;
  } else if (aEl) {
    const ag = state.db.augments.find((x) => x.apiName === aEl.dataset.tipAug);
    if (!ag) return;
    html = `
      <div class="tip-body">
        <div style="display:flex;align-items:center;gap:8px;">
          <img src="${esc(ag.iconUrl)}" style="width:32px;height:32px;border-radius:6px;" alt=""/>
          <div>
            <strong style="font-size:13px;">[${esc(ag.tier)}] ${esc(ag.nameVI)}</strong>
            <div class="muted" style="font-size:11px;">${esc(ag.rarity)} · Vòng ${esc((ag.rounds || []).join(', '))}</div>
          </div>
        </div>
        <div class="tip-desc">${esc(ag.descVI)}</div>
      </div>
    `;
  }

  if (html) {
    tooltipEl.innerHTML = html;
    tooltipEl.classList.remove('hidden');
    positionTooltip(e.clientX, e.clientY);
  }
});
document.addEventListener('mousemove', (e) => {
  if (!tooltipEl.classList.contains('hidden')) positionTooltip(e.clientX, e.clientY);
});
document.addEventListener('mouseout', (e) => {
  if (e.target.closest('[data-tip-unit],[data-tip-item],[data-tip-trait],[data-tip-aug]')) hideTooltip();
});

// SHOWCASE TABS & AUTH/CHECKOUT MODALS
document.getElementById('showcase-tabs').addEventListener('click', (e) => {
  const btn = e.target.closest('.sc-tab'); if (!btn) return;
  document.querySelectorAll('.sc-tab').forEach((b) => b.classList.remove('active'));
  btn.classList.add('active');
  document.getElementById('showcase-img').src = btn.dataset.img;
  document.getElementById('showcase-caption').textContent = btn.dataset.cap;
});
document.querySelectorAll('[data-close]').forEach((btn) => {
  btn.addEventListener('click', () => document.getElementById(btn.dataset.close).classList.add('hidden'));
});
function openAuthModal(mode = 'register') {
  state.authMode = mode;
  document.getElementById('auth-error').classList.add('hidden');
  document.getElementById('tab-register').classList.toggle('active', mode === 'register');
  document.getElementById('tab-login').classList.toggle('active', mode === 'login');
  document.getElementById('field-display-name-wrap').classList.toggle('hidden', mode === 'login');
  document.getElementById('auth-submit-btn').textContent = mode === 'register' ? 'Tạo Tài Khoản & Tiếp Tục' : 'Đăng Nhập';
  document.getElementById('auth-modal').classList.remove('hidden');
}
document.getElementById('tab-register').addEventListener('click', () => openAuthModal('register'));
document.getElementById('tab-login').addEventListener('click', () => openAuthModal('login'));
document.getElementById('auth-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const errEl = document.getElementById('auth-error'); errEl.classList.add('hidden');
  const email = document.getElementById('auth-email').value.trim();
  const password = document.getElementById('auth-password').value;
  const displayName = document.getElementById('auth-name').value.trim() || email.split('@')[0];
  try {
    const endpoint = state.authMode === 'register' ? '/api/auth/register' : '/api/auth/login';
    const data = await api(endpoint, { method: 'POST', body: JSON.stringify(state.authMode === 'register' ? { email, displayName, password } : { email, password }) });
    state.user = data.user;
    document.getElementById('auth-modal').classList.add('hidden');
    showToast(`Chào mừng ${data.user.displayName}!`);
    await refreshSessionUI();
    if (state.pendingPlanIdAfterAuth) { const pid = state.pendingPlanIdAfterAuth; state.pendingPlanIdAfterAuth = null; await startCheckout(pid); }
  } catch (err) { errEl.textContent = err.message; errEl.classList.remove('hidden'); }
});

// HELPER: LOAD ANY COMP / BOARD INTO BUILDER 4x7
function loadCompIntoBuilder(unitApis, positions = [], carryItemLookup = new Map()) {
  const byApi = new Map(state.db.units.map((u) => [u.apiName, u]));
  state.builder.cells.clear();
  const placed = (positions && positions.length)
    ? positions
    : unitApis.slice(0, 10).map((apiName, i) => ({ unitApi: apiName, row: i < 4 ? 0 : 3, col: i % 7 }));
  for (const p of placed.slice(0, 10)) {
    const u = byApi.get(p.unitApi);
    if (!u) continue;
    const rawItems = carryItemLookup.get(p.unitApi) || [];
    const mappedItems = rawItems.slice(0, 3).map((x) => state.db.items.find((it) => it.nameVI === (x.nameVI || x))).filter(Boolean);
    state.builder.cells.set(`${p.row}-${p.col}`, { apiName: u.apiName, star3: false, items: mappedItems });
  }
  switchView('builder');
  renderBuilderView();
}

// 1. TOP-3 S-TIER SPOTLIGHT + COMPS TIER LIST
function renderSpotlightGrid() {
  const el = document.getElementById('comps-spotlight-grid');
  const top3 = state.db.comps.slice(0, 3);
  el.innerHTML = top3.map((c) => `
    <div class="spot-card" data-spot-id="${esc(c.id)}">
      <div class="spot-banner" style="background-image:url('${esc(c.splashUrl || '')}')">
        <div class="spot-banner-inner">
          <div class="moba-tier ${esc(c.tier)}" style="width:28px;height:31px;font-size:13px;">${esc(c.tier)}</div>
          <div style="min-width:0;">
            <div style="font-weight:800;font-size:14.5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(c.title)}</div>
            <div style="font-size:11px;color:var(--cyan);font-weight:700;">${esc(c.style)} · ${esc(c.damageType)}</div>
          </div>
        </div>
      </div>
      <div class="spot-body">
        <div class="traits-strip">
          ${(c.activeTraits || []).slice(0, 4).map((tr) => renderTraitHexPill(tr)).join('')}
        </div>
        <div class="spot-units">
          ${(c.units || []).slice(0, 6).map((u) => renderHexUnit(u, [], { isCarry: u.isCarry })).join('')}
        </div>
        <div class="spot-foot">
          <span>TB: <strong class="metric-good">${Number(c.avgPlacement).toFixed(2)}</strong></span>
          <span>Top 4: <strong>${Math.round(c.top4Rate)}%</strong></span>
          <span style="color:var(--gold-bright);">Mở Game Plan →</span>
        </div>
      </div>
    </div>
  `).join('');

  el.querySelectorAll('[data-spot-id]').forEach((card) => {
    card.addEventListener('click', () => {
      const id = card.dataset.spotId;
      const comp = state.db.comps.find((x) => x.id === id);
      state.expandedComps.set(id, Math.max(0, (comp?.steps?.length || 1) - 1));
      renderCompsList();
      document.querySelector(`[data-toggle-comp="${id}"]`)?.scrollIntoView({ behavior: 'smooth', block: 'center' });
    });
  });
}

function populateTraitFilterSelect() {
  const sel = document.getElementById('comps-trait-filter');
  const traits = (state.db.traits || []).filter((t) => !t.isUnique).sort((a, b) => a.nameVI.localeCompare(b.nameVI, 'vi'));
  sel.innerHTML = `<option value="all">Mọi Tộc / Hệ</option>` + traits.map((t) => `<option value="${esc(t.nameVI)}">${esc(t.nameVI)}</option>`).join('');
}

function renderCompsList() {
  hideTooltip();
  const q = norm(state.compFilters.query);
  const filtered = state.db.comps
    .filter((c) => {
      if (state.compFilters.tier !== 'all' && c.tier !== state.compFilters.tier) return false;
      if (state.compFilters.style !== 'all' && !String(c.style).toLowerCase().includes(state.compFilters.style.toLowerCase())) return false;
      if (state.compFilters.dmg !== 'all' && c.damageType !== state.compFilters.dmg) return false;
      if (state.compFilters.trait !== 'all' && !(c.activeTraits || []).some((t) => t.nameVI === state.compFilters.trait)) return false;
      if (!q) return true;
      if (norm(c.title).includes(q)) return true;
      if ((c.topTraits || []).some((t) => norm(t).includes(q))) return true;
      return (c.units || []).some((u) => norm(u.nameVI).includes(q));
    })
    .slice()
    .sort((a, b) => {
      if (state.compFilters.sort === 'top4') return b.top4Rate - a.top4Rate;
      if (state.compFilters.sort === 'win') return b.winRate - a.winRate;
      if (state.compFilters.sort === 'pick') return b.pickRate - a.pickRate;
      return a.avgPlacement - b.avgPlacement;
    });

  const unitMap = new Map(state.db.units.map((u) => [u.apiName, u]));
  const el = document.getElementById('comps-list');

  el.innerHTML = filtered.map((c) => {
    const isExpanded = state.expandedComps.has(c.id);
    const stepIdx = Math.min(state.expandedComps.get(c.id) ?? Math.max(0, (c.steps || []).length - 1), Math.max(0, (c.steps || []).length - 1));
    const step = (c.steps || [])[stepIdx];
    const dmgCls = c.damageType === 'AD' ? 'ad' : (c.damageType === 'AP' ? 'ap' : '');
    const diffCls = c.difficulty === 'Dễ' ? 'easy' : (c.difficulty === 'Khó' ? 'hard' : '');
    const starSet = new Set(c.threeStarApis || []);
    const carrySet = new Set((c.carries || []).map((x) => x.unitApi));

    let detailHTML = '';
    if (isExpanded && step) {
      const compUnitMap = new Map();
      for (const u of c.units || []) compUnitMap.set(u.apiName, u);
      for (const [k, v] of unitMap) if (!compUnitMap.has(k)) compUnitMap.set(k, v);
      const itemMap = new Map();
      for (const cr of c.carries || []) itemMap.set(cr.unitApi, cr.items || []);
      for (const h of step.itemHolders || []) itemMap.set(h.holderApi, h.items || []);

      detailHTML = `
        <div class="comp-detail">
          <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:10px;margin-bottom:12px;">
            <div class="filter-pills">
              ${(c.steps || []).map((s, idx) => `
                <button class="pill step-switch-btn ${idx === stepIdx ? 'active' : ''}" data-comp-id="${esc(c.id)}" data-step-idx="${idx}">
                  Lv.${s.targetLevel} · ${esc(s.stageHint)}
                </button>
              `).join('')}
            </div>
            <div class="comp-shop-strip" style="margin:0;">
              <span class="muted" style="font-size:11.5px;align-self:center;font-weight:700;">Ưu tiên Đi Chợ:</span>
              ${(c.carouselPriority || []).map((cp, idx) => `
                ${idx > 0 ? '<span class="priority-arrow">›</span>' : ''}
                <span class="shop-comp-pill"><img src="${esc(cp.iconUrl || '')}" alt="" />${esc(cp.shortLabel)}</span>
              `).join('')}
            </div>
          </div>

          <div class="leveling-strip">
            ${(c.levelingSteps || []).map((lv) => `
              <div class="lv-step-box">
                <strong>${esc(lv.stage)} · Cấp ${lv.level}</strong>
                <div class="muted">${esc(lv.action)}</div>
              </div>
            `).join('')}
          </div>

          <div class="comp-detail-grid">
            <div>
              <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;gap:8px;flex-wrap:wrap;">
                <span class="card-subhead" style="margin:0;">Sơ Đồ Lục Giác 4×7 · ${esc(step.title)}</span>
                <div style="display:flex;gap:6px;">
                  <button class="btn btn-indigo btn-xs send-to-builder-btn" data-comp-id="${esc(c.id)}">Chỉnh trong Builder</button>
                  <button class="btn btn-gold btn-xs copy-comp-code-btn" data-code="${esc(c.teamCode)}" data-title="${esc(c.title)}">Chép mã Team Planner</button>
                </div>
              </div>
              ${renderHoneycombBoard(step.positions, compUnitMap, { unitItemsMap: itemMap, threeStarSet: starSet, carrySet })}
              <div class="comp-shop-strip">
                <span class="muted" style="font-size:11.5px;align-self:center;font-weight:700;">Tổng mảnh đồ cần:</span>
                ${(c.componentCounts || []).map((cp) => `
                  <span class="shop-comp-pill"><img src="${esc(cp.iconUrl || '')}" alt="" />${esc(cp.shortLabel)} ×${cp.count}</span>
                `).join('')}
              </div>
            </div>

            <div style="display:flex;flex-direction:column;gap:12px;">
              <div class="moba-card" style="background:var(--well);">
                <div class="card-subhead">Trang Bị Chủ Lực &amp; Món Thay Thế</div>
                ${(c.carries || []).slice(0, 3).map((cr) => `
                  <div class="holder-row">
                    ${cr.splashUrl ? `<div class="holder-splash" style="background-image:url('${esc(cr.splashUrl)}')"></div>` : ''}
                    <div class="holder-head">
                      <span style="font-weight:800;font-size:13.5px;color:#fff;">${esc(cr.unitNameVI)}</span>
                      <div class="holder-recipes">
                        ${(cr.items || []).slice(0, 3).map((it) => `
                          <span class="recipe-pill" data-tip-item="${esc(it.nameVI)}">
                            ${(it.recipe || []).length === 2 ? `<img src="${esc(it.recipe[0].iconUrl || '')}" alt=""/><span>+</span><img src="${esc(it.recipe[1].iconUrl || '')}" alt=""/><span>→</span>` : ''}
                            <img class="res-icon" src="${esc(it.iconUrl || '')}" alt="" />
                            <span>${esc(it.nameVI)}</span>
                          </span>
                        `).join('')}
                      </div>
                    </div>
                    ${(cr.altItems || []).length ? `
                      <div class="alt-items-bar">
                        <span>Thay thế:</span>
                        ${cr.altItems.map((al) => `<img src="${esc(al.iconUrl || '')}" alt="${esc(al.nameVI)}" data-tip-item="${esc(al.nameVI)}" /><span data-tip-item="${esc(al.nameVI)}">${esc(al.nameVI)}</span>`).join('')}
                      </div>
                    ` : ''}
                  </div>
                `).join('')}
              </div>

              <div class="moba-card" style="background:var(--well);">
                <div class="card-subhead">Lõi Nâng Cấp Khuyên Dùng Cho Bài</div>
                <div class="rec-aug-list">
                  ${(c.recommendedAugments || []).map((ag) => `
                    <div class="rec-aug-chip" data-tip-aug="${esc(ag.apiName)}">
                      <img src="${esc(ag.iconUrl)}" alt="${esc(ag.nameVI)}" />
                      <div style="min-width:0;">
                        <div style="font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">[${esc(ag.tier)}] ${esc(ag.nameVI)}</div>
                        <div class="muted" style="font-size:10px;">Vòng ${esc((ag.rounds || []).join(' · '))}</div>
                      </div>
                    </div>
                  `).join('')}
                </div>
              </div>
            </div>
          </div>
        </div>
      `;
    }

    return `
      <div class="comp-card ${isExpanded ? 'expanded' : ''}">
        <div class="comp-row" data-toggle-comp="${esc(c.id)}">
          ${c.splashUrl ? `<div class="comp-splash-bg" style="background-image:url('${esc(c.splashUrl)}')"></div>` : ''}
          <div class="comp-meta">
            <div class="moba-tier ${esc(c.tier)}">${esc(c.tier)}</div>
            <div style="min-width:0;">
              <div class="comp-title">${esc(c.title)}</div>
              <div class="comp-badges">
                <span class="moba-tag ${dmgCls}">${esc(c.damageType)}</span>
                <span class="moba-tag">${esc(c.style)}</span>
                <span class="moba-tag ${diffCls}">${esc(c.difficulty)}</span>
              </div>
            </div>
          </div>

          <div class="comp-center-col">
            <div class="traits-strip">
              ${(c.activeTraits || []).slice(0, 6).map((tr) => renderTraitHexPill(tr)).join('')}
            </div>
            <div class="comp-units">
              ${(c.units || []).slice(0, 9).map((u) => renderHexUnit(u, u.items || [], { threeStar: starSet.has(u.apiName) })).join('')}
            </div>
          </div>

          <div class="comp-metrics">
            <div class="metric-cell"><small>TB Hạng</small><strong class="${c.avgPlacement <= 4.05 ? 'metric-good' : ''}">${Number(c.avgPlacement).toFixed(2)}</strong></div>
            <div class="metric-cell">
              <small>Top 4</small><strong>${Math.round(c.top4Rate)}%</strong>
              <div class="metric-bar-track"><div class="metric-bar-fill" style="width:${Math.min(100, Math.round(c.top4Rate))}%"></div></div>
            </div>
            <div class="metric-cell">
              <small>Thắng</small><strong>${Number(c.winRate).toFixed(1)}%</strong>
              <div class="metric-bar-track"><div class="metric-bar-fill win" style="width:${Math.min(100, Math.round(c.winRate * 3.5))}%"></div></div>
            </div>
          </div>

          <div class="comp-actions">
            <button class="btn btn-indigo btn-xs send-to-builder-btn" data-comp-id="${esc(c.id)}" title="Mở trong Team Builder 4×7">Builder</button>
            <button class="btn btn-gold btn-xs copy-comp-code-btn" data-code="${esc(c.teamCode)}" data-title="${esc(c.title)}">Chép mã</button>
            <span class="muted" style="font-size:13px;padding-left:2px;">${isExpanded ? '▴' : '▾'}</span>
          </div>
        </div>
        ${detailHTML}
      </div>
    `;
  }).join('') || `<div class="moba-card muted">Không tìm thấy đội hình phù hợp.</div>`;

  el.querySelectorAll('.copy-comp-code-btn').forEach((btn) => {
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      navigator.clipboard?.writeText(btn.dataset.code);
      showToast(`Đã chép mã đội hình ${btn.dataset.title}!`);
    });
  });
  el.querySelectorAll('.send-to-builder-btn').forEach((btn) => {
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      const comp = state.db.comps.find((x) => x.id === btn.dataset.compId);
      if (!comp) return;
      const finalStp = comp.steps?.[comp.steps.length - 1];
      const crMap = new Map((comp.carries || []).map((cr) => [cr.unitApi, cr.items || []]));
      loadCompIntoBuilder(finalStp?.unitApis || comp.units.map((u) => u.apiName), finalStp?.positions || [], crMap);
    });
  });
  el.querySelectorAll('[data-toggle-comp]').forEach((row) => {
    row.addEventListener('click', () => {
      const id = row.dataset.toggleComp;
      if (state.expandedComps.has(id)) state.expandedComps.delete(id);
      else {
        const comp = state.db.comps.find((x) => x.id === id);
        state.expandedComps.set(id, Math.max(0, (comp?.steps?.length || 1) - 1));
      }
      renderCompsList();
    });
  });
  el.querySelectorAll('.step-switch-btn').forEach((btn) => {
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      state.expandedComps.set(btn.dataset.compId, Number(btn.dataset.stepIdx));
      renderCompsList();
    });
  });
}

document.getElementById('comps-search').addEventListener('input', (e) => { state.compFilters.query = e.target.value; renderCompsList(); });
document.getElementById('comps-tier-filters').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#comps-tier-filters .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.compFilters.tier = p.dataset.tier; renderCompsList();
});
document.getElementById('comps-style-filters').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#comps-style-filters .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.compFilters.style = p.dataset.style; renderCompsList();
});
document.getElementById('comps-dmg-filters').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#comps-dmg-filters .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.compFilters.dmg = p.dataset.dmg; renderCompsList();
});
document.getElementById('comps-trait-filter').addEventListener('change', (e) => { state.compFilters.trait = e.target.value; renderCompsList(); });
document.getElementById('comps-sort').addEventListener('change', (e) => { state.compFilters.sort = e.target.value; renderCompsList(); });

// 2. EARLY GAME OPENERS
function renderOpenersView() {
  const unitMap = new Map(state.db.units.map((u) => [u.apiName, u]));
  const el = document.getElementById('openers-grid');
  el.innerHTML = (state.db.earlyOpeners || []).map((op) => {
    const localMap = new Map(unitMap);
    for (const u of op.units || []) localMap.set(u.apiName, { ...(unitMap.get(u.apiName) || {}), ...u });
    return `
      <div class="moba-card opener-card">
        <div class="opener-splash-top" style="background-image:url('${esc(op.splashUrl || '')}')">
          <div class="opener-splash-inner">
            <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;margin-bottom:6px;">
              <strong style="font-size:14.5px;">${esc(op.title)}</strong>
              <span class="moba-tag" style="color:var(--gold-bright);">${esc(op.stageHint)} · Lv.${op.level}</span>
            </div>
            <div class="traits-strip">
              ${(op.activeTraits || []).map((tr) => renderTraitHexPill(tr)).join('')}
            </div>
          </div>
        </div>
        <div class="muted" style="font-size:12px;">${esc(op.holderNote)}</div>
        ${renderHoneycombBoard(op.positions, localMap)}
        <div style="display:flex;flex-wrap:wrap;gap:6px;align-items:center;">
          <span class="muted" style="font-size:11px;font-weight:700;">Xoay sang:</span>
          ${(op.pivotComps || []).map((pc) => `
            <button class="btn btn-ghost btn-xs jump-comp-btn" data-comp-title="${esc(pc.title)}">[${esc(pc.tier)}] ${esc(pc.title)}</button>
          `).join('')}
        </div>
      </div>
    `;
  }).join('');
  el.querySelectorAll('.jump-comp-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      switchView('comps');
      state.compFilters.query = btn.dataset.compTitle;
      document.getElementById('comps-search').value = btn.dataset.compTitle;
      renderCompsList();
    });
  });
}

// 3. TEAM BUILDER 4x7
function encodeTeamCode(unitApis) {
  const byApi = new Map(state.db.units.map((u) => [u.apiName, u]));
  const valid = unitApis.map((a) => byApi.get(a)).filter((u) => u && u.code).slice(0, 10)
    .sort((a, b) => a.cost - b.cost || a.nameVI.localeCompare(b.nameVI));
  let code = '02';
  for (let i = 0; i < 10; i++) code += i < valid.length ? String(valid[i].code).toLowerCase().padStart(3, '0') : '000';
  return code + (state.db.tftSet || 'TFTSet19');
}

function renderBuilderView() {
  const unitMap = new Map(state.db.units.map((u) => [u.apiName, u]));
  const positions = [], placedApis = [], itemsMap = new Map(), threeStarSet = new Set();
  for (const [cellKey, entry] of state.builder.cells.entries()) {
    const [r, c] = cellKey.split('-').map(Number);
    positions.push({ row: r, col: c, unitApi: entry.apiName });
    placedApis.push(entry.apiName);
    itemsMap.set(entry.apiName, entry.items || []);
    if (entry.star3) threeStarSet.add(entry.apiName);
  }
  document.getElementById('builder-unit-count').textContent = String(placedApis.length);
  document.getElementById('builder-live-code').textContent = placedApis.length ? encodeTeamCode(placedApis) : 'Đặt tướng để tạo mã...';

  const honeyEl = document.getElementById('builder-honeycomb');
  honeyEl.innerHTML = renderHoneycombBoard(positions, unitMap, { unitItemsMap: itemsMap, threeStarSet, onCellClick: true, selectedKey: state.builder.selectedCellKey });
  honeyEl.querySelectorAll('[data-cell-key]').forEach((cell) => {
    cell.addEventListener('click', () => { state.builder.selectedCellKey = cell.dataset.cellKey; renderBuilderView(); });
  });

  const selActEl = document.getElementById('builder-selected-actions');
  const selEntry = state.builder.selectedCellKey ? state.builder.cells.get(state.builder.selectedCellKey) : null;
  if (selEntry && unitMap.get(selEntry.apiName)) {
    const su = unitMap.get(selEntry.apiName);
    selActEl.innerHTML = `
      <div style="display:flex;gap:6px;align-items:center;">
        <span style="font-size:12px;color:var(--gold-bright);font-weight:700;">${esc(su.nameVI)}</span>
        <button class="btn btn-ghost btn-xs" id="btn-toggle-star3">${selEntry.star3 ? 'Bỏ ★★★' : 'Đặt ★★★'}</button>
        <button class="btn btn-danger-outline btn-xs" id="btn-remove-builder-cell">Xóa khỏi ô</button>
      </div>
    `;
    document.getElementById('btn-toggle-star3').onclick = () => { selEntry.star3 = !selEntry.star3; renderBuilderView(); };
    document.getElementById('btn-remove-builder-cell').onclick = () => { state.builder.cells.delete(state.builder.selectedCellKey); renderBuilderView(); };
  } else selActEl.innerHTML = '';

  const uniqueUnits = Array.from(new Set(placedApis)).map((a) => unitMap.get(a)).filter(Boolean);
  const activeTraits = computeActiveTraitsClient(uniqueUnits);
  const traitCounts = new Map();
  for (const u of uniqueUnits) for (const tr of u.traitsVI || []) traitCounts.set(tr, (traitCounts.get(tr) || 0) + 1);
  const activeSet = new Set(activeTraits.map((x) => x.nameVI));
  const traitByName = new Map((state.db.traits || []).map((t) => [t.nameVI, t]));

  const inactiveRows = Array.from(traitCounts.entries()).filter(([nm]) => !activeSet.has(nm)).sort((a, b) => b[1] - a[1]);
  document.getElementById('builder-synergies-list').innerHTML = activeTraits.length || inactiveRows.length
    ? activeTraits.map((tr) => `<div class="syn-row active">${renderTraitHexPill(tr)}<strong>${tr.count} / ${esc(tr.breakpoints.join('·'))}</strong></div>`).join('') +
      inactiveRows.map(([nm, cnt]) => {
        const t = traitByName.get(nm);
        return `<div class="syn-row"><span style="display:flex;align-items:center;gap:6px;">${t?.iconUrl ? `<img src="${esc(t.iconUrl)}" style="width:14px;height:14px;opacity:0.6;" alt=""/>` : ''}${esc(nm)}</span><span class="muted">${cnt} / ${esc((t?.breakpoints || [2]).join('·'))}</span></div>`;
      }).join('')
    : `<div class="muted" style="font-size:12px;">Đặt tướng lên bàn để kích hoạt Tộc/Hệ.</div>`;

  const compNeeds = new Map();
  for (const entry of state.builder.cells.values()) {
    for (const it of entry.items || []) for (const cn of it.compositionVI || []) compNeeds.set(cn, (compNeeds.get(cn) || 0) + 1);
  }
  const compDefMap = new Map(state.db.components.map((c) => [c.nameVI, c]));
  document.getElementById('builder-components-strip').innerHTML = Array.from(compNeeds.entries()).map(([nm, cnt]) => {
    const def = compDefMap.get(nm);
    return `<span class="shop-comp-pill"><img src="${esc(def?.iconUrl || '')}" alt=""/>${esc(def?.shortLabel || nm)} ×${cnt}</span>`;
  }).join('') || `<span class="muted" style="font-size:11.5px;">Gắn trang bị cho tướng để đếm mảnh.</span>`;

  const q = norm(state.builder.paletteQuery);
  const palEl = document.getElementById('builder-palette-grid');
  if (state.builder.paletteMode === 'units') {
    const list = state.db.units.filter((u) => !q || norm(u.nameVI).includes(q) || (u.traitsVI || []).some((t) => norm(t).includes(q)));
    palEl.innerHTML = list.map((u) => `
      <button class="pal-btn" data-add-unit="${esc(u.apiName)}" data-tip-unit="${esc(u.apiName)}">
        <img src="${esc(u.iconUrl)}" alt="${esc(u.nameVI)}" style="border:1.5px solid ${u.cost >= 5 ? '#ffb938' : (u.cost === 4 ? '#c44dff' : '#2ea8ff')};" />
        <span style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:70px;">${esc(u.nameVI)}</span>
      </button>
    `).join('');
    palEl.querySelectorAll('[data-add-unit]').forEach((btn) => {
      btn.addEventListener('click', () => {
        let targetKey = state.builder.selectedCellKey;
        if (!targetKey) {
          outer: for (let r = 0; r < 4; r++) for (let c = 0; c < 7; c++) if (!state.builder.cells.has(`${r}-${c}`)) { targetKey = `${r}-${c}`; break outer; }
        }
        if (!targetKey) { showToast('Bàn đã đầy 28 ô!'); return; }
        if (!state.builder.cells.has(targetKey) && state.builder.cells.size >= 10) { showToast('Tối đa 10 tướng!'); return; }
        state.builder.cells.set(targetKey, { apiName: btn.dataset.addUnit, star3: false, items: [] });
        state.builder.selectedCellKey = targetKey;
        renderBuilderView();
      });
    });
  } else {
    const list = state.db.items.filter((it) => !q || norm(it.nameVI).includes(q));
    palEl.innerHTML = list.map((it) => `
      <button class="pal-btn" data-add-item="${esc(it.nameVI)}" data-tip-item="${esc(it.nameVI)}">
        <img src="${esc(it.iconUrl)}" alt="${esc(it.nameVI)}" />
        <span style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:70px;">${esc(it.nameVI)}</span>
      </button>
    `).join('');
    const itemByName = new Map(state.db.items.map((x) => [x.nameVI, x]));
    palEl.querySelectorAll('[data-add-item]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const entry = state.builder.selectedCellKey ? state.builder.cells.get(state.builder.selectedCellKey) : null;
        if (!entry) { showToast('Hãy bấm chọn 1 tướng trên bàn trước!'); return; }
        const itObj = itemByName.get(btn.dataset.addItem); if (!itObj) return;
        if (entry.items.length >= 3) entry.items.shift();
        entry.items.push(itObj); renderBuilderView();
      });
    });
  }
}

document.getElementById('builder-palette-mode').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#builder-palette-mode .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.builder.paletteMode = p.dataset.mode; renderBuilderView();
});
document.getElementById('builder-palette-search').addEventListener('input', (e) => { state.builder.paletteQuery = e.target.value; renderBuilderView(); });
document.getElementById('btn-builder-clear').addEventListener('click', () => { state.builder.cells.clear(); state.builder.selectedCellKey = null; renderBuilderView(); });
document.getElementById('btn-builder-copy').addEventListener('click', () => {
  const apis = Array.from(state.builder.cells.values()).map((x) => x.apiName);
  if (!apis.length) { showToast('Hãy đặt ít nhất 1 tướng lên bàn!'); return; }
  const code = encodeTeamCode(apis); navigator.clipboard?.writeText(code); showToast(`Đã chép mã ${code}`);
});
document.getElementById('btn-builder-import').addEventListener('click', () => {
  const raw = document.getElementById('builder-import-input').value.trim();
  if (!raw.startsWith('02') || raw.length < 32) { showToast('Mã cần bắt đầu bằng 02...TFTSet19'); return; }
  const body = raw.slice(2, 32).toLowerCase();
  const byCode = new Map(state.db.units.filter((u) => u.code).map((u) => [String(u.code).toLowerCase().padStart(3, '0'), u]));
  state.builder.cells.clear(); let placed = 0;
  for (let i = 0; i < 10; i++) {
    const chunk = body.slice(i * 3, i * 3 + 3); if (chunk === '000') continue;
    const u = byCode.get(chunk) || byCode.get(chunk.replace(/^0+/, ''));
    if (u) { state.builder.cells.set(`${u.role === 'tank' || u.role === 'fighter' ? 0 : 3}-${placed % 7}`, { apiName: u.apiName, star3: false, items: [] }); placed++; }
  }
  renderBuilderView(); showToast(`Đã nhập ${placed} tướng từ mã đội hình!`);
});

// 4. FLEX EXPLORER (3-COLUMN)
function renderFlexView() {
  const picker = document.getElementById('flex-component-picker');
  picker.innerHTML = state.db.components.map((c) => `
    <button class="comp-btn" data-flex-add="${esc(c.nameVI)}" data-flex-icon="${esc(c.iconUrl)}">
      <img src="${esc(c.iconUrl)}" alt="${esc(c.shortLabel)}" /><span>${esc(c.shortLabel)}</span>
    </button>
  `).join('');
  picker.querySelectorAll('[data-flex-add]').forEach((b) => {
    b.addEventListener('click', () => {
      if (state.flexComponents.length >= 6) state.flexComponents.shift();
      state.flexComponents.push({ nameVI: b.dataset.flexAdd, iconUrl: b.dataset.flexIcon });
      renderFlexResults();
    });
  });

  const uq = norm(state.flexUnitQuery);
  const uPicker = document.getElementById('flex-unit-picker');
  uPicker.innerHTML = state.db.units.filter((u) => !uq || norm(u.nameVI).includes(uq)).slice(0, 25).map((u) => `
    <button class="comp-btn ${state.flexHeldUnitApis.includes(u.apiName) ? 'active' : ''}" data-flex-unit="${esc(u.apiName)}">
      <img src="${esc(u.iconUrl)}" alt="${esc(u.nameVI)}" /><span style="white-space:nowrap;overflow:hidden;max-width:52px;">${esc(u.nameVI)}</span>
    </button>
  `).join('');
  uPicker.querySelectorAll('[data-flex-unit]').forEach((b) => {
    b.addEventListener('click', () => {
      const apiName = b.dataset.flexUnit;
      const idx = state.flexHeldUnitApis.indexOf(apiName);
      if (idx >= 0) state.flexHeldUnitApis.splice(idx, 1);
      else if (state.flexHeldUnitApis.length < 8) state.flexHeldUnitApis.push(apiName);
      renderFlexView();
    });
  });
  renderFlexResults();
}

function renderFlexResults() {
  const row = document.getElementById('flex-selected-row');
  row.innerHTML = state.flexComponents.length
    ? state.flexComponents.map((c, idx) => `<button class="selected-comp-chip" data-rm="${idx}"><img src="${esc(c.iconUrl)}" alt=""/>${esc(c.shortLabel || c.nameVI)} ×</button>`).join('')
    : `<span class="muted">Bấm vào mảnh đồ để thêm (tối đa 6).</span>`;
  row.querySelectorAll('[data-rm]').forEach((b) => b.addEventListener('click', () => { state.flexComponents.splice(Number(b.dataset.rm), 1); renderFlexResults(); }));

  const heldEl = document.getElementById('flex-held-units');
  const unitMap = new Map(state.db.units.map((u) => [u.apiName, u]));
  heldEl.innerHTML = state.flexHeldUnitApis.map((apiName) => {
    const u = unitMap.get(apiName);
    return u ? `<button class="selected-comp-chip" data-rm-u="${esc(apiName)}">${esc(u.nameVI)} ×</button>` : '';
  }).join('');
  heldEl.querySelectorAll('[data-rm-u]').forEach((b) => b.addEventListener('click', () => { state.flexHeldUnitApis = state.flexHeldUnitApis.filter((x) => x !== b.dataset.rmU); renderFlexView(); }));

  const resEl = document.getElementById('flex-results-list');
  const prevEl = document.getElementById('flex-preview-panel');
  if (!state.flexComponents.length && !state.flexHeldUnitApis.length) {
    resEl.innerHTML = `<div class="muted" style="font-size:12.5px;">Chọn ít nhất 1 mảnh đồ hoặc tướng ở Cột 1 để gợi ý đội hình.</div>`;
    prevEl.innerHTML = `<div class="card-subhead">Chi Tiết Đội Hình</div><div class="muted" style="font-size:12.5px;">Sơ đồ Lục giác và hướng dẫn Đi chợ sẽ hiện tại đây.</div>`;
    return;
  }

  const itemsByName = new Map(state.db.items.map((it) => [it.nameVI, it]));
  const compInventory = state.flexComponents.map((c) => c.nameVI);
  const heldSet = new Set(state.flexHeldUnitApis);

  const scored = state.db.comps.map((comp) => {
    const desired = [];
    for (const cr of comp.carries || []) for (const it of cr.items || []) desired.push(it.nameVI);
    const pool = [...compInventory];
    const craftable = [];
    for (const itemName of desired) {
      const rec = itemsByName.get(itemName);
      if (!rec || (rec.compositionVI || []).length !== 2) continue;
      const [c1, c2] = rec.compositionVI;
      const i1 = pool.indexOf(c1); if (i1 === -1) continue;
      const i2 = pool.findIndex((x, k) => k !== i1 && x === c2); if (i2 === -1) continue;
      craftable.push(itemName); pool.splice(Math.max(i1, i2), 1); pool.splice(Math.min(i1, i2), 1);
    }
    const unitHits = (comp.units || []).filter((u) => heldSet.has(u.apiName)).length;
    const tierBoost = comp.tier === 'S' ? 12 : (comp.tier === 'A' ? 6 : 2);
    return { comp, craftable, score: Math.min(99, 36 + craftable.length * 24 + unitHits * 11 + tierBoost) };
  }).sort((a, b) => b.score - a.score || a.comp.avgPlacement - b.comp.avgPlacement).slice(0, 6);

  if (!state.flexSelectedCompId || !scored.some((x) => x.comp.id === state.flexSelectedCompId)) {
    state.flexSelectedCompId = scored[1]?.comp.id || scored[0]?.comp.id;
  }

  resEl.innerHTML = scored.map((m, idx) => {
    if (idx === 0 && !state.hasActivePro) {
      return `
        <div class="flex-match-card pro-locked">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;">
            <strong style="color:var(--gold-bright);">#1 Phương án Tối Ưu Nhất (Plus)</strong>
            <span class="badge-plus">${m.score}% KHỚP</span>
          </div>
          <div class="muted" style="font-size:12px;margin:4px 0 8px;">Ghép ngay ${m.craftable.length} đồ chuẩn (<code>${esc(m.craftable.join(', ') || 'Đồ đa dụng')}</code>).</div>
          <button class="btn btn-gold btn-xs flex-upgrade-btn">Nâng cấp Plus để mở #1</button>
        </div>
      `;
    }
    return `
      <div class="flex-match-card ${m.comp.id === state.flexSelectedCompId ? 'selected' : ''}" data-select-flex="${esc(m.comp.id)}">
        <div style="display:flex;justify-content:space-between;align-items:center;">
          <strong>#${idx + 1} [${esc(m.comp.tier)}] ${esc(m.comp.title)}</strong>
          <span style="color:var(--emerald);font-weight:700;font-family:'JetBrains Mono',monospace;">${m.score}%</span>
        </div>
        <div class="muted" style="font-size:11.5px;margin-top:3px;">Slam: <strong style="color:var(--cyan);">${esc(m.craftable.join(', ') || 'Tích thêm mảnh')}</strong> · TB ${Number(m.comp.avgPlacement).toFixed(2)}</div>
      </div>
    `;
  }).join('');

  resEl.querySelectorAll('.flex-upgrade-btn').forEach((b) => b.addEventListener('click', () => switchView('pricing')));
  resEl.querySelectorAll('[data-select-flex]').forEach((card) => card.addEventListener('click', () => { state.flexSelectedCompId = card.dataset.selectFlex; renderFlexResults(); }));

  const activeMatch = scored.find((x) => x.comp.id === state.flexSelectedCompId) || scored[1] || scored[0];
  if (activeMatch && (state.hasActivePro || activeMatch !== scored[0])) {
    const c = activeMatch.comp;
    const finalStep = c.steps[c.steps.length - 1];
    const compUnitMap = new Map(unitMap);
    for (const u of c.units || []) compUnitMap.set(u.apiName, u);
    const itemMap = new Map((c.carries || []).map((cr) => [cr.unitApi, cr.items || []]));
    prevEl.innerHTML = `
      <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;">
        <strong>[${esc(c.tier)}] ${esc(c.title)}</strong>
        <button class="btn btn-gold btn-xs copy-flex-code" data-code="${esc(c.teamCode)}">Chép mã</button>
      </div>
      <div class="traits-strip" style="margin-bottom:9px;">${(c.activeTraits || []).map((tr) => renderTraitHexPill(tr)).join('')}</div>
      ${finalStep ? renderHoneycombBoard(finalStep.positions, compUnitMap, { unitItemsMap: itemMap, threeStarSet: new Set(c.threeStarApis || []) }) : ''}
      <div class="comp-shop-strip">
        <span class="muted" style="font-size:11.5px;align-self:center;font-weight:700;">Đi chợ:</span>
        ${(c.carouselPriority || []).map((cp, i) => `${i > 0 ? '<span class="priority-arrow">›</span>' : ''}<span class="shop-comp-pill"><img src="${esc(cp.iconUrl || '')}" alt=""/>${esc(cp.shortLabel)}</span>`).join('')}
      </div>
    `;
    prevEl.querySelector('.copy-flex-code')?.addEventListener('click', (b) => { navigator.clipboard?.writeText(b.target.dataset.code); showToast(`Đã chép mã ${c.title}!`); });
  }
}
document.getElementById('flex-unit-search').addEventListener('input', (e) => { state.flexUnitQuery = e.target.value; renderFlexView(); });
document.getElementById('btn-clear-flex').addEventListener('click', () => { state.flexComponents = []; state.flexHeldUnitApis = []; renderFlexView(); });

// 5. SMEECH 9 NON-UNIQUE TRAITS / JAZZ SOLVER
function solveMultiTraitBoards() {
  const { lv, mode, emblems, maxCost } = state.smeechConfig;
  const traitByName = new Map((state.db.traits || []).map((t) => [t.nameVI, t]));
  const nonUniqueTraits = new Set((state.db.traits || []).filter((t) => !t.isUnique).map((t) => t.nameVI));
  const candidates = state.db.units
    .filter((u) => u.cost <= maxCost && (u.traitsVI || []).some((t) => nonUniqueTraits.has(t)))
    .sort((a, b) => (b.traitsVI.length - a.traitsVI.length) || (a.avgPlacement - b.avgPlacement))
    .slice(0, 36);

  function evaluateBoard(boardUnits) {
    const counts = new Map();
    for (const u of boardUnits) for (const tr of u.traitsVI || []) if (nonUniqueTraits.has(tr)) counts.set(tr, (counts.get(tr) || 0) + 1);
    let activeCount = 0;
    for (const [trName, cnt] of counts.entries()) {
      const minBp = traitByName.get(trName)?.breakpoints?.[0] || 2;
      if (cnt >= minBp) activeCount++;
    }
    const hasJazz = counts.get('Jazz') >= 2 ? 1 : 0;
    const totalTraitsWithEmblems = activeCount + emblems;
    return { totalTraitsWithEmblems, score: totalTraitsWithEmblems * 100 + (mode === 'jazz' ? hasJazz * 150 : 0) + counts.size * 5 };
  }

  let beam = [[]];
  for (let slot = 0; slot < lv; slot++) {
    const nextBeam = [], seenSigs = new Set();
    for (const cur of beam) {
      const used = new Set(cur.map((u) => u.apiName));
      for (const cand of candidates) {
        if (used.has(cand.apiName)) continue;
        const nextBoard = [...cur, cand];
        const sig = nextBoard.map((x) => x.apiName).sort().join(',');
        if (seenSigs.has(sig)) continue; seenSigs.add(sig);
        nextBeam.push({ board: nextBoard, ev: evaluateBoard(nextBoard) });
      }
    }
    nextBeam.sort((a, b) => b.ev.score - a.ev.score);
    beam = nextBeam.slice(0, 40).map((x) => x.board);
  }

  const resultsEl = document.getElementById('smeech-results');
  const unitMap = new Map(state.db.units.map((u) => [u.apiName, u]));
  const top3 = beam.slice(0, 3).map((b) => ({ board: b, ev: evaluateBoard(b), traits: computeActiveTraitsClient(b) }));

  resultsEl.innerHTML = top3.map((sol, idx) => {
    const canUnlockSmeech = sol.ev.totalTraitsWithEmblems >= 9;
    const pos = sol.board.map((u, i) => ({ unitApi: u.apiName, row: u.role === 'tank' || u.role === 'fighter' ? 0 : 3, col: i % 7 }));
    const code = encodeTeamCode(sol.board.map((u) => u.apiName));
    return `
      <div class="moba-card">
        <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px;margin-bottom:10px;">
          <div>
            <strong>Phương án #${idx + 1} · ${sol.ev.totalTraitsWithEmblems} Tộc/Hệ Kích Hoạt</strong>
            <span class="moba-tag ${canUnlockSmeech ? 'easy' : ''}" style="margin-left:6px;">
              ${canUnlockSmeech ? '✓ ĐỦ ĐIỀU KIỆN MỞ SMEECH' : 'Cần thêm Ấn/Tướng'}
            </span>
          </div>
          <div style="display:flex;gap:6px;">
            <button class="btn btn-indigo btn-xs smeech-builder-btn" data-idx="${idx}">Mở trong Builder</button>
            <button class="btn btn-gold btn-xs smeech-copy-btn" data-code="${esc(code)}">Chép mã 02...</button>
          </div>
        </div>
        <div class="traits-strip" style="margin-bottom:10px;">
          ${sol.traits.map((t) => renderTraitHexPill(t)).join('')}
          ${emblems > 0 ? `<span class="moba-tag" style="color:var(--gold-bright);">+${emblems} Ấn Tộc Hệ</span>` : ''}
        </div>
        ${renderHoneycombBoard(pos, unitMap)}
      </div>
    `;
  }).join('');

  resultsEl.querySelectorAll('.smeech-copy-btn').forEach((btn) => btn.addEventListener('click', () => { navigator.clipboard?.writeText(btn.dataset.code); showToast('Đã chép mã Smeech!'); }));
  resultsEl.querySelectorAll('.smeech-builder-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      const b = top3[Number(btn.dataset.idx)].board;
      const pos = b.map((u, i) => ({ unitApi: u.apiName, row: u.role === 'tank' || u.role === 'fighter' ? 0 : 3, col: i % 7 }));
      loadCompIntoBuilder(b.map((u) => u.apiName), pos);
    });
  });
}

document.getElementById('smeech-level-pills').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#smeech-level-pills .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.smeechConfig.lv = Number(p.dataset.lv);
});
document.getElementById('smeech-mode-pills').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#smeech-mode-pills .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.smeechConfig.mode = p.dataset.mode;
});
document.getElementById('smeech-emblem-pills').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#smeech-emblem-pills .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.smeechConfig.emblems = Number(p.dataset.emb);
});
document.getElementById('smeech-cost-pills').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#smeech-cost-pills .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.smeechConfig.maxCost = Number(p.dataset.maxcost);
});
document.getElementById('btn-solve-smeech').addEventListener('click', solveMultiTraitBoards);

// 6. ORNN ARTIFACTS & AUGMENTS COMP FINDER
function renderOrnnAugView() {
  const q = norm(state.ornnView.query);
  const picker = document.getElementById('ornn-picker-list');
  const out = document.getElementById('ornn-match-result');
  const list = state.ornnView.mode === 'artifacts' ? state.db.artifacts : state.db.augments;
  const filtered = list.filter((x) => !q || norm(x.nameVI).includes(q) || norm(x.descVI).includes(q));
  if (!state.ornnView.selectedId || !filtered.some((x) => x.apiName === state.ornnView.selectedId)) {
    state.ornnView.selectedId = filtered[0]?.apiName || null;
  }

  picker.innerHTML = filtered.slice(0, 60).map((it) => `
    <button class="ornn-item-btn ${it.apiName === state.ornnView.selectedId ? 'active' : ''}" data-ornn-id="${esc(it.apiName)}">
      <img src="${esc(it.iconUrl)}" alt="" loading="lazy" />
      <div style="flex:1;min-width:0;">
        <div style="font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(it.nameVI)}</div>
        <div class="muted" style="font-size:11px;">Tier ${esc(it.tier)}${it.avgPlacement ? ` · TB ${Number(it.avgPlacement).toFixed(2)}` : ''}</div>
      </div>
    </button>
  `).join('');
  picker.querySelectorAll('[data-ornn-id]').forEach((b) => b.addEventListener('click', () => { state.ornnView.selectedId = b.dataset.ornnId; renderOrnnAugView(); }));

  const sel = list.find((x) => x.apiName === state.ornnView.selectedId);
  if (!sel) { out.innerHTML = `<div class="muted">Không có dữ liệu.</div>`; return; }

  if (state.ornnView.mode === 'artifacts') {
    const matched = sel.matchedComps?.length ? sel.matchedComps : state.db.comps.slice(0, 4);
    out.innerHTML = `
      <div style="display:flex;gap:12px;align-items:center;margin-bottom:14px;">
        <img src="${esc(sel.iconUrl)}" style="width:48px;height:48px;border-radius:8px;border:1.5px solid var(--gold);" alt=""/>
        <div>
          <h3 style="margin:0;">${esc(sel.nameVI)} <span class="moba-tag" style="margin-left:6px;">Tier ${esc(sel.tier)} · TB ${Number(sel.avgPlacement).toFixed(2)}</span></h3>
          <div class="muted" style="font-size:12.5px;margin-top:3px;">${esc(sel.descVI)}</div>
        </div>
      </div>
      <div class="card-subhead">Tướng Cầm Chuẩn Nhất</div>
      <div class="comp-shop-strip" style="margin-bottom:16px;">
        ${(sel.topHolders || []).map((h) => `<span class="shop-comp-pill" data-tip-unit="${esc(h.apiName)}"><img src="${esc(h.iconUrl || '')}" alt=""/>${esc(h.nameVI)}</span>`).join('') || '<span class="muted">Đa dụng nhiều tướng</span>'}
      </div>
      <div class="card-subhead">Đội Hình Khai Thác Tốt Nhất</div>
      <div style="display:flex;flex-direction:column;gap:8px;">
        ${matched.map((c) => `
          <div class="item-row-box">
            <div><span class="moba-tier ${esc(c.tier)}" style="width:22px;height:24px;font-size:11px;margin-right:6px;">${esc(c.tier)}</span><strong>${esc(c.title)}</strong> <span class="muted" style="font-size:12px;">· ${esc(c.style)} · TB ${Number(c.avgPlacement).toFixed(2)}</span></div>
            <button class="btn btn-indigo btn-xs ornn-jump-comp" data-title="${esc(c.title)}">Mở đội hình</button>
          </div>
        `).join('')}
      </div>
    `;
  } else {
    const augHay = norm(`${sel.nameVI} ${sel.descVI}`);
    const matched = state.db.comps.filter((c) => (c.recommendedAugments || []).some((ra) => ra.apiName === sel.apiName) || (c.topTraits || []).some((t) => augHay.includes(norm(t.replace(/^\d+\s+/, ''))))).slice(0, 5);
    const listToShow = matched.length ? matched : state.db.comps.slice(0, 5);
    out.innerHTML = `
      <div style="display:flex;gap:12px;align-items:center;margin-bottom:14px;">
        <img src="${esc(sel.iconUrl)}" style="width:48px;height:48px;border-radius:8px;border:1.5px solid var(--cyan);" alt=""/>
        <div>
          <h3 style="margin:0;">${esc(sel.nameVI)} <span class="moba-tag" style="margin-left:6px;">Tier ${esc(sel.tier)} · ${esc((sel.rounds || []).join('/'))}</span></h3>
          <div class="muted" style="font-size:12.5px;margin-top:3px;">${esc(sel.descVI)}</div>
        </div>
      </div>
      <div class="card-subhead">Đội Hình Phù Hợp Với Lõi Này</div>
      <div style="display:flex;flex-direction:column;gap:8px;">
        ${listToShow.map((c) => `
          <div class="item-row-box">
            <div><span class="moba-tier ${esc(c.tier)}" style="width:22px;height:24px;font-size:11px;margin-right:6px;">${esc(c.tier)}</span><strong>${esc(c.title)}</strong> <span class="muted" style="font-size:12px;">· ${esc(c.style)} · TB ${Number(c.avgPlacement).toFixed(2)}</span></div>
            <button class="btn btn-indigo btn-xs ornn-jump-comp" data-title="${esc(c.title)}">Mở đội hình</button>
          </div>
        `).join('')}
      </div>
    `;
  }
  out.querySelectorAll('.ornn-jump-comp').forEach((b) => b.addEventListener('click', () => {
    switchView('comps'); state.compFilters.query = b.dataset.title; document.getElementById('comps-search').value = b.dataset.title; renderCompsList();
  }));
}
document.getElementById('ornn-mode-pills').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#ornn-mode-pills .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.ornnView.mode = p.dataset.mode; state.ornnView.selectedId = null; renderOrnnAugView();
});
document.getElementById('ornn-search').addEventListener('input', (e) => { state.ornnView.query = e.target.value; renderOrnnAugView(); });

// 7. DUAL-POLYGON GPI RADAR + SVG SCORE RING
const GPI_PRESETS = {
  challenger: { scores: [91, 88, 94, 85, 89], insights: ['Kinh tế cực chặt: Không rò rỉ mốc 30/40/50 vàng ở Stage 3.', 'Tỉ lệ chuẩn đồ chủ lực đạt 94% theo Meta 1.56M trận.', 'Nhịp lên Cấp 8 vòng 4-2 giữ trên 38 vàng để roll dứt điểm.'] },
  diamond: { scores: [78, 82, 85, 72, 76], insights: ['Thỉnh thoảng roll sớm 1–2 lần ở Cấp 6 gây chậm nhịp Cấp 8 1 vòng.', 'Cân nhắc ghép sớm đồ thủ giữ máu đầu Stage 3 thay vì ôm mảnh quá lâu.'] },
  gold: { scores: [58, 64, 70, 55, 62], insights: ['Phát hiện rò rỉ lãi kép ở vòng 3-2 / 3-5 khi bấm XP làm tụt mốc 50 vàng.', 'Ưu tiên giữ 2★ đầu trận cầm hộ đồ thay vì chờ mua đúng tướng cuối mới ghép.'] }
};

function renderGPIView(customData = null) {
  const preset = customData || GPI_PRESETS.challenger;
  const challBench = GPI_PRESETS.challenger.scores;
  const labels = ['Kinh tế', 'Nhịp cấp', 'Chuẩn đồ', 'Linh hoạt', 'Giữ máu'];
  const vals = preset.scores;
  const overall = Math.round(vals.reduce((a, b) => a + b, 0) / 5);

  const circum = 2 * Math.PI * 22;
  const offset = circum * (1 - overall / 100);
  document.getElementById('gpi-score-ring').innerHTML = `
    <div style="display:flex;align-items:center;gap:10px;">
      <svg width="54" height="54" viewBox="0 0 54 54">
        <circle cx="27" cy="27" r="22" fill="none" stroke="rgba(132,160,245,0.2)" stroke-width="4.5"/>
        <circle cx="27" cy="27" r="22" fill="none" stroke="url(#gpiGrad)" stroke-width="4.5" stroke-linecap="round"
          stroke-dasharray="${circum.toFixed(1)}" stroke-dashoffset="${offset.toFixed(1)}" transform="rotate(-90 27 27)"/>
        <defs><linearGradient id="gpiGrad" x1="0" y1="0" x2="1" y2="1"><stop offset="0%" stop-color="#3ec5ff"/><stop offset="100%" stop-color="#f5a623"/></linearGradient></defs>
        <text x="27" y="31.5" text-anchor="middle" fill="#ffd36a" font-size="14" font-weight="800" font-family="Rajdhani,sans-serif">${overall}</text>
      </svg>
    </div>
  `;

  const cx = 148, cy = 145, R = 102;
  const point = (idx, ratio) => { const a = (-90 + idx * 72) * (Math.PI / 180); return [cx + Math.cos(a) * R * ratio, cy + Math.sin(a) * R * ratio]; };
  const rings = [0.25, 0.5, 0.75, 1.0].map((r) => `<polygon points="${labels.map((_, i) => point(i, r).join(',')).join(' ')}" fill="none" stroke="rgba(132,160,245,0.20)" stroke-width="1"/>`).join('');
  const axes = labels.map((lbl, i) => {
    const [x2, y2] = point(i, 1), [lx, ly] = point(i, 1.22);
    return `<line x1="${cx}" y1="${cy}" x2="${x2}" y2="${y2}" stroke="rgba(132,160,245,0.24)" stroke-width="1"/><text x="${lx}" y="${ly + 4}" text-anchor="middle" fill="#98a6d4" font-size="11.5" font-weight="700">${lbl}</text>`;
  }).join('');
  const challPts = challBench.map((v, i) => point(i, v / 100).join(',')).join(' ');
  const polyPts = vals.map((v, i) => point(i, Math.max(0.15, v / 100)).join(',')).join(' ');

  document.getElementById('gpi-svg-wrap').innerHTML = `
    <svg width="296" height="290" viewBox="0 0 296 290">
      ${rings}${axes}
      <polygon points="${challPts}" fill="rgba(245,166,35,0.06)" stroke="#f5a623" stroke-width="1.4" stroke-dasharray="4 3"/>
      <polygon points="${polyPts}" fill="rgba(62,197,255,0.26)" stroke="#3ec5ff" stroke-width="2.2"/>
      ${vals.map((v, i) => { const [px, py] = point(i, Math.max(0.15, v / 100)); return `<circle cx="${px}" cy="${py}" r="4.2" fill="#ffd36a" stroke="#080c1c" stroke-width="1.5"/>`; }).join('')}
    </svg>
  `;
  document.getElementById('gpi-axes-bars').innerHTML = labels.map((lbl, i) => `
    <div>
      <div class="axis-row-top"><span>${lbl}</span><strong class="metric-good">${vals[i]} / 100</strong></div>
      <div class="axis-track"><div class="axis-fill" style="width:${vals[i]}%"></div></div>
    </div>
  `).join('');
  document.getElementById('gpi-insights-list').innerHTML = preset.insights.map((txt) => `<div class="insight-pill">${esc(txt)}</div>`).join('');
}

document.getElementById('gpi-preset-pills').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#gpi-preset-pills .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); renderGPIView(GPI_PRESETS[p.dataset.preset]);
});
document.getElementById('gpi-file-input').addEventListener('change', async (e) => {
  const file = e.target.files?.[0]; if (!file) return;
  try {
    const json = JSON.parse(await file.text());
    const me = (json?.statsBlock?.players || [])[0];
    if (!me) { showToast('Không đọc được players từ file JSON'); return; }
    const standing = me.ffaStanding || 4;
    const twoStars = (me.boardPieces || []).filter((p) => (p.starLevel || 1) >= 2).length;
    const totalPieces = Math.max(1, (me.boardPieces || []).length);
    const itemsEquipped = (me.boardPieces || []).reduce((acc, p) => acc + (p.itemNames?.length || 0), 0);
    renderGPIView({
      scores: [Math.min(98, Math.max(45, 92 - (standing - 1) * 6)), Math.min(96, 55 + totalPieces * 4), Math.min(98, 45 + itemsEquipped * 5), Math.min(95, Math.round(50 + (twoStars / totalPieces) * 45)), Math.min(98, Math.max(40, 95 - (standing - 1) * 7))],
      insights: [`Trận vừa đọc: Top ${standing} · ${totalPieces} tướng trên bàn (${twoStars} tướng ≥ 2★).`, `Tổng trang bị gắn trên bàn: ${itemsEquipped} món.`, standing <= 4 ? 'Phong độ vào Top 4 ổn định — tiếp tục giữ mốc lợi tức đầu Stage 3.' : 'Cần nâng tỉ lệ 2★ sớm trước Stage 5 để hạn chế mất máu sâu.']
    });
    showToast(`Đã phân tích TFTEoGStats.json (Top ${standing})!`);
  } catch { showToast('File không đúng chuẩn TFTEoGStats.json'); }
});

// 8. DATABASE: UNITS, ITEMS + 10x10 MATRIX, AUGMENTS, CASHOUTS & ENCOUNTERS
function activateDbTab(tabName) {
  document.querySelectorAll('#db-subtabs .pill').forEach((p) => p.classList.toggle('active', p.dataset.dbtab === tabName));
  document.querySelectorAll('.db-pane').forEach((pane) => pane.classList.toggle('hidden', pane.id !== `db-pane-${tabName}`));
}
document.getElementById('db-subtabs').addEventListener('click', (e) => { const p = e.target.closest('.pill'); if (p) activateDbTab(p.dataset.dbtab); });

function renderUnitsTable() {
  const q = norm(state.unitFilters.query);
  const filtered = state.db.units.filter((u) => {
    if (state.unitFilters.cost !== 'all') {
      if (state.unitFilters.cost === '5') { if (u.cost < 5) return false; }
      else if (u.cost !== Number(state.unitFilters.cost)) return false;
    }
    if (state.unitFilters.tier !== 'all' && u.tier !== state.unitFilters.tier) return false;
    return !q || norm(u.nameVI).includes(q) || (u.traitsVI || []).some((t) => norm(t).includes(q));
  }).slice().sort((a, b) => {
    if (state.unitFilters.sort === 'top4') return b.top4Rate - a.top4Rate;
    if (state.unitFilters.sort === 'win') return b.winRate - a.winRate;
    if (state.unitFilters.sort === 'cost') return b.cost - a.cost || a.avgPlacement - b.avgPlacement;
    return a.avgPlacement - b.avgPlacement;
  });

  document.getElementById('units-tbody').innerHTML = filtered.map((u, idx) => `
    <tr>
      <td class="muted">${idx + 1}</td>
      <td><div class="unit-cell">${renderHexUnit(u, [], {})}<div>${u.unlockVI ? `<div style="font-size:11px;color:var(--gold-bright);font-weight:500;">Mở khóa: ${esc(u.unlockVI)}</div>` : ''}</div></div></td>
      <td><div class="traits-strip">${(u.traitObjs || []).map((t) => `<span class="moba-tag" data-tip-trait="${esc(t.nameVI)}">${t.iconUrl ? `<img src="${esc(t.iconUrl)}" style="width:12px;height:12px;vertical-align:middle;margin-right:3px;" alt=""/>` : ''}${esc(t.nameVI)}</span>`).join('')}</div></td>
      <td><span class="moba-tier ${esc(u.tier)}" style="width:24px;height:27px;font-size:12px;">${esc(u.tier)}</span></td>
      <td class="${u.avgPlacement <= 4.0 ? 'metric-good' : ''}">${Number(u.avgPlacement).toFixed(2)}</td>
      <td><div>${Math.round(u.top4Rate)}%</div><div class="metric-bar-track" style="width:64px;"><div class="metric-bar-fill" style="width:${Math.round(u.top4Rate)}%"></div></div></td>
      <td>${Number(u.winRate).toFixed(1)}%</td>
      <td><div class="item-icons-row">${(u.bestItems || []).slice(0, 3).map((i) => `<img src="${esc(i.iconUrl || '')}" alt="" data-tip-item="${esc(i.nameVI)}" />`).join('')}</div></td>
    </tr>
  `).join('');
}

document.getElementById('units-search').addEventListener('input', (e) => { state.unitFilters.query = e.target.value; renderUnitsTable(); });
document.getElementById('units-cost-filters').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#units-cost-filters .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.unitFilters.cost = p.dataset.cost; renderUnitsTable();
});
document.getElementById('units-tier-filters').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#units-tier-filters .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.unitFilters.tier = p.dataset.tier; renderUnitsTable();
});
document.getElementById('units-sort').addEventListener('change', (e) => { state.unitFilters.sort = e.target.value; renderUnitsTable(); });

function renderItemsComponentBar() {
  const bar = document.getElementById('items-component-bar');
  bar.innerHTML = state.db.components.map((c) => `
    <button class="comp-btn ${state.itemFilters.component === c.nameVI ? 'active' : ''}" data-comp="${esc(c.nameVI)}">
      <img src="${esc(c.iconUrl)}" alt="${esc(c.shortLabel)}"/><span>${esc(c.shortLabel)}</span>
    </button>
  `).join('');
  bar.querySelectorAll('.comp-btn').forEach((b) => b.addEventListener('click', () => {
    state.itemFilters.component = state.itemFilters.component === b.dataset.comp ? 'all' : b.dataset.comp;
    renderItemsComponentBar(); renderItemsTable();
  }));
}

function renderItemsTable() {
  const q = norm(state.itemFilters.query);
  const filtered = state.db.items.filter((it) => {
    if (state.itemFilters.component !== 'all' && !(it.compositionVI || []).includes(state.itemFilters.component)) return false;
    if (state.itemFilters.category !== 'all' && !String(it.category).includes(state.itemFilters.category)) return false;
    return !q || norm(it.nameVI).includes(q) || norm(it.descVI).includes(q);
  });
  document.getElementById('items-tbody').innerHTML = filtered.slice(0, 80).map((it) => `
    <tr data-tip-item="${esc(it.nameVI)}">
      <td><div class="unit-cell"><img src="${esc(it.iconUrl)}" style="width:28px;height:28px;border-radius:6px;" alt=""/><div><div>${esc(it.nameVI)}</div><div class="muted" style="font-size:11px;font-weight:400;">${esc(it.category)}</div></div></div></td>
      <td>${(it.recipe || []).length === 2 ? `<div class="recipe-pill"><img src="${esc(it.recipe[0].iconUrl || '')}" alt=""/><span>+</span><img src="${esc(it.recipe[1].iconUrl || '')}" alt=""/></div>` : `<span class="muted">Đặc biệt</span>`}</td>
      <td><span class="moba-tier ${esc(it.tier)}" style="width:24px;height:27px;font-size:11px;">${esc(it.tier)}</span></td>
      <td class="${it.avgPlacement <= 4.15 ? 'metric-good' : ''}">${Number(it.avgPlacement).toFixed(2)}</td>
      <td>${Math.round(it.top4Rate)}%</td>
      <td class="muted" style="max-width:300px;font-size:12px;">${esc(it.descVI)}</td>
      <td><div class="item-icons-row">${(it.topHolders || []).map((h) => h.iconUrl ? `<img src="${esc(h.iconUrl)}" data-tip-unit="${esc(h.apiName)}" alt=""/>` : '').join('')}</div></td>
    </tr>
  `).join('');
}

function renderItemsMatrix10x10() {
  const comps = state.db.components || [];
  const lookup = new Map();
  for (const it of state.db.items || []) {
    if ((it.compositionVI || []).length !== 2) continue;
    const key = [it.compositionVI[0], it.compositionVI[1]].sort().join('::');
    if (!lookup.has(key)) lookup.set(key, it);
  }
  const headCols = comps.map((c) => `<th title="${esc(c.nameVI)}"><img class="matrix-hdr-img" src="${esc(c.iconUrl)}" alt="${esc(c.shortLabel)}"/></th>`).join('');
  const rowsHtml = comps.map((rComp, ri) => `
    <tr>
      <th title="${esc(rComp.nameVI)}"><img class="matrix-hdr-img" src="${esc(rComp.iconUrl)}" alt="${esc(rComp.shortLabel)}"/></th>
      ${comps.map((cComp, ci) => {
        const key = [rComp.nameVI, cComp.nameVI].sort().join('::');
        const it = lookup.get(key);
        return `<td>${it ? `<div class="matrix-cell ${ri === ci ? 'diag' : ''}" data-tip-item="${esc(it.nameVI)}"><img src="${esc(it.iconUrl)}" alt="${esc(it.nameVI)}"/></div>` : `<div class="matrix-cell muted">—</div>`}</td>`;
      }).join('')}
    </tr>
  `).join('');
  document.getElementById('items-matrix-wrap').innerHTML = `
    <div class="card-subhead">Ma Trận Ghép Đồ 10×10 Set 19 (Di chuột vào ô để xem công thức &amp; chỉ số)</div>
    <div class="table-wrap"><table class="item-matrix-table"><thead><tr><th></th>${headCols}</tr></thead><tbody>${rowsHtml}</tbody></table></div>
  `;
}

document.getElementById('items-view-mode').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#items-view-mode .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.itemFilters.mode = p.dataset.itemmode;
  document.getElementById('items-list-wrap').classList.toggle('hidden', state.itemFilters.mode !== 'list');
  document.getElementById('items-matrix-wrap').classList.toggle('hidden', state.itemFilters.mode !== 'matrix');
});
document.getElementById('items-search').addEventListener('input', (e) => { state.itemFilters.query = e.target.value; renderItemsTable(); });
document.getElementById('items-cat-filters').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#items-cat-filters .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.itemFilters.category = p.dataset.cat; renderItemsTable();
});

function renderAugmentsGrid() {
  const q = norm(state.augmentFilters.query);
  const rarityMap = { Silver: 'Bạc', Gold: 'Vàng', Prismatic: 'Kim Cương' };
  const filtered = state.db.augments.filter((a) => {
    if (state.augmentFilters.rarity !== 'all' && a.rarity !== state.augmentFilters.rarity) return false;
    if (state.augmentFilters.round !== 'all' && !(a.rounds || []).includes(state.augmentFilters.round)) return false;
    return !q || norm(a.nameVI).includes(q) || norm(a.descVI).includes(q);
  });
  document.getElementById('augments-grid').innerHTML = filtered.slice(0, 120).map((a) => `
    <div class="aug-card ${esc(a.rarity)}" data-tip-aug="${esc(a.apiName)}">
      <img src="${esc(a.iconUrl)}" alt="${esc(a.nameVI)}" loading="lazy"/>
      <div style="flex:1;min-width:0;">
        <div style="display:flex;justify-content:space-between;align-items:center;gap:6px;margin-bottom:4px;">
          <strong style="font-size:13px;">${esc(a.nameVI)}</strong>
          <span class="moba-tier ${esc(a.tier)}" style="width:22px;height:25px;font-size:11px;">${esc(a.tier)}</span>
        </div>
        <div style="display:flex;gap:5px;margin-bottom:5px;">
          <span class="moba-tag">${esc(rarityMap[a.rarity] || a.rarity)}</span>
          <span class="moba-tag">${esc((a.rounds || []).join(' · '))}</span>
        </div>
        <div class="muted" style="font-size:12px;">${esc(a.descVI)}</div>
      </div>
    </div>
  `).join('');
}
document.getElementById('augments-search').addEventListener('input', (e) => { state.augmentFilters.query = e.target.value; renderAugmentsGrid(); });
document.getElementById('augments-rarity-filters').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#augments-rarity-filters .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.augmentFilters.rarity = p.dataset.rarity; renderAugmentsGrid();
});
document.getElementById('augments-round-filters').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#augments-round-filters .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.augmentFilters.round = p.dataset.round; renderAugmentsGrid();
});

function renderCashoutsAndEncounters() {
  const pillsEl = document.getElementById('cashout-table-pills');
  const tables = state.db.cashoutTables || [];
  if (!tables.some((t) => t.id === state.cashoutId) && tables[0]) state.cashoutId = tables[0].id;
  pillsEl.innerHTML = tables.map((t) => `
    <button class="pill ${t.id === state.cashoutId ? 'active' : ''}" data-cashout="${esc(t.id)}" style="border:1px solid var(--border);background:${t.id === state.cashoutId ? 'var(--indigo)' : 'var(--surface)'};">
      ${esc(t.title)}
    </button>
  `).join('');
  pillsEl.querySelectorAll('[data-cashout]').forEach((b) => b.addEventListener('click', () => { state.cashoutId = b.dataset.cashout; renderCashoutsAndEncounters(); }));

  const active = tables.find((t) => t.id === state.cashoutId);
  document.getElementById('cashout-table-detail').innerHTML = active ? `
    <h3 style="margin:0 0 4px;">${esc(active.title)}</h3>
    <div class="muted" style="font-size:12.5px;margin-bottom:12px;">${esc(active.subtitle)}</div>
    ${active.tiers.map((tr) => `
      <div class="cashout-tier-row">
        <strong>${esc(tr.label)}</strong>
        <span style="color:var(--gold-bright);font-family:'JetBrains Mono',monospace;">${esc(tr.approxGold)}</span>
        <div>${tr.rewards.map((r) => `<span class="moba-tag" style="margin-right:5px;">${esc(r)}</span>`).join('')}</div>
      </div>
    `).join('')}
  ` : '';

  document.getElementById('encounters-grid').innerHTML = (state.db.encounters || []).map((en) => `
    <div class="moba-card">
      <div style="font-weight:700;font-size:14px;color:var(--gold-bright);margin-bottom:4px;">${esc(en.nameVI)}</div>
      <div class="muted" style="font-size:12px;">${esc(en.descVI)}</div>
    </div>
  `).join('');
}

// PRICING, CHECKOUT & ACCOUNT DASHBOARD
async function loadPlans() {
  const data = await api('/api/plans');
  state.plans = data.plans || [];
  state.sandboxAllowed = Boolean(data.sandboxAllowed);
  const grid = document.getElementById('pricing-grid');
  grid.innerHTML = state.plans.map((p) => {
    const isFree = p.priceVND <= 0;
    return `
      <div class="plan-card ${p.highlighted ? 'popular' : ''}">
        <span class="plan-badge">${esc(p.badge)}</span>
        <h3 style="margin:0;">${esc(p.name)}</h3>
        <div><div class="plan-price">${esc(formatVND(p.priceVND))}</div><div class="plan-usd">${isFree ? 'Không cần thẻ' : `(~$${p.priceUSD} USD) · ${p.maxDevices} máy Mac`}</div></div>
        <ul class="plan-features">${p.features.map((f) => `<li>${esc(f)}</li>`).join('')}</ul>
        <button class="btn ${p.highlighted ? 'btn-gold' : 'btn-indigo'} btn-full plan-select-btn" data-plan="${esc(p.id)}">${isFree ? 'Tải bản Starter' : `Chọn ${p.name}`}</button>
      </div>
    `;
  }).join('');
  grid.querySelectorAll('.plan-select-btn').forEach((btn) => btn.addEventListener('click', () => handlePlanClick(btn.dataset.plan)));
}
async function handlePlanClick(planId) {
  if (planId === 'free') { window.location.href = '/api/releases/download'; return; }
  if (!state.user) { state.pendingPlanIdAfterAuth = planId; openAuthModal('register'); return; }
  await startCheckout(planId);
}
async function startCheckout(planId) {
  try {
    const data = await api('/api/billing/checkout', { method: 'POST', body: JSON.stringify({ planId, paymentMethod: 'vietqr' }) });
    state.currentOrder = data.order;
    document.getElementById('ck-plan-name').textContent = data.order.planName;
    document.getElementById('ck-order-code').textContent = data.order.orderCode;
    document.getElementById('ck-amount').textContent = `${formatVND(data.order.amountVND)} ($${data.order.amountUSD})`;
    document.getElementById('ck-bank-id').textContent = data.vietqr.bankId;
    document.getElementById('ck-account-no').textContent = data.vietqr.accountNo;
    document.getElementById('ck-account-name').textContent = data.vietqr.accountName;
    document.getElementById('ck-memo').textContent = data.vietqr.memo;
    const qrImg = document.getElementById('ck-qr-img'), qrFallback = document.getElementById('ck-qr-fallback');
    qrImg.classList.remove('hidden'); qrFallback.classList.add('hidden');
    qrImg.src = data.vietqr.qrUrl;
    qrImg.onerror = () => { qrImg.classList.add('hidden'); qrFallback.textContent = `VietQR: ${data.vietqr.bankId} ${data.vietqr.accountNo} • ${data.vietqr.memo}`; qrFallback.classList.remove('hidden'); };
    document.getElementById('ck-sandbox-box').classList.toggle('hidden', !data.sandboxAllowed);
    document.getElementById('ck-pending-view').classList.remove('hidden');
    document.getElementById('ck-success-view').classList.add('hidden');
    document.getElementById('checkout-modal').classList.remove('hidden');
  } catch (err) { showToast(err.message); }
}
document.getElementById('btn-copy-memo').addEventListener('click', () => { navigator.clipboard?.writeText(document.getElementById('ck-memo').textContent); showToast('Đã chép nội dung CK!'); });
document.getElementById('btn-sandbox-confirm').addEventListener('click', async () => {
  if (!state.currentOrder) return;
  try {
    const res = await api('/api/billing/sandbox-confirm', { method: 'POST', body: JSON.stringify({ orderCode: state.currentOrder.orderCode }) });
    document.getElementById('ck-issued-key').textContent = res.licenseKey;
    document.getElementById('ck-pending-view').classList.add('hidden');
    document.getElementById('ck-success-view').classList.remove('hidden');
    await refreshDashboard();
  } catch (err) { showToast(err.message); }
});
document.getElementById('btn-copy-issued-key').addEventListener('click', () => { navigator.clipboard?.writeText(document.getElementById('ck-issued-key').textContent); showToast('Đã sao chép mã TFTP!'); });
document.getElementById('btn-goto-dashboard').addEventListener('click', () => { document.getElementById('checkout-modal').classList.add('hidden'); switchView('account'); });

async function refreshSessionUI() {
  const nav = document.getElementById('nav-actions');
  if (!state.user) {
    state.hasActivePro = false;
    nav.innerHTML = `<button class="btn btn-ghost btn-sm" id="btn-open-login">Đăng nhập</button><button class="btn btn-indigo btn-sm" id="btn-open-register">Đăng ký Plus</button>`;
    document.getElementById('btn-open-login').addEventListener('click', () => openAuthModal('login'));
    document.getElementById('btn-open-register').addEventListener('click', () => openAuthModal('register'));
    if (state.activeView === 'account') switchView('comps');
    renderFlexResults();
    return;
  }
  nav.innerHTML = `<button class="btn btn-ghost btn-sm" id="btn-open-account">${esc(state.user.displayName)}${state.user.role === 'admin' ? ' · Admin' : ''}</button>`;
  document.getElementById('btn-open-account').addEventListener('click', () => switchView('account'));
  await refreshDashboard();
}

async function refreshDashboard() {
  if (!state.user) return;
  try {
    const data = await api('/api/dashboard');
    state.hasActivePro = (data.licenses || []).some((l) => l.status === 'active');
    renderFlexResults();
    document.getElementById('dash-user-name').textContent = data.user.displayName;
    document.getElementById('dash-user-email').textContent = data.user.email;
    const licBox = document.getElementById('dash-licenses-list');
    licBox.innerHTML = !data.licenses.length
      ? `<div class="muted">Bạn chưa có gói Plus nào. <a href="#" id="dash-goto-plans" class="cyan-text">Chọn gói</a></div>`
      : data.licenses.map((l) => `<div class="item-row-box"><div><div style="font-weight:700;">${esc(l.planName)} <span class="moba-tag">${esc(l.status)}</span></div><div style="margin-top:4px;"><code>${esc(l.licenseKey)}</code></div><div class="muted" style="font-size:11.5px;margin-top:4px;">Tối đa ${l.maxDevices} máy Mac</div></div><button class="btn btn-gold btn-sm copy-key-btn" data-key="${esc(l.licenseKey)}">Chép mã</button></div>`).join('');
    document.getElementById('dash-goto-plans')?.addEventListener('click', (e) => { e.preventDefault(); switchView('pricing'); });
    licBox.querySelectorAll('.copy-key-btn').forEach((b) => b.addEventListener('click', () => { navigator.clipboard?.writeText(b.dataset.key); showToast('Đã chép mã bản quyền'); }));

    const devBox = document.getElementById('dash-devices-list');
    devBox.innerHTML = !data.devices.length
      ? `<div class="muted">Chưa có máy Mac nào kích hoạt mã TFTP.</div>`
      : data.devices.map((d) => `<div class="item-row-box"><div><div style="font-weight:700;">${esc(d.deviceName)}</div><div class="muted" style="font-size:11.5px;">Key: <code>${esc(d.licenseKey)}</code></div></div><button class="btn btn-danger-outline btn-xs unbind-dev-btn" data-id="${d.id}">Gỡ máy</button></div>`).join('');
    devBox.querySelectorAll('.unbind-dev-btn').forEach((b) => b.addEventListener('click', async () => { await api(`/api/licenses/devices/${b.dataset.id}`, { method: 'DELETE' }); showToast('Đã gỡ thiết bị!'); await refreshDashboard(); }));

    const ordersBody = document.getElementById('dash-orders-body');
    ordersBody.innerHTML = data.orders.length
      ? data.orders.map((o) => `<tr><td><code>${esc(o.orderCode)}</code></td><td>${esc(o.planName)}</td><td>${formatVND(o.amountVND)}</td><td>${esc(o.paymentMethod.toUpperCase())}</td><td>${o.status === 'paid' ? '<span class="metric-good">Đã thanh toán</span>' : '<span class="gold-text">Chờ thanh toán</span>'}</td><td>${o.status === 'pending' && state.sandboxAllowed ? `<button class="btn btn-gold btn-xs retry-pay-btn" data-code="${esc(o.orderCode)}">Xác nhận Sandbox</button>` : '—'}</td></tr>`).join('')
      : `<tr><td colspan="6" class="muted">Chưa có giao dịch nào.</td></tr>`;
    ordersBody.querySelectorAll('.retry-pay-btn').forEach((b) => b.addEventListener('click', async () => { await api('/api/billing/sandbox-confirm', { method: 'POST', body: JSON.stringify({ orderCode: b.dataset.code }) }); showToast('Đã kích hoạt!'); await refreshDashboard(); }));

    if (data.user.role === 'admin') { document.getElementById('admin-section').classList.remove('hidden'); await refreshAdminConsole(); }
    else document.getElementById('admin-section').classList.add('hidden');
  } catch { /* ignore */ }
}

async function refreshAdminConsole() {
  try {
    const adm = await api('/api/admin/overview');
    document.getElementById('admin-kpi-row').innerHTML = `
      <div class="kpi-box"><div class="kpi-val">${adm.stats.usersCount}</div><div class="kpi-lbl">Thành viên</div></div>
      <div class="kpi-box"><div class="kpi-val">${adm.stats.activeLicenses}</div><div class="kpi-lbl">Bản quyền Active</div></div>
      <div class="kpi-box"><div class="kpi-val">${formatVND(adm.stats.revenueVND)}</div><div class="kpi-lbl">Tổng doanh thu</div></div>
      <div class="kpi-box"><div class="kpi-val">${adm.stats.devicesCount}</div><div class="kpi-lbl">Máy Mac</div></div>
      <div class="kpi-box"><div class="kpi-val">${adm.stats.downloadsCount}</div><div class="kpi-lbl">Lượt tải .zip</div></div>
    `;
    document.getElementById('admin-ota-json').value = JSON.stringify(adm.otaHudLayouts, null, 2);
  } catch { /* ignore */ }
}
document.getElementById('btn-refresh-admin').addEventListener('click', refreshDashboard);
document.getElementById('admin-grant-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    const res = await api('/api/admin/licenses/grant', { method: 'POST', body: JSON.stringify({ email: document.getElementById('grant-email').value.trim(), planId: document.getElementById('grant-plan').value }) });
    document.getElementById('admin-grant-result').innerHTML = `Đã cấp mã: <code>${esc(res.licenseKey)}</code>`;
    await refreshAdminConsole(); await refreshDashboard();
  } catch (err) { document.getElementById('admin-grant-result').textContent = `Lỗi: ${err.message}`; }
});
document.getElementById('btn-save-ota').addEventListener('click', async () => {
  try { await api('/api/admin/ota-hud', { method: 'PUT', body: JSON.stringify({ layouts: JSON.parse(document.getElementById('admin-ota-json').value) }) }); showToast('Đã cập nhật OTA HUD!'); }
  catch (err) { showToast(`Lỗi JSON: ${err.message}`); }
});
document.getElementById('btn-logout').addEventListener('click', async () => { await api('/api/auth/logout', { method: 'POST' }); state.user = null; await refreshSessionUI(); showToast('Đã đăng xuất'); });

async function loadReleaseAndMeta() {
  try {
    const rel = await api('/api/releases/latest');
    if (rel.sizeMB > 0) document.getElementById('release-size-label').textContent = `Apple Silicon • v${rel.version} (${rel.sizeMB} MB)`;
    if (rel.sha256) document.getElementById('release-sha-pill').textContent = `SHA-256: ${rel.sha256.slice(0, 12)}...`;
    document.getElementById('release-dl-count').textContent = `${rel.downloadCount} lượt tải`;
  } catch { /* ignore */ }

  try {
    const full = await api('/api/meta/database');
    state.db = full;
    const setNum = String(full.tftSet || 'TFTSet19').replace('TFTSet', 'Mùa ');
    document.getElementById('header-set-pill').textContent = `${setNum} · Prismatic Tour`;
    document.getElementById('nav-count-comps').textContent = String(full.counts.comps || 63);
    document.getElementById('hero-kpi-comps').textContent = String(full.counts.comps || 63);
    document.getElementById('hero-kpi-units').textContent = String(full.counts.units || 94);
    if (full.totalMatchesAnalyzed) {
      document.getElementById('hero-kpi-matches').textContent = `${(full.totalMatchesAnalyzed / 1_000_000).toFixed(2)}M+`;
    }
    document.getElementById('meta-stats-summary').textContent = `${full.counts.comps} đội hình · ${full.counts.units} tướng · ${full.counts.artifacts} Tạo Tác`;

    populateTraitFilterSelect();
    renderSpotlightGrid();
    renderCompsList();
    renderOpenersView();
    renderBuilderView();
    renderFlexView();
    solveMultiTraitBoards();
    renderOrnnAugView();
    renderGPIView();
    renderUnitsTable();
    renderItemsComponentBar();
    renderItemsTable();
    renderItemsMatrix10x10();
    renderAugmentsGrid();
    renderCashoutsAndEncounters();
  } catch { /* ignore */ }
}

async function bootstrap() {
  await Promise.all([loadPlans(), loadReleaseAndMeta()]);
  try { state.user = (await api('/api/auth/me')).user; } catch { state.user = null; }
  await refreshSessionUI();
}

bootstrap();
