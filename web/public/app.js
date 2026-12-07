const LOCAL_MY_COMPS_KEY = 'tft_moba_my_comps_v1';

const state = {
  user: null,
  hasActivePro: false,
  plans: [],
  sandboxAllowed: true,
  activeView: 'comps',
  activeGuideCompId: null,
  db: {
    tftSet: 'TFTSet19',
    totalMatchesAnalyzed: 1563682,
    counts: { comps: 0, curatedPlaybooks: 0, units: 0, items: 0, augments: 0, artifacts: 0, encounters: 0 },
    components: [],
    comps: [],
    curatedPlaybooks: [],
    units: [],
    items: [],
    artifacts: [],
    augments: [],
    traits: [],
    encounters: [],
    cashoutTables: [],
    earlyOpeners: []
  },
  compSubTab: 'meta', // 'meta' | 'stats' | 'curated' | 'my-comps'
  compFilters: { query: '', tier: 'all', style: 'all', dmg: 'all', trait: 'all', sort: 'avg', items: [] },
  expandedComps: new Map(), // compId -> stepIndex
  recDrawerOpen: false,
  recComponents: [],
  myComps: [],
  guideState: { compId: null, stepIdx: null, itemTab: 'carries', mirrored: false },
  openerCondition: 'all',
  unitFilters: { query: '', cost: 'all', tier: 'all', sort: 'avg' },
  bisFilters: { query: '', cost: 'all' },
  itemFilters: { query: '', component: 'all', category: 'all', mode: 'list' },
  augmentFilters: { query: '', rarity: 'all', round: 'all' },
  artifactQuery: '',
  cashoutId: 'truedamage_bling',
  builder: {
    editingId: null,
    title: 'Đội Hình Tự Tạo Mùa 19',
    playstyle: 'Fast 8',
    notes: '',
    emblems: 0,
    activeStage: 'final', // 'early' | 'mid' | 'final'
    stages: {
      early: new Map(),
      mid: new Map(),
      final: new Map()
    },
    selectedCellKey: null,
    lastClickKey: null,
    lastClickTs: 0,
    draggingPayload: null,
    paletteMode: 'units', // 'units' | 'items'
    paletteQuery: '',
    sortBy: 'cost', // 'cost' | 'alpha'
    costFilter: 'all',
    traitFilter: 'all',
    itemCatFilter: 'all'
  },
  flexComponents: [],
  flexHeldUnitApis: [],
  flexUnitQuery: '',
  flexSelectedCompId: null,
  smeechConfig: { lv: 9, mode: 'smeech', emblems: 0, maxCost: 5 },
  ornnView: { mode: 'artifacts', query: '', selectedId: null },
  playersView: {
    tab: 'profile',
    region: 'VN2',
    lbRegion: 'VN2',
    lbFilter: '',
    matchFilter: 'all',
    matchQuery: '',
    unitViewMode: 'carry',
    expandedMatchIds: new Set(),
    pinnedSelf: (() => { try { return JSON.parse(localStorage.getItem('tftoverlay_self_riot') || 'null'); } catch { return null; } })(),
    leaderboard: null,
    profile: null,
    recent: [],
    riotStatus: null
  },
  authMode: 'register',
  pendingPlanIdAfterAuth: null,
  currentOrder: null
};

const VIEW_LABELS = {
  comps: 'Đội Hình Meta',
  'comp-guide': 'Giáo Án Đội Hình',
  openers: 'Giàn Trận Đầu Game (Stage 2)',
  builder: 'Team Builder Lục Giác 4×7',
  flex: 'Gợi Ý Xoay Bài Pro',
  smeech: 'Giải Bài 9 Tộc (Smeech)',
  'ornn-aug': 'Đồ Tạo Tác Ornn & Lõi Meta',
  gpi: 'Phân Tích GPI 5 Trục',
  database: 'Thư Viện Mùa 19',
  players: 'Tra Cứu & BXH',
  'mac-app': 'TFTOverlay macOS App',
  pricing: 'TFTOverlay Plus',
  account: 'Tài Khoản & Bản Quyền'
};

const EMPTY_HEX_SVG = `<svg class="hc-empty-svg" viewBox="0 0 56 62" aria-hidden="true"><polygon class="hc-empty-poly" points="28,1.5 54,16 54,46 28,60.5 2,46 2,16"/></svg>`;
const LOCK_ICON_SVG = `<svg width="9" height="9" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6"><rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/></svg>`;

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
  if (!el) return;
  el.textContent = msg;
  el.classList.remove('hidden');
  clearTimeout(showToast._timer);
  showToast._timer = setTimeout(() => el.classList.add('hidden'), 2600);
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

function unitIconFallback(apiName) {
  return `https://cdn.metatft.com/file/metatft/champions/${String(apiName).toLowerCase()}.png`;
}

function computeActiveTraitsClient(unitObjects, extraEmblems = 0) {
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
    out.push({ apiName: t.apiName, nameVI, descVI: t.descVI || '', isUnique: Boolean(t.isUnique), count, activeBp, breakpoints: bps, tierStyle, tierOrder, iconUrl: t.iconUrl });
  }
  const nonUniqueActive = out.filter((x) => !x.isUnique).length + extraEmblems;
  return {
    list: out.sort((a, b) => a.tierOrder - b.tierOrder || b.count - a.count),
    nonUniqueActive
  };
}

function renderTraitHexPill(tr, compact = false) {
  return `
    <span class="trait-hex-pill ${esc(tr.tierStyle)}" data-tip-trait="${esc(tr.nameVI)}">
      <span class="trait-hex-icon ${esc(tr.tierStyle)}">
        ${tr.iconUrl ? `<img src="${esc(tr.iconUrl)}" alt="${esc(tr.nameVI)}" loading="lazy" onerror="this.style.display='none'"/>` : ''}
      </span>
      <span>${tr.count}${compact ? '' : ' ' + esc(tr.nameVI)}</span>
    </span>
  `;
}

function renderCircularUnit(u, items = [], { threeStar = false, stars = 1, showName = true, showUnlock = true, lazy = true } = {}) {
  const starTxt = (threeStar || stars === 3) ? '★★★' : (stars === 2 ? '★★' : '');
  const unlockTip = u.unlockVI ? `Mở khóa Set 19: ${u.unlockVI}` : 'Tướng Mở Khóa Set 19';
  return `
    <div class="champ-circle-tile" data-tip-unit="${esc(u.apiName)}">
      ${starTxt ? `<div class="champ-stars-top">${starTxt}</div>` : ''}
      ${showUnlock && u.isUnlockable ? `<span class="champ-unlock-badge" title="${esc(unlockTip)}">${LOCK_ICON_SVG}</span>` : ''}
      <div class="champ-circle-frame cost-${esc(u.cost || 1)}">
        <img src="${esc(u.iconUrl || unitIconFallback(u.apiName))}" alt="${esc(u.nameVI)}" ${lazy ? 'loading="lazy"' : ''} onerror="this.style.opacity='0.25'" />
      </div>
      ${items && items.length ? `<div class="champ-items-dock">${items.slice(0, 3).filter((i) => i.iconUrl).map((i) => `<img src="${esc(i.iconUrl)}" alt="${esc(i.nameVI)}" data-tip-item="${esc(i.nameVI)}" ${lazy ? 'loading="lazy"' : ''} />`).join('')}</div>` : ''}
      ${showName ? `<div class="champ-name-lbl">${esc(u.nameVI)}</div>` : ''}
    </div>
  `;
}

function renderHoneycombBoard(positions, unitLookupMap, { unitItemsMap = null, threeStarSet = new Set(), starMap = null, coreSet = new Set(), interactive = false, selectedKey = null, size = 'normal' } = {}) {
  const posMap = new Map();
  for (const p of positions || []) posMap.set(`${p.row}-${p.col}`, p.unitApi);
  const sizeCls = size === 'mini' ? 'mini-board' : (size === 'builder' ? 'builder-board' : '');

  let html = '';
  for (let r = 0; r < 4; r++) {
    let rowHtml = '';
    for (let c = 0; c < 7; c++) {
      const key = `${r}-${c}`;
      const apiName = posMap.get(key);
      const u = apiName ? unitLookupMap.get(apiName) : null;
      const clickAttr = interactive ? `data-cell-key="${key}"` : '';
      if (u) {
        const items = unitItemsMap ? (unitItemsMap.get(apiName) || []) : (u.items || []);
        const stars = starMap ? (starMap.get(apiName) || 1) : (threeStarSet.has(apiName) ? 3 : 1);
        const starStr = stars === 3 ? '★★★' : (stars === 2 ? '★★' : '');
        const isCore = coreSet.has(apiName);
        rowHtml += `
          <div class="hc-slot ${selectedKey === key ? 'selected' : ''}" ${clickAttr} ${interactive ? `data-has-unit="1" draggable="true"` : ''} data-tip-unit="${esc(u.apiName)}">
            ${starStr ? `<div class="hc-stars">${starStr}</div>` : ''}
            ${isCore ? `<div class="hc-core-crown" title="Tướng Chủ Lực">★</div>` : ''}
            <div class="hc-hex-outer cost-${esc(u.cost || 1)} ${selectedKey === key ? 'selected' : ''}">
              <div class="hc-hex-inner">
                <img src="${esc(u.iconUrl || unitIconFallback(u.apiName))}" alt="${esc(u.nameVI)}" loading="lazy" onerror="this.style.opacity='0.25'" />
              </div>
            </div>
            ${items.length ? `<div class="hc-items-bar">${items.slice(0, 3).filter((i) => i.iconUrl).map((i, idx) => `<img src="${esc(i.iconUrl)}" alt="${esc(i.nameVI)}" data-tip-item="${esc(i.nameVI)}" ${interactive ? `data-item-idx="${idx}"` : ''} />`).join('')}</div>` : ''}
          </div>
        `;
      } else {
        rowHtml += `
          <div class="hc-slot ${selectedKey === key ? 'selected' : ''}" ${clickAttr}>
            ${EMPTY_HEX_SVG}
          </div>
        `;
      }
    }
    html += `<div class="hc-row ${r % 2 === 1 ? 'stagger' : ''}">${rowHtml}</div>`;
  }
  return `<div class="honeycomb-board ${sizeCls}">${html}</div>`;
}

// NAVIGATION & HASH ROUTING
function switchView(viewName, { updateHash = true } = {}) {
  state.activeView = viewName;
  hideTooltip();
  const navViewMatch = viewName === 'comp-guide' ? 'comps' : viewName;
  document.querySelectorAll('.rail-nav-btn[data-view]').forEach((t) => t.classList.toggle('active', t.dataset.view === navViewMatch));
  document.querySelectorAll('.hq-link[data-view]').forEach((t) => t.classList.toggle('active', t.dataset.view === navViewMatch));
  document.querySelectorAll('.app-view').forEach((s) => s.classList.toggle('hidden', s.id !== `view-${viewName}`));
  document.getElementById('topbar-view-label').textContent = VIEW_LABELS[viewName] || 'TFTOverlay';
  if (updateHash && viewName !== 'comp-guide') {
    const nextHash = `#${viewName}`;
    if (window.location.hash !== nextHash) history.replaceState(null, '', nextHash);
  }
  if (viewName === 'players' && !state.playersView.profile) {
    if (state.playersView.pinnedSelf?.riotId) {
      lookupPlayerAndRender(state.playersView.pinnedSelf.region, state.playersView.pinnedSelf.riotId, { updateHash: false });
    } else if (state.playersView.tab === 'profile') {
      renderPlayerProfileCard(null);
      activatePlayersTab('leaderboard');
    }
  }
  window.scrollTo({ top: 0, behavior: 'instant' });
}

document.querySelector('.moba-rail').addEventListener('click', (e) => {
  const btn = e.target.closest('.rail-nav-btn[data-view]');
  if (btn) switchView(btn.dataset.view);
});
document.querySelector('.header-quick-nav').addEventListener('click', (e) => {
  const btn = e.target.closest('.hq-link[data-view]');
  if (btn) switchView(btn.dataset.view);
});
document.getElementById('brand-home-link').addEventListener('click', (e) => {
  e.preventDefault();
  activateCompSubTab('meta');
  switchView('comps');
});
document.getElementById('btn-header-plus').addEventListener('click', () => switchView('pricing'));
document.getElementById('btn-goto-pricing')?.addEventListener('click', () => switchView('pricing'));
document.getElementById('hero-btn-builder')?.addEventListener('click', () => switchView('builder'));
document.getElementById('rail-btn-search')?.addEventListener('click', () => document.getElementById('global-search').focus());

// GLOBAL SEARCH (⌘K)
const globalSearchEl = document.getElementById('global-search');
const globalPopEl = document.getElementById('global-search-popover');
document.addEventListener('keydown', (e) => {
  if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
    e.preventDefault();
    globalSearchEl.focus();
  }
  if (e.key === 'Escape') {
    globalPopEl.classList.add('hidden');
    document.getElementById('items-filter-popover')?.classList.add('hidden');
  }
});

globalSearchEl.addEventListener('input', (e) => {
  const rawVal = e.target.value.trim();
  const q = norm(rawVal);
  if (q.length < 2) { globalPopEl.classList.add('hidden'); return; }
  const hits = [];
  if (rawVal.includes('#')) {
    hits.push({ label: `🔍 Tra cứu người chơi "${rawVal}"`, tag: `Hồ sơ ${state.playersView.region}`, view: 'player-lookup', riotId: rawVal });
  }
  for (const c of state.db.curatedPlaybooks) {
    if (norm(c.title).includes(q)) hits.push({ label: `★ ${c.title}`, tag: `Giáo Án · Tier ${c.tier}`, view: 'comp-guide', compId: c.id });
  }
  for (const c of state.db.comps) {
    if (norm(c.title).includes(q)) hits.push({ label: c.title, tag: `Đội hình · Tier ${c.tier}`, view: 'comp-guide', compId: c.id });
  }
  for (const u of state.db.units) if (norm(u.nameVI).includes(q)) hits.push({ label: `${u.nameVI} (${u.cost}v)`, tag: 'Tướng Mùa 19', view: 'database', dbtab: 'units', query: u.nameVI });
  for (const a of state.db.artifacts) if (norm(a.nameVI).includes(q)) hits.push({ label: a.nameVI, tag: 'Tạo Tác Ornn', view: 'ornn-aug', id: a.apiName });
  for (const aug of state.db.augments) if (norm(aug.nameVI).includes(q)) hits.push({ label: aug.nameVI, tag: `Lõi · ${aug.tier}`, view: 'database', dbtab: 'augments', query: aug.nameVI });
  if (!rawVal.includes('#')) {
    hits.push({ label: `🔍 Tra cứu Riot ID "${rawVal}" trên ${state.playersView.region}`, tag: 'Hồ sơ Người chơi', view: 'player-lookup', riotId: rawVal });
  }

  globalPopEl.innerHTML = hits.slice(0, 12).map((h, i) => `
    <div class="gs-item" data-gs-idx="${i}"><span>${esc(h.label)}</span><span class="style-pill">${esc(h.tag)}</span></div>
  `).join('') || `<div class="gs-item muted">Không có kết quả cho "${esc(e.target.value)}"</div>`;
  globalPopEl._hits = hits.slice(0, 12);
  globalPopEl.classList.remove('hidden');
});

globalSearchEl.addEventListener('keydown', (e) => {
  if (e.key === 'Enter' && globalSearchEl.value.includes('#')) {
    e.preventDefault();
    globalPopEl.classList.add('hidden');
    lookupPlayerAndRender(state.playersView.region, globalSearchEl.value.trim());
  }
});

globalPopEl.addEventListener('click', (e) => {
  const row = e.target.closest('.gs-item');
  if (!row || !globalPopEl._hits) return;
  const hit = globalPopEl._hits[Number(row.dataset.gsIdx)];
  if (!hit) return;
  globalPopEl.classList.add('hidden');
  if (hit.view === 'player-lookup') {
    lookupPlayerAndRender(state.playersView.region, hit.riotId);
  } else if (hit.view === 'comp-guide') {
    openCompGuide(hit.compId);
  } else if (hit.view === 'database') {
    switchView('database');
    activateDbTab(hit.dbtab);
    if (hit.dbtab === 'units') { state.unitFilters.query = hit.query; document.getElementById('units-search').value = hit.query; renderUnitsTable(); }
    if (hit.dbtab === 'augments') { state.augmentFilters.query = hit.query; document.getElementById('augments-search').value = hit.query; renderAugmentsGrid(); }
  } else if (hit.view === 'ornn-aug') {
    switchView('ornn-aug');
    state.ornnView.mode = 'artifacts'; state.ornnView.selectedId = hit.id; renderOrnnAugView();
  }
});

document.addEventListener('click', (e) => {
  if (!e.target.closest('.global-search-wrap')) globalPopEl.classList.add('hidden');
  if (!e.target.closest('.items-filter-anchor')) document.getElementById('items-filter-popover')?.classList.add('hidden');
});

// FLOATING GAME TOOLTIP ENGINE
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
  const iEl = e.target.closest('[data-tip-item]');
  const uEl = e.target.closest('[data-tip-unit]');
  const tEl = e.target.closest('[data-tip-trait]');
  const aEl = e.target.closest('[data-tip-aug]');
  let html = '';

  if (iEl) {
    const nm = iEl.dataset.tipItem;
    const it = state.db.items.find((x) => x.nameVI === nm) || state.db.components.find((x) => x.nameVI === nm);
    if (!it) return;
    html = `
      <div class="tip-body">
        <div style="display:flex;align-items:center;gap:9px;">
          <img src="${esc(it.iconUrl)}" style="width:36px;height:36px;border-radius:6px;border:1px solid var(--gold);" alt=""/>
          <div>
            <strong style="font-size:13px;color:var(--gold);">${esc(it.nameVI)}</strong>
            <div class="muted" style="font-size:11px;">${esc(it.category || 'Mảnh thành phần')}${it.tier ? ` · Tier ${esc(it.tier)} · TB ${Number(it.avgPlacement).toFixed(2)}` : ''}</div>
          </div>
        </div>
        ${(it.recipe || []).length === 2 ? `<div class="recipe-pill" style="margin-top:8px;"><img src="${esc(it.recipe[0].iconUrl || '')}" alt=""/><span>${esc(it.recipe[0].nameVI)}</span><span>+</span><img src="${esc(it.recipe[1].iconUrl || '')}" alt=""/><span>${esc(it.recipe[1].nameVI)}</span></div>` : ''}
        <div class="tip-desc">${esc(it.descVI || 'Mảnh trang bị cơ bản để ghép đồ chuẩn.')}</div>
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
            <div style="font-size:11px;color:var(--gold);">${esc((u.traitsVI || []).join(' · '))}</div>
          </div>
          <span class="style-pill" style="color:var(--gold);border:1px solid rgba(242,191,67,0.45);">${u.cost} Vàng</span>
        </div>
      </div>
      <div class="tip-body">
        <div style="display:flex;justify-content:space-between;font-size:11.5px;margin-bottom:6px;">
          <span>TB Hạng: <strong class="metric-good">${Number(u.avgPlacement).toFixed(2)}</strong></span>
          <span>Top 4: <strong>${Math.round(u.top4Rate)}%</strong></span>
          <span>Thắng: <strong>${Number(u.winRate).toFixed(1)}%</strong></span>
        </div>
        ${u.unlockVI ? `<div style="color:var(--gold);font-size:11px;margin-bottom:6px;">Mở khóa: ${esc(u.unlockVI)}</div>` : ''}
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

// SHARED DATA LOOKUP HELPERS
function findCompOrPlaybookById(id) {
  return (state.db.curatedPlaybooks || []).find((x) => x.id === id)
    || (state.db.comps || []).find((x) => x.id === id)
    || (state.db.comps || []).find((x) => x.curatedPlaybookId === id);
}

function loadCompIntoBuilder(unitApis, positions = [], carryItemLookup = new Map(), meta = {}) {
  const byApi = new Map(state.db.units.map((u) => [u.apiName, u]));
  state.builder.editingId = meta.editingId || null;
  state.builder.title = meta.title || 'Đội Hình Tùy Chỉnh';
  state.builder.playstyle = meta.playstyle || 'Fast 8';
  state.builder.notes = meta.notes || '';
  state.builder.emblems = Number(meta.emblems || 0);
  state.builder.stages.early.clear();
  state.builder.stages.mid.clear();
  state.builder.stages.final.clear();
  state.builder.activeStage = 'final';
  state.builder.selectedCellKey = null;

  if (Array.isArray(meta.slots) && meta.slots.length) {
    for (const s of meta.slots.slice(0, 10)) {
      const u = byApi.get(s.apiName);
      if (!u) continue;
      const allItemRecords = [...(state.db.items || []), ...(state.db.artifacts || [])];
      const resolveItemRec = (x) => {
        const key = x?.nameVI || x?.apiName || x;
        return allItemRecords.find((it) => it.apiName === key || it.nameVI === key);
      };
      const mappedItems = (s.items || []).slice(0, 3).map(resolveItemRec).filter(Boolean);
      state.builder.stages.final.set(`${s.row}-${s.col}`, { apiName: u.apiName, star: s.star || 1, isCore: Boolean(s.isCore), items: mappedItems });
    }
    if (meta.stages) {
      for (const stKey of ['early', 'mid']) {
        for (const s of (meta.stages[stKey] || []).slice(0, 10)) {
          const u = byApi.get(s.apiName);
          if (!u) continue;
          const allItemRecords = [...(state.db.items || []), ...(state.db.artifacts || [])];
          const mappedItems = (s.items || []).slice(0, 3).map((x) => {
            const key = x?.nameVI || x?.apiName || x;
            return allItemRecords.find((it) => it.apiName === key || it.nameVI === key);
          }).filter(Boolean);
          state.builder.stages[stKey].set(`${s.row}-${s.col}`, { apiName: u.apiName, star: s.star || 1, isCore: Boolean(s.isCore), items: mappedItems });
        }
      }
    }
  } else {
    const placed = (positions && positions.length)
      ? positions
      : (unitApis || []).slice(0, 10).map((apiName, i) => ({ unitApi: apiName, row: i < 4 ? 0 : 3, col: i % 7 }));
    for (const p of placed.slice(0, 10)) {
      const u = byApi.get(p.unitApi);
      if (!u) continue;
      const rawItems = carryItemLookup.get(p.unitApi) || [];
      const mappedItems = rawItems.slice(0, 3).map((x) => state.db.items.find((it) => it.nameVI === (x.nameVI || x))).filter(Boolean);
      state.builder.stages.final.set(`${p.row}-${p.col}`, {
        apiName: u.apiName,
        star: meta.threeStarSet?.has(u.apiName) ? 3 : 1,
        isCore: carryItemLookup.has(u.apiName),
        items: mappedItems
      });
    }
    // Pre-populate early and mid stage tabs if source comp provided stages
    if (Array.isArray(meta.compSteps) && meta.compSteps.length >= 2) {
      const earlyStp = meta.compSteps[0];
      const midStp = meta.compSteps[Math.min(1, meta.compSteps.length - 1)];
      for (const p of (earlyStp.positions || []).slice(0, 10)) {
        const u = byApi.get(p.unitApi);
        if (u) state.builder.stages.early.set(`${p.row}-${p.col}`, { apiName: u.apiName, star: 1, isCore: false, items: [] });
      }
      for (const p of (midStp.positions || []).slice(0, 10)) {
        const u = byApi.get(p.unitApi);
        if (u) state.builder.stages.mid.set(`${p.row}-${p.col}`, { apiName: u.apiName, star: 1, isCore: false, items: [] });
      }
    }
  }

  document.getElementById('builder-comp-title').value = state.builder.title;
  document.getElementById('builder-playstyle').value = Array.from(document.getElementById('builder-playstyle').options).some((o) => o.value === state.builder.playstyle)
    ? state.builder.playstyle : 'Fast 8';
  document.getElementById('builder-notes-input').value = state.builder.notes;
  document.querySelectorAll('#builder-stage-tabs .pill').forEach((p) => p.classList.toggle('active', p.dataset.bstage === 'final'));
  switchView('builder');
  renderBuilderView();
}

// =========================================================================
// VIEW 1: TEAM COMPS HUB (TIER LIST, STATS, CURATED, MY COMPS, RECOMMENDER)
// =========================================================================
function activateCompSubTab(tabName) {
  state.compSubTab = tabName;
  document.querySelectorAll('#comps-subtabs .u-tab').forEach((t) => t.classList.toggle('active', t.dataset.comptab === tabName));
  document.getElementById('comps-pane-meta').classList.toggle('hidden', tabName !== 'meta' && tabName !== 'curated');
  document.getElementById('comps-pane-stats').classList.toggle('hidden', tabName !== 'stats');
  document.getElementById('comps-pane-my').classList.toggle('hidden', tabName !== 'my-comps');
  document.getElementById('comps-filter-bar').classList.toggle('hidden', tabName === 'my-comps');
  if (tabName === 'stats') renderCompsStatsTable();
  else if (tabName === 'my-comps') renderMyCompsList();
  else renderCompsList();
}

document.getElementById('comps-subtabs').addEventListener('click', (e) => {
  const btn = e.target.closest('.u-tab');
  if (btn) activateCompSubTab(btn.dataset.comptab);
});

function populateTraitFilterSelect() {
  const sel = document.getElementById('comps-trait-filter');
  const traits = (state.db.traits || []).filter((t) => !t.isUnique).sort((a, b) => a.nameVI.localeCompare(b.nameVI, 'vi'));
  const html = `<option value="all">Mọi Tộc / Hệ</option>` + traits.map((t) => `<option value="${esc(t.nameVI)}">${esc(t.nameVI)}</option>`).join('');
  sel.innerHTML = html;
  const builderTraitSel = document.getElementById('builder-trait-select');
  if (builderTraitSel) builderTraitSel.innerHTML = `<option value="all">✱ Mọi Tộc / Hệ</option>` + traits.map((t) => `<option value="${esc(t.nameVI)}">${esc(t.nameVI)}</option>`).join('');
}

function renderTrendBadgeHTML(c) {
  if (!c?.patchTrendLabelVI) return '';
  const cls = String(c.patchTrend || '').startsWith('situational') ? 'situational' : (c.patchTrend || 'stable');
  return `<span class="trend-pill ${esc(cls)}">${esc(c.patchTrendLabelVI)}</span>`;
}

function renderAugmentPriorityStripHTML(c) {
  if (!(c?.augmentPriority || []).length) return '';
  return `
    <div class="aug-prio-strip">
      <span class="muted">Ưu tiên nhóm Lõi:</span>
      ${c.augmentPriority.map((p, idx) => `
        ${idx > 0 ? '<span class="priority-arrow">›</span>' : ''}
        <span class="aug-prio-tag">${esc(p.labelVI)}</span>
      `).join('')}
    </div>
  `;
}

function renderStageNotesHTML(c) {
  const sn = c?.stageNotes;
  if (!sn || (!sn.stage2VI && !sn.stage3VI && !sn.stage4VI)) return '';
  return `
    <div class="stage-notes-3col">
      ${sn.stage2VI ? `<div class="stage-note-box"><strong>STAGE 2 · ĐẦU TRẬN</strong><p>${esc(sn.stage2VI)}</p></div>` : ''}
      ${sn.stage3VI ? `<div class="stage-note-box"><strong>STAGE 3 · GIỮA TRẬN</strong><p>${esc(sn.stage3VI)}</p></div>` : ''}
      ${sn.stage4VI ? `<div class="stage-note-box"><strong>STAGE 4+ · XOAY BÀI &amp; CHỐT</strong><p>${esc(sn.stage4VI)}</p></div>` : ''}
    </div>
  `;
}

function renderMaxCapSwapsHTML(c) {
  const swaps = c?.maxCapSwaps || [];
  const alts = c?.altBuilds || [];
  if (!swaps.length && !alts.length) return '';
  return `
    <div style="margin-top:10px;">
      ${swaps.length ? `
        <div class="micro-label" style="margin-bottom:6px;">MỞ TRẦN CẤP 9 / 10 (MAX CAP)</div>
        <div class="cap-swaps-row">
          ${swaps.slice(0, 4).map((sw) => `
            <div class="cap-swap-chip">
              ${(sw.fromUnits || []).length
                ? `${sw.fromUnits.map((u) => `<img src="${esc(u.iconUrl)}" data-tip-unit="${esc(u.apiName)}" alt=""/><span>${esc(u.nameVI)}</span>`).join('')} <span class="priority-arrow" style="color:var(--gold);">➔</span>`
                : `<span class="pro-tier-pill">+Lv9</span>`}
              <img src="${esc(sw.toUnit?.iconUrl || '')}" data-tip-unit="${esc(sw.toUnit?.apiName || '')}" alt=""/>
              <strong>${esc(sw.toUnit?.nameVI || '')}</strong>
            </div>
          `).join('')}
        </div>
      ` : ''}
      ${alts.length ? `
        <div class="micro-label" style="margin:10px 0 6px;">BIẾN THỂ TẠO TÁC / ẤN (ALT BUILDS)</div>
        <div class="cap-swaps-row">
          ${alts.slice(0, 3).map((ab) => `
            <div class="cap-swap-chip">
              <img src="${esc(ab.iconUrl)}" data-tip-unit="${esc(ab.unitApi)}" alt=""/>
              <strong>${esc(ab.unitNameVI)}:</strong>
              ${(ab.items || []).map((it) => `<img src="${esc(it.iconUrl || '')}" data-tip-item="${esc(it.nameVI)}" style="border-radius:4px;" alt=""/>`).join('')}
            </div>
          `).join('')}
        </div>
      ` : ''}
    </div>
  `;
}

function render4LayerBISHTML(bis) {
  if (!bis) return '';
  const layers = [
    { title: '3 ĐỒ ĐÚC CHUẨN', items: bis.coreCraftables || [] },
    { title: 'ĐỒ LINH HOẠT', items: bis.flexCraftables || [] },
    { title: 'ĐẬP BÚA ÁNH SÁNG', items: bis.radiants || [] },
    { title: 'TẠO TÁC ORNN HỢP NHẤT', items: bis.artifacts || [] }
  ].filter((l) => l.items.length > 0);
  if (!layers.length) return '';
  return `
    <div class="bis-4layer-grid">
      ${layers.map((ly) => `
        <div class="bis-layer-box">
          <div class="micro-label">${esc(ly.title)}</div>
          <div class="bis-layer-items">
            ${ly.items.map((it) => `
              <span class="bis-item-chip" data-tip-item="${esc(it.nameVI)}">
                ${it.iconUrl ? `<img src="${esc(it.iconUrl)}" alt=""/>` : ''}
                <span>${esc(it.nameVI)}</span>
              </span>
            `).join('')}
          </div>
        </div>
      `).join('')}
    </div>
  `;
}

function getFilteredComps() {
  const q = norm(state.compFilters.query);
  const standaloneCurated = (state.db.curatedPlaybooks || []).filter((pb) => !pb.linkedCompId);
  const basePool = state.compSubTab === 'curated'
    ? (state.db.curatedPlaybooks || [])
    : [...standaloneCurated, ...(state.db.comps || [])];

  const selectedItems = state.compFilters.items || [];

  const filtered = basePool.filter((c) => {
    if (state.compFilters.tier !== 'all') {
      if (state.compFilters.tier === 'X') {
        if (c.tier !== 'X' && c.proTier !== 'X') return false;
      } else if (c.tier !== state.compFilters.tier) {
        return false;
      }
    }
    if (state.compFilters.style !== 'all') {
      if (state.compFilters.style === 'trend:up') {
        if (c.patchTrend !== 'rising' && c.patchTrend !== 'new') return false;
      } else if (state.compFilters.style.startsWith('dmg:')) {
        const wanted = state.compFilters.style.slice(4);
        if (!String(c.damageType || '').includes(wanted)) return false;
      } else if (!String(c.style || '').toLowerCase().includes(state.compFilters.style.toLowerCase())) {
        return false;
      }
    }
    if (state.compFilters.trait !== 'all' && !(c.activeTraits || []).some((t) => t.nameVI === state.compFilters.trait)) return false;
    if (selectedItems.length > 0) {
      const compItemSet = new Set();
      for (const cr of c.carries || []) {
        for (const it of cr.items || []) {
          compItemSet.add(it.nameVI);
          for (const rc of it.recipe || []) compItemSet.add(rc.nameVI);
        }
      }
      for (const cp of c.componentCounts || []) compItemSet.add(cp.nameVI);
      if (!selectedItems.every((nm) => compItemSet.has(nm))) return false;
    }
    if (!q) return true;
    if (norm(c.title).includes(q)) return true;
    if ((c.topTraits || []).some((t) => norm(t).includes(q))) return true;
    return (c.units || []).some((u) => norm(u.nameVI).includes(q));
  }).slice();

  if (state.compSubTab !== 'curated' || state.compFilters.sort !== 'avg') {
    filtered.sort((a, b) => {
      if (state.compFilters.sort === 'top4') return b.top4Rate - a.top4Rate;
      if (state.compFilters.sort === 'win') return b.winRate - a.winRate;
      if (state.compFilters.sort === 'pick') return b.pickRate - a.pickRate;
      return a.avgPlacement - b.avgPlacement;
    });
  }
  return filtered;
}

function renderAugments3x3HTML(c) {
  const byR = c.augmentsByRarity || { Silver: [], Gold: [], Prismatic: [] };
  const cols = [
    { key: 'Silver', label: 'BẠC' },
    { key: 'Gold', label: 'VÀNG' },
    { key: 'Prismatic', label: 'K.CƯƠNG' }
  ];
  return `
    <div class="aug-3tier-grid">
      ${cols.map((col) => `
        <div class="aug-tier-col">
          <div class="aug-tier-hdr">${col.label}</div>
          ${(byR[col.key] || []).slice(0, 3).map((ag) => `
            <span class="aug-square-chip ${esc(col.key)}" data-tip-aug="${esc(ag.apiName)}">
              <img src="${esc(ag.iconUrl)}" alt="${esc(ag.nameVI)}" loading="lazy" />
            </span>
          `).join('')}
        </div>
      `).join('')}
    </div>
  `;
}

function renderLevelTimelineHTML(c) {
  const steps = c.levelingSteps || [];
  return `
    <div class="moba-level-timeline">
      <span class="micro-label" style="margin:0 4px 0 0;">LỘ TRÌNH CẤP:</span>
      ${steps.map((lv, idx) => `
        ${idx > 0 ? '<span class="priority-arrow">›</span>' : ''}
        <div class="lv-node ${lv.level >= 8 ? 'key' : ''}" title="${esc(lv.action)}">
          <span class="lv-num">${lv.level}</span>
          <div class="lv-stage-meta">
            <strong>${esc(lv.stage)}</strong>
            <span class="muted">${esc(lv.action.split('·')[0].trim().slice(0, 26))}</span>
          </div>
        </div>
      `).join('')}
    </div>
  `;
}

function renderCompsList() {
  hideTooltip();
  const filtered = getFilteredComps();
  const unitMap = new Map(state.db.units.map((u) => [u.apiName, u]));
  const el = document.getElementById('comps-list');

  el.innerHTML = filtered.map((c) => {
    const isExpanded = state.expandedComps.has(c.id);
    const stepIdx = Math.min(state.expandedComps.get(c.id) ?? Math.max(0, (c.steps || []).length - 1), Math.max(0, (c.steps || []).length - 1));
    const step = (c.steps || [])[stepIdx];
    const diffCls = c.difficulty === 'Dễ' ? 'easy' : (c.difficulty === 'Khó' ? 'hard' : 'medium');
    const starSet = new Set(c.threeStarApis || []);
    const displayTier = c.isSituational ? 'X' : c.tier;
    const carouselList = (c.proCarouselChain && c.proCarouselChain.length) ? c.proCarouselChain : (c.carouselPriority || []);

    let detailHTML = '';
    if (isExpanded && step) {
      const compUnitMap = new Map();
      for (const u of c.units || []) compUnitMap.set(u.apiName, u);
      for (const [k, v] of unitMap) if (!compUnitMap.has(k)) compUnitMap.set(k, v);
      const itemMap = new Map();
      for (const cr of c.carries || []) itemMap.set(cr.unitApi, cr.items || []);
      for (const h of step.itemHolders || []) itemMap.set(h.holderApi, h.items || []);

      const leadCarry = c.carries?.[0];
      const fallbackDesc = `Đội hình ${c.style} (${c.damageType}) xoay quanh ${(c.topTraits || []).slice(0, 2).join(' + ')}${leadCarry ? ` với chủ lực ${leadCarry.unitNameVI}` : ''}. Hạng TB ${Number(c.avgPlacement).toFixed(2)} · Top 4 ${Math.round(c.top4Rate)}%.`;

      detailHTML = `
        <div class="comp-detail">
          <div class="drawer-top-bar">
            <div>
              <div class="micro-label" style="margin-bottom:4px;">TỔNG QUAN CHIẾN THUẬT</div>
              <div class="drawer-general-note">${esc(c.curatedGuide?.generalNote || c.stageNotes?.generalVI || fallbackDesc)}</div>
            </div>
            <div class="drawer-cta-cluster">
              <button class="btn btn-gold btn-sm open-guide-btn" data-comp-id="${esc(c.id)}">Xem Giáo Án Chi Tiết</button>
              <button class="btn btn-primary btn-sm push-mac-comp-btn" data-comp-id="${esc(c.id)}">Đẩy sang App Mac</button>
              <button class="btn btn-dark btn-sm send-to-builder-btn" data-comp-id="${esc(c.id)}">Sửa trong Builder</button>
              <button class="btn btn-dark btn-sm copy-comp-code-btn" data-code="${esc(c.teamCode)}" data-title="${esc(c.title)}">Chép mã 02...</button>
            </div>
          </div>

          <div class="drawer-3col">
            <div>
              <div class="micro-label">TỘC / HỆ KÍCH HOẠT</div>
              <div class="synergy-hex-grid" style="margin-bottom:14px;">
                ${(c.activeTraits || []).map((tr) => renderTraitHexPill(tr)).join('')}
              </div>
              <div class="micro-label">ƯU TIÊN ĐI CHỢ</div>
              <div class="carousel-chain" style="margin-bottom:14px;">
                ${carouselList.map((cp, idx) => `
                  ${idx > 0 ? '<span class="priority-arrow">›</span>' : ''}
                  <span class="car-item-box" data-tip-item="${esc(cp.nameVI)}"><img src="${esc(cp.iconUrl || '')}" alt="${esc(cp.shortLabel || cp.nameVI)}" /></span>
                `).join('')}
              </div>
              <div class="micro-label">TƯỚNG CHỦ LỰC</div>
              <div style="display:flex;gap:8px;flex-wrap:wrap;">
                ${(c.carries || []).slice(0, 3).map((cr) => {
                  const uObj = compUnitMap.get(cr.unitApi) || { apiName: cr.unitApi, nameVI: cr.unitNameVI, cost: cr.cost, iconUrl: cr.iconUrl };
                  return renderCircularUnit(uObj, cr.items || [], { threeStar: starSet.has(cr.unitApi), showUnlock: false });
                }).join('')}
              </div>
            </div>

            <div>
              <div class="micro-label">LÕI KHUYÊN DÙNG</div>
              ${renderAugmentPriorityStripHTML(c)}
              ${renderAugments3x3HTML(c)}
            </div>

            <div>
              <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px;margin-bottom:8px;">
                <span class="micro-label" style="margin:0;">ĐỘI HÌNH &amp; VỊ TRÍ (${esc(step.title)})</span>
                <div class="filter-pills">
                  ${(c.steps || []).map((s, idx) => `
                    <button class="pill step-switch-btn ${idx === stepIdx ? 'active' : ''}" data-comp-id="${esc(c.id)}" data-step-idx="${idx}">
                      Lv.${s.targetLevel}
                    </button>
                  `).join('')}
                </div>
              </div>
              ${renderHoneycombBoard(step.positions, compUnitMap, {
                unitItemsMap: itemMap,
                threeStarSet: starSet,
                coreSet: new Set((c.carries || []).map((x) => x.unitApi))
              })}
            </div>
          </div>

          ${renderLevelTimelineHTML(c)}
          ${renderStageNotesHTML(c)}
          ${renderMaxCapSwapsHTML(c)}
        </div>
      `;
    }

    return `
      <div class="comp-card ${isExpanded ? 'expanded' : ''}">
        <div class="comp-row" data-toggle-comp="${esc(c.id)}">
          ${c.splashUrl ? `<div class="comp-row-bg-art" style="background-image:url('${esc(c.splashUrl)}')"></div>` : ''}
          <div class="comp-tier-strip ${esc(displayTier)}">
            <span class="moba-tier ${esc(displayTier)}">${esc(displayTier)}</span>
          </div>

          <div class="comp-row-info">
            <div class="comp-title-line">
              <a href="#comp/${esc(c.id)}" class="comp-title-link" data-open-guide="${esc(c.id)}">
                <span class="comp-title-text">${esc(c.title)}</span>
              </a>
            </div>
            <div class="comp-meta-chips">
              <span class="diff-pill ${diffCls}">${esc(c.difficulty)}</span>
              <span class="style-pill">19.1b</span>
              <span class="style-pill">${esc(c.style)}</span>
              ${c.isCurated ? `<span class="curated-pill-badge">★ Giáo Án</span>` : ''}
              ${renderTrendBadgeHTML(c)}
            </div>
          </div>

          <div class="comp-champions-strip">
            ${(c.units || []).slice(0, 10).map((u) => renderCircularUnit(u, u.items || [], { threeStar: starSet.has(u.apiName) })).join('')}
          </div>

          <div class="comp-row-actions">
            <div class="comp-row-metrics-mini">
              <span class="${c.avgPlacement <= 4.05 ? 'metric-good' : ''}">TB ${Number(c.avgPlacement).toFixed(2)}</span>
              <span class="muted">Top4 ${Math.round(c.top4Rate)}%</span>
            </div>
            <button class="btn-icon-sq copy-comp-code-btn" data-code="${esc(c.teamCode)}" data-title="${esc(c.title)}" title="Chép mã Team Planner 02...TFTSet19">
              <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/></svg>
            </button>
            <button class="btn-gold-circle open-guide-btn" data-comp-id="${esc(c.id)}" title="Mở Giáo Án Chi Tiết &amp; Stage 2-4">
              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4"><path d="M5 12h14M13 5l7 7-7 7"/></svg>
            </button>
            <span class="muted" style="font-size:13px;padding-left:2px;">${isExpanded ? '▴' : '▾'}</span>
          </div>
        </div>
        ${detailHTML}
      </div>
    `;
  }).join('') || `<div class="moba-card muted">Không tìm thấy đội hình phù hợp với bộ lọc hiện tại.</div>`;

  el.querySelectorAll('.copy-comp-code-btn').forEach((btn) => {
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      navigator.clipboard?.writeText(btn.dataset.code);
      showToast(`Đã chép mã đội hình ${btn.dataset.title}!`);
    });
  });
  el.querySelectorAll('.push-mac-comp-btn').forEach((btn) => {
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      const comp = findCompOrPlaybookById(btn.dataset.compId);
      if (comp) pushCompToMacApp({ kind: 'comp', comp });
    });
  });
  el.querySelectorAll('.open-guide-btn, [data-open-guide]').forEach((btn) => {
    btn.addEventListener('click', (e) => {
      e.preventDefault();
      e.stopPropagation();
      openCompGuide(btn.dataset.compId || btn.dataset.openGuide);
    });
  });
  el.querySelectorAll('.send-to-builder-btn').forEach((btn) => {
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      const comp = findCompOrPlaybookById(btn.dataset.compId);
      if (!comp) return;
      const finalStp = comp.steps?.[comp.steps.length - 1];
      const crMap = new Map((comp.carries || []).map((cr) => [cr.unitApi, cr.items || []]));
      loadCompIntoBuilder(finalStp?.unitApis || comp.units.map((u) => u.apiName), finalStp?.positions || [], crMap, {
        title: comp.title,
        playstyle: comp.style,
        threeStarSet: new Set(comp.threeStarApis || []),
        compSteps: comp.steps || []
      });
    });
  });
  el.querySelectorAll('[data-toggle-comp]').forEach((row) => {
    row.addEventListener('click', () => {
      const id = row.dataset.toggleComp;
      if (state.expandedComps.has(id)) state.expandedComps.delete(id);
      else {
        const comp = findCompOrPlaybookById(id);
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

function renderCompsStatsTable() {
  const filtered = getFilteredComps();
  const tbody = document.getElementById('comps-stats-tbody');
  tbody.innerHTML = filtered.map((c) => `
    <tr>
      <td><span class="moba-tier ${esc(c.tier)}" style="width:24px;height:27px;font-size:12px;">${esc(c.tier)}</span></td>
      <td>
        <a href="#comp/${esc(c.id)}" class="comp-title-link" data-stats-guide="${esc(c.id)}" style="font-weight:700;">${esc(c.title)}</a>
        <div class="muted" style="font-size:11px;">${esc(c.style)} · ${esc(c.difficulty)}${c.isCurated ? ' · ★ Giáo Án' : ''}</div>
      </td>
      <td><div class="traits-strip">${(c.activeTraits || []).slice(0, 3).map((tr) => renderTraitHexPill(tr, true)).join('')}</div></td>
      <td>
        <div class="item-icons-row">
          ${(c.units || []).slice(0, 7).map((u) => `<img src="${esc(u.iconUrl)}" data-tip-unit="${esc(u.apiName)}" style="border-radius:999px;" alt="" />`).join('')}
        </div>
      </td>
      <td class="${c.avgPlacement <= 4.05 ? 'metric-good' : ''}">${Number(c.avgPlacement).toFixed(2)}</td>
      <td>
        <div>${Math.round(c.top4Rate)}%</div>
        <div class="metric-bar-track" style="width:58px;"><div class="metric-bar-fill" style="width:${Math.round(c.top4Rate)}%"></div></div>
      </td>
      <td>${Number(c.winRate).toFixed(1)}%</td>
      <td class="muted">${Number(c.pickRate || 1.2).toFixed(1)}%</td>
      <td><button class="btn btn-dark btn-xs" data-stats-guide="${esc(c.id)}">Xem</button></td>
    </tr>
  `).join('');
  tbody.querySelectorAll('[data-stats-guide]').forEach((b) => b.addEventListener('click', (e) => {
    e.preventDefault();
    openCompGuide(b.dataset.statsGuide);
  }));
}

// ITEMS FILTER POPOVER IN TEAM COMPS
function renderItemsFilterPopover() {
  const pop = document.getElementById('items-filter-popover');
  const activeSet = new Set(state.compFilters.items || []);
  const dot = document.getElementById('items-filter-count');
  dot.textContent = String(activeSet.size);
  dot.classList.toggle('hidden', activeSet.size === 0);

  pop.innerHTML = `
    <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;">
      <strong style="font-size:12px;">Lọc bài theo Mảnh / Đồ (tối đa 4)</strong>
      <button class="btn btn-link-muted btn-xs" id="pop-clear-items" type="button">Bỏ chọn</button>
    </div>
    <div class="pop-item-grid">
      ${(state.db.components || []).map((c) => `
        <button type="button" class="pop-comp-btn ${activeSet.has(c.nameVI) ? 'active' : ''}" data-pop-item="${esc(c.nameVI)}">
          <img src="${esc(c.iconUrl)}" alt="" /><span>${esc(c.shortLabel)}</span>
        </button>
      `).join('')}
    </div>
  `;
  pop.querySelector('#pop-clear-items').addEventListener('click', () => {
    state.compFilters.items = [];
    renderItemsFilterPopover();
    renderCompsList();
  });
  pop.querySelectorAll('[data-pop-item]').forEach((btn) => btn.addEventListener('click', () => {
    const nm = btn.dataset.popItem;
    const idx = state.compFilters.items.indexOf(nm);
    if (idx >= 0) state.compFilters.items.splice(idx, 1);
    else if (state.compFilters.items.length < 4) state.compFilters.items.push(nm);
    renderItemsFilterPopover();
    if (state.compSubTab === 'stats') renderCompsStatsTable();
    else renderCompsList();
  }));
}
document.getElementById('btn-items-filter').addEventListener('click', (e) => {
  e.stopPropagation();
  renderItemsFilterPopover();
  document.getElementById('items-filter-popover').classList.toggle('hidden');
});

// INLINE RECOMMENDER DRAWER (Recommend Me a Comp)
function renderRecommenderDrawer() {
  const picker = document.getElementById('rec-component-picker');
  picker.innerHTML = (state.db.components || []).map((c) => `
    <button type="button" class="pop-comp-btn" data-rec-add="${esc(c.nameVI)}" data-rec-icon="${esc(c.iconUrl)}">
      <img src="${esc(c.iconUrl)}" alt="" /><span>${esc(c.shortLabel)}</span>
    </button>
  `).join('');
  picker.querySelectorAll('[data-rec-add]').forEach((b) => b.addEventListener('click', () => {
    if (state.recComponents.length >= 6) state.recComponents.shift();
    state.recComponents.push({ nameVI: b.dataset.recAdd, iconUrl: b.dataset.recIcon });
    renderRecommenderDrawer();
  }));

  const selEl = document.getElementById('rec-selected-comps');
  selEl.innerHTML = state.recComponents.length
    ? state.recComponents.map((c, idx) => `<button type="button" class="selected-comp-chip" data-rec-rm="${idx}"><img src="${esc(c.iconUrl)}" alt=""/>${esc(c.nameVI)} ×</button>`).join('')
    : `<span class="muted" style="font-size:12px;">Chưa chọn mảnh nào — bấm vào mảnh ở trên để chấm điểm.</span>`;
  selEl.querySelectorAll('[data-rec-rm]').forEach((b) => b.addEventListener('click', () => {
    state.recComponents.splice(Number(b.dataset.recRm), 1);
    renderRecommenderDrawer();
  }));

  const resEl = document.getElementById('rec-results-list');
  const poolNames = state.recComponents.map((x) => x.nameVI);
  const itemsByName = new Map(state.db.items.map((x) => [x.nameVI, x]));
  const allCandidates = [...(state.db.curatedPlaybooks || []).filter((pb) => !pb.linkedCompId), ...(state.db.comps || [])];

  const ranked = allCandidates.map((comp) => {
    const desired = [];
    for (const cr of comp.carries || []) for (const it of cr.items || []) desired.push(it.nameVI);
    const inv = [...poolNames];
    const craftable = [];
    for (const nm of desired) {
      const rec = itemsByName.get(nm);
      if (!rec || (rec.compositionVI || []).length !== 2) continue;
      const [c1, c2] = rec.compositionVI;
      const i1 = inv.indexOf(c1); if (i1 === -1) continue;
      const i2 = inv.findIndex((x, k) => k !== i1 && x === c2); if (i2 === -1) continue;
      craftable.push(nm);
      inv.splice(Math.max(i1, i2), 1);
      inv.splice(Math.min(i1, i2), 1);
    }
    const baseTierScore = comp.tier === 'S' ? 14 : (comp.tier === 'A' ? 8 : 2);
    const score = Math.min(99, 42 + craftable.length * 24 + baseTierScore);
    return { comp, craftable, score };
  }).sort((a, b) => b.score - a.score || a.comp.avgPlacement - b.comp.avgPlacement).slice(0, 3);

  resEl.innerHTML = ranked.map((r, idx) => `
    <div class="rec-card" data-rec-open="${esc(r.comp.id)}">
      <div style="display:flex;justify-content:space-between;align-items:center;">
        <span class="moba-tier ${esc(r.comp.tier)}" style="width:22px;height:24px;font-size:11px;">${esc(r.comp.tier)}</span>
        <strong style="color:var(--emerald);font-family:'JetBrains Mono',monospace;">#${idx + 1} · ${r.score}%</strong>
      </div>
      <div style="font-weight:700;font-size:13px;">${esc(r.comp.title)}</div>
      <div class="muted" style="font-size:11.5px;">Ghép ngay: <strong style="color:var(--gold);">${esc(r.craftable.join(', ') || 'Chờ mảnh hợp bài')}</strong></div>
      <div class="muted" style="font-size:11px;">TB ${Number(r.comp.avgPlacement).toFixed(2)} · Top 4 ${Math.round(r.comp.top4Rate)}%</div>
    </div>
  `).join('');
  resEl.querySelectorAll('[data-rec-open]').forEach((card) => card.addEventListener('click', () => openCompGuide(card.dataset.recOpen)));
}

document.getElementById('btn-recommend-comp').addEventListener('click', () => {
  state.recDrawerOpen = !state.recDrawerOpen;
  document.getElementById('recommender-drawer').classList.toggle('hidden', !state.recDrawerOpen);
  if (state.recDrawerOpen) renderRecommenderDrawer();
});
document.getElementById('btn-rec-close').addEventListener('click', () => {
  state.recDrawerOpen = false;
  document.getElementById('recommender-drawer').classList.add('hidden');
});
document.getElementById('btn-rec-clear').addEventListener('click', () => { state.recComponents = []; renderRecommenderDrawer(); });
document.getElementById('btn-rec-full-flex').addEventListener('click', () => switchView('flex'));

// FILTER LISTENERS FOR TEAM COMPS
document.getElementById('comps-search').addEventListener('input', (e) => {
  state.compFilters.query = e.target.value;
  if (state.compSubTab === 'stats') renderCompsStatsTable(); else renderCompsList();
});
document.getElementById('comps-tier-filters').addEventListener('click', (e) => {
  const b = e.target.closest('.seg-btn'); if (!b) return;
  document.querySelectorAll('#comps-tier-filters .seg-btn').forEach((x) => x.classList.remove('active'));
  b.classList.add('active'); state.compFilters.tier = b.dataset.tier;
  if (state.compSubTab === 'stats') renderCompsStatsTable(); else renderCompsList();
});
document.getElementById('comps-style-select').addEventListener('change', (e) => {
  state.compFilters.style = e.target.value;
  if (state.compSubTab === 'stats') renderCompsStatsTable(); else renderCompsList();
});
document.getElementById('comps-trait-filter').addEventListener('change', (e) => {
  state.compFilters.trait = e.target.value;
  if (state.compSubTab === 'stats') renderCompsStatsTable(); else renderCompsList();
});
document.getElementById('comps-sort').addEventListener('change', (e) => {
  state.compFilters.sort = e.target.value;
  if (state.compSubTab === 'stats') renderCompsStatsTable(); else renderCompsList();
});
document.getElementById('btn-reset-comp-filters').addEventListener('click', () => {
  state.compFilters = { query: '', tier: 'all', style: 'all', dmg: 'all', trait: 'all', sort: 'avg', items: [] };
  document.getElementById('comps-search').value = '';
  document.getElementById('comps-style-select').value = 'all';
  document.getElementById('comps-trait-filter').value = 'all';
  document.getElementById('comps-sort').value = 'avg';
  document.querySelectorAll('#comps-tier-filters .seg-btn').forEach((x) => x.classList.toggle('active', x.dataset.tier === 'all'));
  renderItemsFilterPopover();
  if (state.compSubTab === 'stats') renderCompsStatsTable(); else renderCompsList();
});

// =========================================================================
// VIEW 2: DEDICATED FULL MOBALYTICS COMP GUIDE (#comp/<id>)
// =========================================================================
function openCompGuide(compId, { updateHash = true } = {}) {
  const c = findCompOrPlaybookById(compId);
  if (!c) { showToast('Không tìm thấy giáo án đội hình.'); return; }
  state.activeGuideCompId = c.id;
  state.guideState.compId = c.id;
  state.guideState.stepIdx = Math.max(0, (c.steps || []).length - 1);
  state.guideState.itemTab = 'carries';
  if (updateHash) history.replaceState(null, '', `#comp/${encodeURIComponent(c.id)}`);
  renderCompGuideView();
  switchView('comp-guide', { updateHash: false });
}

function buildSynthesizedDecisionNotes(c) {
  if (c.curatedGuide) return c.curatedGuide;
  const lead = c.carries?.[0];
  const topTraits = (c.topTraits || []).slice(0, 2).join(' + ');
  const unlockUnits = (c.units || []).filter((u) => u.isUnlockable && u.unlockVI);
  return {
    authorTag: 'Dữ liệu MetaRank 1.56M trận · Set 19',
    patch: '19.1',
    sources: ['MetaTFT Stats', 'Set 19 Unlock Rules'],
    commitWhen: [
      `Mở nhiều mảnh phù hợp cho ${lead?.unitNameVI || 'chủ lực'} (${(c.carouselPriority || []).slice(0, 2).map((x) => x.nameVI).join(' / ') || 'Kiếm/Cung/Gậy'}).`,
      `Ra khung ${topTraits || c.style} sớm ở Stage 2-1/3-2 hoặc nhận được Lõi bổ trợ đúng hệ.`,
      c.style.toLowerCase().includes('reroll') ? 'Nhặt được 3+ bản sao tướng chủ lực trước vòng Đá.' : 'Kinh tế ổn định giữ được >65 máu vào Stage 4-2.'
    ],
    avoidWhen: [
      `Còn ít máu ở Stage 4 nhưng thiếu hoàn toàn trang bị cho ${lead?.unitNameVI || 'chủ lực'}.`,
      'Bị 2+ nhà tranh trực tiếp cùng chủ lực 4-5 vàng khiến bể tướng cạn.'
    ],
    unlockSecrets: unlockUnits.length
      ? unlockUnits.map((u) => `${u.nameVI} (${u.cost}v): ${u.unlockVI}`)
      : ['Không yêu cầu điều kiện mở khóa ẩn bắt buộc — tập trung giữ mốc vàng và roll đúng cấp.'],
    positioningTips: [
      'Xếp tướng chống chịu dàn đều hàng 1-2 bảo vệ sát thương chủ lực ở góc hàng 4.',
      'Đặt chủ lực phép chéo góc với nguồn khống chế hoặc sát thủ đối phương.'
    ],
    pivotRoutes: (c.alternativeUnits || []).map((a) => `${a.fromNameVI} → ${a.toNameVI} (${a.sharedTrait})`)
  };
}

function renderCompGuideView() {
  const root = document.getElementById('comp-guide-root');
  const c = findCompOrPlaybookById(state.activeGuideCompId);
  if (!c) { root.innerHTML = ''; return; }

  const unitMap = new Map(state.db.units.map((u) => [u.apiName, u]));
  const compUnitMap = new Map(unitMap);
  for (const u of c.units || []) compUnitMap.set(u.apiName, u);

  const starSet = new Set(c.threeStarApis || []);
  const carrySet = new Set((c.carries || []).map((x) => x.unitApi));
  const steps = c.steps || [];
  const stepIdx = Math.min(state.guideState.stepIdx ?? Math.max(0, steps.length - 1), Math.max(0, steps.length - 1));
  const activeStep = steps[stepIdx] || { targetLevel: 8, title: 'Đội hình đích', positions: [], itemHolders: [] };
  const displayedPositions = (activeStep.positions || []).map((p) =>
    state.guideState.mirrored ? { ...p, col: Math.max(0, Math.min(6, 6 - Number(p.col || 0))) } : p
  );

  const itemMap = new Map();
  for (const cr of c.carries || []) itemMap.set(cr.unitApi, cr.items || []);
  for (const h of activeStep.itemHolders || []) itemMap.set(h.holderApi, h.items || []);

  const earlyStep = steps[0] || null;
  const midStep = steps.length >= 3 ? steps[Math.min(1, steps.length - 2)] : (steps[1] || null);
  const guide = buildSynthesizedDecisionNotes(c);
  const diffCls = c.difficulty === 'Dễ' ? 'easy' : (c.difficulty === 'Khó' ? 'hard' : 'medium');
  const displayTier = c.isSituational ? 'X' : c.tier;
  const carouselList = (c.proCarouselChain && c.proCarouselChain.length) ? c.proCarouselChain : (c.carouselPriority || []);

  const renderPlanStageCard = (label, stp) => {
    if (!stp) return '';
    const stpUnits = (stp.unitApis || []).map((a) => compUnitMap.get(a)).filter(Boolean);
    const stpItems = new Map();
    for (const h of stp.itemHolders || []) stpItems.set(h.holderApi, h.items || []);
    return `
      <div class="stage-plan-card">
        <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;gap:8px;flex-wrap:wrap;">
          <div class="micro-label" style="margin:0;">${esc(label)} · ${esc(stp.title)} (${esc(stp.stageHint || `Lv.${stp.targetLevel}`)})</div>
          <span class="gold-text" style="font-size:12px;font-weight:700;">${esc(stp.rollAction || '')}</span>
        </div>
        <div class="stage-plan-body">
          <div class="stage-plan-traits">
            ${(stp.activeTraits || []).map((tr) => renderTraitHexPill(tr)).join('') || '<span class="muted" style="font-size:11.5px;">Giữ bài 2★</span>'}
          </div>
          <div>
            <div style="display:flex;flex-wrap:wrap;gap:8px;margin-bottom:10px;">
              ${stpUnits.map((u) => renderCircularUnit(u, stpItems.get(u.apiName) || [], { threeStar: starSet.has(u.apiName) })).join('')}
            </div>
            <div class="stage-plan-board-wrap">
              ${renderHoneycombBoard(stp.positions, compUnitMap, { unitItemsMap: stpItems, size: 'mini' })}
              <div class="stage-plan-notes" style="flex:1;min-width:210px;">
                <strong style="font-size:12.5px;color:#fff;">${esc(stp.levelAction || `Lên Cấp ${stp.targetLevel}`)}</strong>
                <ul>
                  ${(stp.itemHolders || []).map((h) => `<li><strong>${esc(h.holderNameVI)}</strong> cầm đồ tạm${h.forCarryNameVI ? ` cho ${esc(h.forCarryNameVI)}` : ''}: ${(h.items || []).map((x) => x.nameVI).join(', ')}</li>`).join('')}
                  ${(stp.checklist || []).map((ck) => `<li>${esc(ck)}</li>`).join('')}
                </ul>
              </div>
            </div>
          </div>
        </div>
      </div>
    `;
  };

  root.innerHTML = `
    <div class="guide-hero-header">
      <div class="guide-back-row">
        <button class="btn btn-dark btn-sm" id="btn-guide-back">← Quay lại Đội Hình Meta</button>
        <div style="display:flex;gap:8px;flex-wrap:wrap;">
          <button class="btn btn-primary btn-sm" id="btn-guide-push-mac">Đẩy sang App Mac</button>
          <button class="btn btn-dark btn-sm" id="btn-guide-builder">Sửa trong Team Builder</button>
          <button class="btn btn-gold btn-sm" id="btn-guide-copy">Chép mã 02...TFTSet19</button>
        </div>
      </div>

      <div class="guide-title-grid">
        <div>
          <div style="display:flex;align-items:center;gap:10px;flex-wrap:wrap;">
            <span class="moba-tier ${esc(displayTier)}">${esc(displayTier)}</span>
            <h1 style="margin:0;font-size:24px;">${esc(c.title)}</h1>
            <span class="diff-pill ${diffCls}">${esc(c.difficulty)}</span>
            ${c.isCurated ? `<span class="curated-pill-badge">★ Giáo Án Cao Thủ</span>` : ''}
            ${renderTrendBadgeHTML(c)}
          </div>
          <div class="muted" style="font-size:12.5px;margin-top:6px;">
            ${esc(guide.authorTag)} · Patch ${esc(guide.patch || '19.1')} · ${esc(c.style)} (${esc(c.damageType)}) ·
            Hạng TB <strong class="metric-good">${Number(c.avgPlacement).toFixed(2)}</strong> · Top 4 <strong>${Math.round(c.top4Rate)}%</strong>
          </div>
        </div>
        <div class="synergy-hex-grid" style="max-width:440px;">
          ${(c.activeTraits || []).map((tr) => renderTraitHexPill(tr)).join('')}
        </div>
      </div>
    </div>

    <div class="guide-columns">
      <div class="guide-left-col">
        <!-- Formation 4x7 Card -->
        <div class="moba-card">
          <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px;margin-bottom:10px;">
            <div class="micro-label" style="margin:0;">SƠ ĐỒ ĐỘI HÌNH LỤC GIÁC 4×7 · ${esc(activeStep.title)} ${state.guideState.mirrored ? '· (Lật Gương)' : ''}</div>
            <div style="display:flex;align-items:center;gap:6px;flex-wrap:wrap;">
              <button class="btn ${state.guideState.mirrored ? 'btn-gold' : 'btn-dark'} btn-xs" id="btn-guide-mirror">⇄ Lật bên</button>
              <div class="filter-pills">
                ${steps.map((s, idx) => `
                  <button class="pill guide-step-btn ${idx === stepIdx ? 'active' : ''}" data-gstep="${idx}">Lv.${s.targetLevel} · ${esc(s.stageHint || '')}</button>
                `).join('')}
              </div>
            </div>
          </div>
          <p class="muted" style="font-size:13px;margin:0 0 12px;">${esc(guide.generalNote || c.stageNotes?.generalVI || `Đội hình xoay quanh ${(c.topTraits || []).slice(0, 3).join(', ')}. Bấm từng mốc cấp để xem cách chuyển giao giữ máu.`)}</p>
          ${renderHoneycombBoard(displayedPositions, compUnitMap, { unitItemsMap: itemMap, threeStarSet: starSet, coreSet: carrySet })}
          ${renderLevelTimelineHTML(c)}
          ${renderStageNotesHTML(c)}
          ${renderMaxCapSwapsHTML(c)}
        </div>

        <!-- 4 Decision / Unlock / Trap Cards -->
        <div class="decision-split-grid">
          <div class="decision-card commit">
            <div class="micro-label" style="color:var(--emerald);margin:0;">KHI NÀO NÊN CHỐT BÀI</div>
            <ul>${(guide.commitWhen || []).map((x) => `<li>${esc(x)}</li>`).join('')}</ul>
          </div>
          <div class="decision-card avoid">
            <div class="micro-label" style="color:var(--crimson);margin:0;">BẪY CẦN NÉ &amp; LỖI HAY GẶP</div>
            <ul>${(guide.avoidWhen || []).map((x) => `<li>${esc(x)}</li>`).join('')}</ul>
          </div>
          <div class="decision-card unlock">
            <div class="micro-label" style="color:var(--gold);margin:0;">BÍ KÍP MỞ KHÓA TƯỚNG MÙA 19</div>
            <ul>${(guide.unlockSecrets || []).map((x) => `<li>${esc(x)}</li>`).join('')}</ul>
          </div>
          <div class="decision-card pos">
            <div class="micro-label" style="color:var(--cyan);margin:0;">XẾP BÀI THỰC CHIẾN &amp; XOAY BÀI</div>
            <ul>
              ${(guide.positioningTips || []).map((x) => `<li>${esc(x)}</li>`).join('')}
              ${(guide.pivotRoutes || []).length ? `<li><strong>Nhánh Pivot:</strong> ${esc(guide.pivotRoutes.join(' · '))}</li>` : ''}
            </ul>
          </div>
        </div>

        ${(c.alternativeUnits || []).length ? `
          <div class="moba-card">
            <div class="micro-label">TƯỚNG THAY THẾ LINH HOẠT (ALTERNATIVE CHAMPIONS)</div>
            <div class="alt-champs-strip">
              ${c.alternativeUnits.map((a) => `
                <div class="alt-swap-pair">
                  ${renderCircularUnit({ apiName: a.fromApi, nameVI: a.fromNameVI, cost: a.fromCost, iconUrl: a.fromIconUrl }, [], { showUnlock: false })}
                  <span class="priority-arrow" style="color:var(--gold);font-size:18px;">›</span>
                  ${renderCircularUnit({ apiName: a.toApi, nameVI: a.toNameVI, cost: a.toCost, iconUrl: a.toIconUrl }, [], { showUnlock: false })}
                  <span class="style-pill">${esc(a.sharedTrait)}</span>
                </div>
              `).join('')}
            </div>
          </div>
        ` : ''}

        ${renderPlanStageCard('KẾ HOẠCH ĐẦU TRẬN (EARLY GAME PLAN)', earlyStep)}
        ${midStep && midStep !== earlyStep ? renderPlanStageCard('KẾ HOẠCH GIỮA TRẬN (MID GAME PLAN)', midStep) : ''}
      </div>

      <!-- Sticky Right Column: Actions, Carousel, Augments, Carries Items | Alternative -->
      <aside class="guide-right-col">
        <button class="btn btn-gold btn-full" id="btn-guide-recommend">Gợi Ý Bài Khi Đang Thiếu Đồ</button>

        <div class="moba-card">
          <div class="micro-label">ƯU TIÊN ĐI CHỢ &amp; TỔNG MẢNH ĐỒ</div>
          <div class="carousel-chain" style="margin-bottom:12px;">
            ${carouselList.map((cp, idx) => `
              ${idx > 0 ? '<span class="priority-arrow">›</span>' : ''}
              <span class="car-item-box" data-tip-item="${esc(cp.nameVI)}"><img src="${esc(cp.iconUrl || '')}" alt="${esc(cp.shortLabel || cp.nameVI)}" /></span>
            `).join('')}
          </div>
          <div style="display:flex;flex-wrap:wrap;gap:6px;">
            ${(c.componentCounts || []).map((cp) => `
              <span class="recipe-pill"><img src="${esc(cp.iconUrl || '')}" alt="" />${esc(cp.shortLabel)} ×${cp.count}</span>
            `).join('')}
          </div>
        </div>

        <div class="moba-card">
          <div class="micro-label">LÕI NÂNG CẤP KHUYÊN DÙNG</div>
          ${renderAugmentPriorityStripHTML(c)}
          ${renderAugments3x3HTML(c)}
        </div>

        <div class="moba-card">
          <div class="moba-underline-tabs" style="margin-bottom:10px;">
            <button class="u-tab ${state.guideState.itemTab === 'carries' ? 'active' : ''}" data-gitab="carries" style="font-size:13px;padding:4px 0 8px;">Trang Bị Chủ Lực</button>
            <button class="u-tab ${state.guideState.itemTab === 'alt' ? 'active' : ''}" data-gitab="alt" style="font-size:13px;padding:4px 0 8px;">Đồ Thay Thế</button>
          </div>
          <div>
            ${(c.carries || []).map((cr) => {
              const list = state.guideState.itemTab === 'alt' ? (cr.altItems || []) : (cr.items || []);
              return `
                <div class="item-recipe-card">
                  <div style="display:flex;align-items:center;gap:8px;">
                    <img src="${esc(cr.iconUrl)}" style="width:28px;height:28px;border-radius:999px;border:1.5px solid var(--gold);" alt="" />
                    <strong style="font-size:13.5px;">${esc(cr.unitNameVI)}</strong>
                  </div>
                  ${list.map((it) => `
                    <div class="item-recipe-top" data-tip-item="${esc(it.nameVI)}">
                      <div style="display:flex;align-items:center;gap:7px;min-width:0;">
                        <img src="${esc(it.iconUrl || '')}" style="width:24px;height:24px;border-radius:4px;border:1px solid var(--border-mid);" alt="" />
                        <div style="min-width:0;">
                          <div style="font-size:12px;font-weight:600;">${esc(it.nameVI)}</div>
                          <div class="muted" style="font-size:10.5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:190px;">${esc(it.descVI || '')}</div>
                        </div>
                      </div>
                      ${(it.recipe || []).length === 2 ? `<div class="recipe-pill"><img src="${esc(it.recipe[0].iconUrl || '')}" alt=""/><span>+</span><img src="${esc(it.recipe[1].iconUrl || '')}" alt=""/></div>` : ''}
                    </div>
                  `).join('') || `<div class="muted" style="font-size:11.5px;">Đồ linh hoạt tùy mảnh rớt.</div>`}
                </div>
              `;
            }).join('')}
          </div>
        </div>
      </aside>
    </div>
  `;

  root.querySelector('#btn-guide-back').addEventListener('click', () => switchView('comps'));
  root.querySelector('#btn-guide-push-mac').addEventListener('click', () => pushCompToMacApp({ kind: 'comp', comp: c }));
  root.querySelector('#btn-guide-mirror').addEventListener('click', () => {
    state.guideState.mirrored = !state.guideState.mirrored;
    renderCompGuideView();
  });
  root.querySelector('#btn-guide-copy').addEventListener('click', () => {
    navigator.clipboard?.writeText(c.teamCode);
    showToast(`Đã chép mã ${c.title}!`);
  });
  root.querySelector('#btn-guide-builder').addEventListener('click', () => {
    const crMap = new Map((c.carries || []).map((cr) => [cr.unitApi, cr.items || []]));
    loadCompIntoBuilder(activeStep.unitApis || c.units.map((u) => u.apiName), activeStep.positions || [], crMap, {
      title: c.title,
      playstyle: c.style,
      threeStarSet: starSet,
      compSteps: steps
    });
  });
  root.querySelector('#btn-guide-recommend').addEventListener('click', () => {
    switchView('comps');
    state.recDrawerOpen = true;
    document.getElementById('recommender-drawer').classList.remove('hidden');
    renderRecommenderDrawer();
  });
  root.querySelectorAll('.guide-step-btn').forEach((b) => b.addEventListener('click', () => {
    state.guideState.stepIdx = Number(b.dataset.gstep);
    renderCompGuideView();
  }));
  root.querySelectorAll('[data-gitab]').forEach((b) => b.addEventListener('click', () => {
    state.guideState.itemTab = b.dataset.gitab;
    renderCompGuideView();
  }));
}

// =========================================================================
// SAVED USER COMPS ("ĐỘI HÌNH CỦA TÔI") — LOCALSTORAGE + CLOUD SQLITE SYNC
// =========================================================================
function readLocalMyComps() {
  try {
    const parsed = JSON.parse(localStorage.getItem(LOCAL_MY_COMPS_KEY) || '[]');
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

function writeLocalMyComps(list) {
  try { localStorage.setItem(LOCAL_MY_COMPS_KEY, JSON.stringify(list.slice(0, 50))); } catch { /* ignore */ }
}

async function syncMyComps() {
  const local = readLocalMyComps();
  const byId = new Map(local.map((c) => [c.id, c]));
  if (state.user) {
    try {
      const data = await api('/api/user-comps');
      for (const sc of data.comps || []) {
        const cur = byId.get(sc.id);
        if (!cur || new Date(sc.updatedAt || 0) >= new Date(cur.updatedAt || 0)) {
          byId.set(sc.id, sc);
        }
      }
    } catch { /* ignore */ }
  }
  state.myComps = Array.from(byId.values()).sort((a, b) => new Date(b.updatedAt || 0) - new Date(a.updatedAt || 0));
  writeLocalMyComps(state.myComps);
  const badge = document.getElementById('tab-count-mycomps');
  if (badge) badge.textContent = String(state.myComps.length);
  if (state.compSubTab === 'my-comps') renderMyCompsList();
}

function renderMyCompsList() {
  const container = document.getElementById('my-comps-list');
  const unitByApi = new Map(state.db.units.map((u) => [u.apiName, u]));
  const itemByName = new Map(state.db.items.map((it) => [it.nameVI, it]));

  if (!state.myComps.length) {
    container.innerHTML = `
      <div class="moba-card" style="text-align:center;padding:34px 20px;">
        <div style="font-size:15px;font-weight:700;margin-bottom:6px;">Bạn chưa lưu đội hình tùy chỉnh nào</div>
        <p class="muted" style="font-size:13px;margin:0 0 14px;">Vào Team Builder 4×7 để sắp xếp tướng, gắn đồ chuẩn, rồi bấm <b>LƯU ĐỘI HÌNH</b>.</p>
        <button class="btn btn-gold btn-sm" id="btn-empty-create-comp">+ Tạo Đội Hình Đầu Tiên</button>
      </div>
    `;
    container.querySelector('#btn-empty-create-comp')?.addEventListener('click', () => switchView('builder'));
    return;
  }

  container.innerHTML = state.myComps.map((mc) => {
    const slots = Array.isArray(mc.slots) ? mc.slots : [];
    const previewUnits = slots.map((s) => {
      const u = unitByApi.get(s.apiName);
      if (!u) return null;
      const items = (s.items || []).map((nm) => itemByName.get(nm)).filter(Boolean);
      return { ...u, star: s.star || 1, isCarry: Boolean(s.isCore), items };
    }).filter(Boolean);
    const activeTr = computeActiveTraitsClient(previewUnits, mc.emblems || 0);

    return `
      <div class="comp-card">
        <div class="comp-row" style="cursor:default;">
          <div class="comp-tier-strip B"><span class="moba-tier B">★</span></div>
          <div class="comp-row-info">
            <div class="comp-title-line"><span class="comp-title-text">${esc(mc.title)}</span></div>
            <div class="comp-meta-chips">
              <span class="style-pill">${esc(mc.playstyle || 'Fast 8')}</span>
              <span class="style-pill">${slots.length} tướng</span>
              ${activeTr.nonUniqueActive >= 9 ? `<span class="curated-pill-badge">Mở Smeech (${activeTr.nonUniqueActive} tộc)</span>` : ''}
            </div>
          </div>
          <div class="comp-champions-strip">
            ${previewUnits.map((u) => renderCircularUnit(u, u.items, { stars: u.star, showUnlock: true })).join('') || '<span class="muted">Bàn cờ trống</span>'}
          </div>
          <div class="comp-row-actions">
            <button class="btn btn-primary btn-xs mc-push-btn" data-mc-id="${esc(mc.id)}">App Mac</button>
            <button class="btn btn-dark btn-xs mc-edit-btn" data-mc-id="${esc(mc.id)}">Sửa trong Builder</button>
            <button class="btn btn-dark btn-xs mc-copy-btn" data-code="${esc(mc.teamCode || '')}" data-title="${esc(mc.title)}">Chép mã</button>
            <button class="btn btn-danger-outline btn-xs mc-del-btn" data-mc-id="${esc(mc.id)}">Xóa</button>
          </div>
        </div>
      </div>
    `;
  }).join('');

  container.querySelectorAll('.mc-push-btn').forEach((b) => b.addEventListener('click', () => {
    const mc = state.myComps.find((x) => x.id === b.dataset.mcId);
    if (mc) pushCompToMacApp({ kind: 'custom', custom: mc });
  }));
  container.querySelectorAll('.mc-edit-btn').forEach((b) => b.addEventListener('click', () => {
    const mc = state.myComps.find((x) => x.id === b.dataset.mcId);
    if (!mc) return;
    loadCompIntoBuilder([], [], new Map(), {
      editingId: mc.id,
      title: mc.title,
      playstyle: mc.playstyle,
      notes: mc.notes,
      emblems: mc.emblems || 0,
      slots: mc.slots || [],
      stages: mc.stages || null
    });
  }));
  container.querySelectorAll('.mc-copy-btn').forEach((b) => b.addEventListener('click', () => {
    if (!b.dataset.code) { showToast('Đội hình chưa có tướng hợp lệ.'); return; }
    navigator.clipboard?.writeText(b.dataset.code);
    showToast(`Đã chép mã ${b.dataset.title}!`);
  }));
  container.querySelectorAll('.mc-del-btn').forEach((b) => b.addEventListener('click', async () => {
    const id = b.dataset.mcId;
    state.myComps = state.myComps.filter((x) => x.id !== id);
    writeLocalMyComps(state.myComps);
    document.getElementById('tab-count-mycomps').textContent = String(state.myComps.length);
    if (state.user) {
      try { await api(`/api/user-comps/${encodeURIComponent(id)}`, { method: 'DELETE' }); } catch { /* ignore */ }
    }
    renderMyCompsList();
    showToast('Đã xóa đội hình.');
  }));
}

document.getElementById('btn-new-my-comp').addEventListener('click', () => {
  state.builder.editingId = null;
  state.builder.title = 'Đội Hình Mới Mùa 19';
  state.builder.stages.early.clear();
  state.builder.stages.mid.clear();
  state.builder.stages.final.clear();
  document.getElementById('builder-comp-title').value = state.builder.title;
  switchView('builder');
  renderBuilderView();
});

// =========================================================================
// VIEW 3: MOBALYTICS 3-COLUMN DRAG & DROP COMP BUILDER
// =========================================================================
function getCurrentBuilderBoard() {
  return state.builder.stages[state.builder.activeStage];
}

function encodeBase64UrlUTF8(obj) {
  const bytes = new TextEncoder().encode(JSON.stringify(obj));
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
}

function pushCompToMacApp(spec) {
  if (!spec) return;
  let deepLink = '';
  let label = '';
  let fallbackCode = '';
  if (spec.kind === 'comp' && spec.comp) {
    const c = spec.comp;
    const pinId = c.linkedCompId || c.id;
    label = c.title;
    fallbackCode = c.teamCode || '';
    if (pinId && !String(pinId).startsWith('ucomp_')) {
      deepLink = `tftoverlay://pin?comp=${encodeURIComponent(pinId)}`;
    } else {
      const lastStep = (c.steps || [])[Math.max(0, (c.steps || []).length - 1)] || {};
      const slots = (lastStep.positions || []).map((p) => [p.row, p.col, p.unitApi, 2, 1, []]);
      deepLink = `tftoverlay://import?payload=${encodeURIComponent(encodeBase64UrlUTF8({ id: c.id, t: c.title, p: c.style, u: slots }))}`;
    }
  } else if (spec.kind === 'custom' && spec.custom) {
    const mc = spec.custom;
    label = mc.title;
    fallbackCode = mc.teamCode || '';
    deepLink = `tftoverlay://import?payload=${encodeURIComponent(encodeBase64UrlUTF8({
      id: mc.id,
      t: mc.title,
      p: mc.playstyle || 'Fast 8',
      n: mc.notes || '',
      slots: mc.slots || [],
      stages: mc.stages || undefined
    }))}`;
  } else if (spec.kind === 'builder') {
    const finalSlots = serializeStageCells(state.builder.stages.final);
    if (!finalSlots.length) {
      showToast('Hãy đặt ít nhất 1 tướng trên Đội hình đích trước!');
      return;
    }
    label = state.builder.title || 'Đội Hình Tự Tạo';
    fallbackCode = encodeTeamCode(finalSlots.map((s) => s.apiName));
    deepLink = `tftoverlay://import?payload=${encodeURIComponent(encodeBase64UrlUTF8({
      id: state.builder.editingId || `web_${Date.now().toString(36)}`,
      t: label,
      p: state.builder.playstyle || 'Fast 8',
      n: state.builder.notes || '',
      slots: finalSlots,
      stages: {
        early: serializeStageCells(state.builder.stages.early),
        mid: serializeStageCells(state.builder.stages.mid)
      }
    }))}`;
  }
  if (!deepLink) return;
  if (fallbackCode) navigator.clipboard?.writeText(fallbackCode).catch(() => {});
  window.location.href = deepLink;
  showToast(`⚡ Đang đẩy "${label}" sang app TFTOverlay macOS!`);
}

function encodeTeamCode(unitApis) {
  const byApi = new Map(state.db.units.map((u) => [u.apiName, u]));
  const valid = unitApis.map((a) => byApi.get(a)).filter((u) => u && u.code).slice(0, 10)
    .sort((a, b) => a.cost - b.cost || a.nameVI.localeCompare(b.nameVI));
  let code = '02';
  for (let i = 0; i < 10; i++) code += i < valid.length ? String(valid[i].code).toLowerCase().padStart(3, '0') : '000';
  return code + (state.db.tftSet || 'TFTSet19');
}

function serializeStageCells(cellMap) {
  const out = [];
  for (const [key, entry] of cellMap.entries()) {
    const [r, c] = key.split('-').map(Number);
    out.push({
      row: r,
      col: c,
      apiName: entry.apiName,
      star: entry.star || 1,
      isCore: Boolean(entry.isCore),
      items: (entry.items || []).map((it) => it.nameVI || it)
    });
  }
  return out;
}

function renderBuilderView() {
  const unitMap = new Map(state.db.units.map((u) => [u.apiName, u]));
  const board = getCurrentBuilderBoard();
  const positions = [], placedApis = [], itemsMap = new Map(), starMap = new Map(), coreSet = new Set();
  let totalGold = 0, usedSlots = 0;

  for (const [cellKey, entry] of board.entries()) {
    const [r, c] = cellKey.split('-').map(Number);
    const u = unitMap.get(entry.apiName);
    positions.push({ row: r, col: c, unitApi: entry.apiName });
    placedApis.push(entry.apiName);
    itemsMap.set(entry.apiName, entry.items || []);
    starMap.set(entry.apiName, entry.star || 1);
    if (entry.isCore) coreSet.add(entry.apiName);
    if (u) {
      totalGold += (u.cost || 1) * (entry.star === 3 ? 9 : (entry.star === 2 ? 3 : 1));
      usedSlots += u.apiName === 'DA_BaronNashor19' ? 2 : 1;
    }
  }

  document.getElementById('builder-unit-count').textContent = String(usedSlots);
  document.getElementById('builder-gold-cost').textContent = `${totalGold}v`;
  document.getElementById('builder-emblem-count').textContent = `${state.builder.emblems} Ấn`;
  document.getElementById('builder-live-code').textContent = placedApis.length ? encodeTeamCode(placedApis) : 'Đặt tướng lên bàn để tạo mã 02...TFTSet19';

  // Honeycomb 4x7 Arena
  const honeyEl = document.getElementById('builder-honeycomb');
  honeyEl.innerHTML = renderHoneycombBoard(positions, unitMap, {
    unitItemsMap: itemsMap,
    starMap,
    coreSet,
    interactive: true,
    selectedKey: state.builder.selectedCellKey,
    size: 'builder'
  });

  // Wire Click, Double-Click (Core Toggle), Right-Click (Delete Unit/Item), and Drag-and-Drop
  honeyEl.querySelectorAll('.hc-slot[data-cell-key]').forEach((cell) => {
    const key = cell.dataset.cellKey;
    cell.addEventListener('click', (e) => {
      const now = Date.now();
      const entry = board.get(key);
      if (entry && state.builder.lastClickKey === key && (now - state.builder.lastClickTs) < 340) {
        entry.isCore = !entry.isCore;
        state.builder.lastClickKey = null;
        renderBuilderView();
        return;
      }
      state.builder.lastClickKey = key;
      state.builder.lastClickTs = now;
      state.builder.selectedCellKey = key;
      renderBuilderView();
    });

    cell.addEventListener('contextmenu', (e) => {
      e.preventDefault();
      const entry = board.get(key);
      if (!entry) return;
      const itemImg = e.target.closest('[data-item-idx]');
      if (itemImg) {
        entry.items.splice(Number(itemImg.dataset.itemIdx), 1);
      } else {
        board.delete(key);
        if (state.builder.selectedCellKey === key) state.builder.selectedCellKey = null;
      }
      renderBuilderView();
    });

    if (cell.dataset.hasUnit === '1') {
      cell.addEventListener('dragstart', (e) => {
        const payload = { kind: 'board-cell', fromKey: key };
        state.builder.draggingPayload = payload;
        e.dataTransfer?.setData('text/plain', JSON.stringify(payload));
      });
    }

    cell.addEventListener('dragover', (e) => {
      e.preventDefault();
      cell.classList.add('drag-over');
    });
    cell.addEventListener('dragleave', () => cell.classList.remove('drag-over'));
    cell.addEventListener('drop', (e) => {
      e.preventDefault();
      cell.classList.remove('drag-over');
      let payload = state.builder.draggingPayload;
      try {
        const raw = e.dataTransfer?.getData('text/plain');
        if (raw) payload = JSON.parse(raw);
      } catch { /* use state fallback */ }
      state.builder.draggingPayload = null;
      if (!payload) return;

      if (payload.kind === 'board-cell') {
        if (payload.fromKey === key) return;
        const fromData = board.get(payload.fromKey);
        const destData = board.get(key);
        if (!fromData) return;
        if (destData) board.set(payload.fromKey, destData);
        else board.delete(payload.fromKey);
        board.set(key, fromData);
        state.builder.selectedCellKey = key;
        renderBuilderView();
      } else if (payload.kind === 'pool-unit') {
        if (!board.has(key) && board.size >= 10) { showToast('Tối đa 10 tướng trên bàn!'); return; }
        board.set(key, { apiName: payload.apiName, star: 1, isCore: false, items: [] });
        state.builder.selectedCellKey = key;
        renderBuilderView();
      } else if (payload.kind === 'pool-item') {
        const entry = board.get(key);
        if (!entry) { showToast('Hãy thả trang bị trực tiếp lên tướng trên bàn!'); return; }
        const itObj = state.db.items.find((x) => x.nameVI === payload.nameVI);
        if (!itObj) return;
        if (entry.items.length >= 3) entry.items.shift();
        entry.items.push(itObj);
        state.builder.selectedCellKey = key;
        renderBuilderView();
      }
    });
  });

  // Quick controls bar above arena for selected slot
  const selActEl = document.getElementById('builder-selected-actions');
  const selEntry = state.builder.selectedCellKey ? board.get(state.builder.selectedCellKey) : null;
  if (selEntry && unitMap.get(selEntry.apiName)) {
    const su = unitMap.get(selEntry.apiName);
    const nextStar = selEntry.star === 3 ? 1 : (selEntry.star + 1);
    selActEl.innerHTML = `
      <div style="display:flex;gap:5px;align-items:center;flex-wrap:wrap;">
        <span style="font-size:12px;color:var(--gold);font-weight:700;">${esc(su.nameVI)}</span>
        <button type="button" class="btn btn-dark btn-xs" id="btn-sel-star">${'★'.repeat(selEntry.star)} → ${'★'.repeat(nextStar)}</button>
        <button type="button" class="btn ${selEntry.isCore ? 'btn-gold' : 'btn-dark'} btn-xs" id="btn-sel-core">${selEntry.isCore ? '★ Chủ lực' : 'Đặt Chủ lực'}</button>
        <button type="button" class="btn btn-danger-outline btn-xs" id="btn-sel-del">Xóa</button>
      </div>
    `;
    document.getElementById('btn-sel-star').onclick = () => { selEntry.star = nextStar; renderBuilderView(); };
    document.getElementById('btn-sel-core').onclick = () => { selEntry.isCore = !selEntry.isCore; renderBuilderView(); };
    document.getElementById('btn-sel-del').onclick = () => { board.delete(state.builder.selectedCellKey); renderBuilderView(); };
  } else {
    selActEl.innerHTML = '';
  }

  // Left Panel: Live Synergies & Smeech Progress
  const uniqueUnits = Array.from(new Set(placedApis)).map((a) => unitMap.get(a)).filter(Boolean);
  const activeRes = computeActiveTraitsClient(uniqueUnits, state.builder.emblems);
  document.getElementById('builder-active-trait-count').textContent = String(activeRes.list.length);
  const smeechEl = document.getElementById('builder-smeech-meter');
  smeechEl.textContent = activeRes.nonUniqueActive >= 9
    ? `✓ Đủ ${activeRes.nonUniqueActive} Tộc/Hệ — Mở Smeech!`
    : `Smeech 9 Tộc: ${activeRes.nonUniqueActive} / 9 Tộc không độc nhất`;
  smeechEl.classList.toggle('unlocked', activeRes.nonUniqueActive >= 9);

  const traitCounts = new Map();
  for (const u of uniqueUnits) for (const tr of u.traitsVI || []) traitCounts.set(tr, (traitCounts.get(tr) || 0) + 1);
  const activeSet = new Set(activeRes.list.map((x) => x.nameVI));
  const traitByName = new Map((state.db.traits || []).map((t) => [t.nameVI, t]));
  const inactiveRows = Array.from(traitCounts.entries()).filter(([nm]) => !activeSet.has(nm)).sort((a, b) => b[1] - a[1]);

  document.getElementById('builder-synergies-list').innerHTML = (activeRes.list.length || inactiveRows.length)
    ? activeRes.list.map((tr) => `<div class="syn-row active">${renderTraitHexPill(tr)}<strong>${tr.count} / ${esc(tr.breakpoints.join('·'))}</strong></div>`).join('') +
      inactiveRows.map(([nm, cnt]) => {
        const t = traitByName.get(nm);
        return `<div class="syn-row"><span style="display:flex;align-items:center;gap:6px;">${t?.iconUrl ? `<img src="${esc(t.iconUrl)}" style="width:14px;height:14px;opacity:0.6;" alt=""/>` : ''}${esc(nm)}</span><span class="muted">${cnt} / ${esc((t?.breakpoints || [2]).join('·'))}</span></div>`;
      }).join('')
    : `<div class="muted" style="font-size:12px;">Kéo hoặc bấm tướng vào bàn 4×7 để xem mốc Tộc/Hệ.</div>`;

  // Right Panel: Core Champions & Shopping Components
  const coreEntries = Array.from(board.entries()).filter(([, e]) => e.isCore || (e.items && e.items.length));
  document.getElementById('builder-core-list').innerHTML = coreEntries.length
    ? coreEntries.map(([cellKey, e]) => {
        const u = unitMap.get(e.apiName);
        if (!u) return '';
        return `
          <div class="core-unit-row">
            <div style="display:flex;align-items:center;gap:7px;min-width:0;">
              <img src="${esc(u.iconUrl)}" style="width:26px;height:26px;border-radius:999px;border:1.5px solid var(--gold);" alt="" />
              <strong style="font-size:12px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(u.nameVI)}</strong>
            </div>
            <div class="item-icons-row">
              ${(e.items || []).map((it, idx) => `<img src="${esc(it.iconUrl || '')}" data-tip-item="${esc(it.nameVI)}" data-core-cell="${esc(cellKey)}" data-core-item="${idx}" style="cursor:pointer;" title="Bấm để gỡ trang bị" alt=""/>`).join('') || '<span class="muted" style="font-size:11px;">Trống 0/3</span>'}
            </div>
          </div>
        `;
      }).join('')
    : `<div class="muted" style="font-size:12px;">Nhấp đúp tướng trên bàn hoặc gắn đồ để ghim Chủ Lực.</div>`;

  document.querySelectorAll('[data-core-cell]').forEach((img) => img.addEventListener('click', () => {
    const entry = board.get(img.dataset.coreCell);
    if (!entry) return;
    entry.items.splice(Number(img.dataset.coreItem), 1);
    renderBuilderView();
  }));

  const compNeeds = new Map();
  for (const entry of board.values()) {
    for (const it of entry.items || []) for (const cn of it.compositionVI || []) compNeeds.set(cn, (compNeeds.get(cn) || 0) + 1);
  }
  const compDefMap = new Map(state.db.components.map((c) => [c.nameVI, c]));
  document.getElementById('builder-components-strip').innerHTML = Array.from(compNeeds.entries()).map(([nm, cnt]) => {
    const def = compDefMap.get(nm);
    return `<span class="recipe-pill"><img src="${esc(def?.iconUrl || '')}" alt=""/>${esc(def?.shortLabel || nm)} ×${cnt}</span>`;
  }).join('') || `<span class="muted" style="font-size:11.5px;">Gắn trang bị để đếm mảnh.</span>`;

  // Bottom Pool Grid
  document.getElementById('builder-item-cat-pills').classList.toggle('hidden', state.builder.paletteMode !== 'items');
  document.querySelectorAll('#builder-mode-switch .switch-opt').forEach((b) => b.classList.toggle('active', b.dataset.mode === state.builder.paletteMode));

  const q = norm(state.builder.paletteQuery);
  const palEl = document.getElementById('builder-palette-grid');
  if (state.builder.paletteMode === 'units') {
    let list = state.db.units.filter((u) => {
      if (state.builder.costFilter !== 'all') {
        if (state.builder.costFilter === '5') { if (u.cost < 5) return false; }
        else if (u.cost !== Number(state.builder.costFilter)) return false;
      }
      if (state.builder.traitFilter !== 'all' && !(u.traitsVI || []).includes(state.builder.traitFilter)) return false;
      return !q || norm(u.nameVI).includes(q) || (u.traitsVI || []).some((t) => norm(t).includes(q));
    }).slice();
    list.sort((a, b) => state.builder.sortBy === 'alpha'
      ? a.nameVI.localeCompare(b.nameVI, 'vi')
      : (b.cost - a.cost || a.avgPlacement - b.avgPlacement));

    palEl.innerHTML = list.map((u) => `
      <button type="button" class="pool-champ-btn" draggable="true" data-add-unit="${esc(u.apiName)}" data-tip-unit="${esc(u.apiName)}">
        <div class="champ-circle-frame cost-${esc(u.cost)}" style="width:44px;height:44px;">
          <img src="${esc(u.iconUrl)}" alt="${esc(u.nameVI)}" loading="lazy" />
        </div>
        <span style="max-width:64px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(u.nameVI)}</span>
      </button>
    `).join('');
    palEl.querySelectorAll('[data-add-unit]').forEach((btn) => {
      btn.addEventListener('dragstart', (e) => {
        const payload = { kind: 'pool-unit', apiName: btn.dataset.addUnit };
        state.builder.draggingPayload = payload;
        e.dataTransfer?.setData('text/plain', JSON.stringify(payload));
      });
      btn.addEventListener('click', () => {
        let targetKey = state.builder.selectedCellKey;
        if (!targetKey || board.has(targetKey)) {
          const empty = [];
          for (let r = 0; r < 4; r++) for (let c = 0; c < 7; c++) if (!board.has(`${r}-${c}`)) empty.push(`${r}-${c}`);
          targetKey = state.builder.selectedCellKey && !board.has(state.builder.selectedCellKey) ? state.builder.selectedCellKey : empty[0];
        }
        if (!targetKey) { showToast('Bàn cờ đã đầy!'); return; }
        if (!board.has(targetKey) && board.size >= 10) { showToast('Tối đa 10 tướng!'); return; }
        board.set(targetKey, { apiName: btn.dataset.addUnit, star: 1, isCore: false, items: [] });
        state.builder.selectedCellKey = targetKey;
        renderBuilderView();
      });
    });
  } else {
    const list = state.db.items.filter((it) => {
      if (state.builder.itemCatFilter !== 'all' && !String(it.category).includes(state.builder.itemCatFilter)) return false;
      return !q || norm(it.nameVI).includes(q) || norm(it.descVI).includes(q);
    });
    palEl.innerHTML = list.map((it) => `
      <button type="button" class="pool-champ-btn" draggable="true" data-add-item="${esc(it.nameVI)}" data-tip-item="${esc(it.nameVI)}">
        <img class="pool-item-square" src="${esc(it.iconUrl)}" alt="${esc(it.nameVI)}" loading="lazy" />
        <span style="max-width:64px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(it.nameVI)}</span>
      </button>
    `).join('');
    const itemByName = new Map(state.db.items.map((x) => [x.nameVI, x]));
    palEl.querySelectorAll('[data-add-item]').forEach((btn) => {
      btn.addEventListener('dragstart', (e) => {
        const payload = { kind: 'pool-item', nameVI: btn.dataset.addItem };
        state.builder.draggingPayload = payload;
        e.dataTransfer?.setData('text/plain', JSON.stringify(payload));
      });
      btn.addEventListener('click', () => {
        const entry = state.builder.selectedCellKey ? board.get(state.builder.selectedCellKey) : null;
        if (!entry) { showToast('Hãy bấm chọn 1 tướng trên bàn hoặc kéo trang bị lên tướng!'); return; }
        const itObj = itemByName.get(btn.dataset.addItem); if (!itObj) return;
        if (entry.items.length >= 3) entry.items.shift();
        entry.items.push(itObj);
        renderBuilderView();
      });
    });
  }
}

// Builder Controls Event Wiring
document.getElementById('builder-comp-title').addEventListener('input', (e) => { state.builder.title = e.target.value; });
document.getElementById('builder-playstyle').addEventListener('change', (e) => { state.builder.playstyle = e.target.value; });
document.getElementById('builder-notes-input').addEventListener('input', (e) => { state.builder.notes = e.target.value; });
document.getElementById('btn-emb-dec').addEventListener('click', () => { state.builder.emblems = Math.max(0, state.builder.emblems - 1); renderBuilderView(); });
document.getElementById('btn-emb-inc').addEventListener('click', () => { state.builder.emblems = Math.min(5, state.builder.emblems + 1); renderBuilderView(); });

document.getElementById('builder-stage-tabs').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#builder-stage-tabs .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active');
  state.builder.activeStage = p.dataset.bstage;
  state.builder.selectedCellKey = null;
  renderBuilderView();
});

document.getElementById('builder-mode-switch').addEventListener('click', (e) => {
  const b = e.target.closest('.switch-opt'); if (!b) return;
  state.builder.paletteMode = b.dataset.mode;
  renderBuilderView();
});
document.getElementById('builder-palette-search').addEventListener('input', (e) => { state.builder.paletteQuery = e.target.value; renderBuilderView(); });
document.getElementById('builder-sort-toggle').addEventListener('click', (e) => {
  state.builder.sortBy = state.builder.sortBy === 'cost' ? 'alpha' : 'cost';
  e.target.textContent = state.builder.sortBy === 'cost' ? 'Giá vàng ↓' : 'Tên A–Z';
  renderBuilderView();
});
document.getElementById('builder-cost-pills').addEventListener('click', (e) => {
  const b = e.target.closest('.seg-btn'); if (!b) return;
  document.querySelectorAll('#builder-cost-pills .seg-btn').forEach((x) => x.classList.remove('active'));
  b.classList.add('active'); state.builder.costFilter = b.dataset.bcost; renderBuilderView();
});
document.getElementById('builder-trait-select').addEventListener('change', (e) => { state.builder.traitFilter = e.target.value; renderBuilderView(); });
document.getElementById('builder-item-cat-pills').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#builder-item-cat-pills .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.builder.itemCatFilter = p.dataset.bitemcat; renderBuilderView();
});
document.getElementById('btn-builder-clear-filters').addEventListener('click', () => {
  state.builder.paletteQuery = '';
  state.builder.costFilter = 'all';
  state.builder.traitFilter = 'all';
  state.builder.itemCatFilter = 'all';
  document.getElementById('builder-palette-search').value = '';
  document.getElementById('builder-trait-select').value = 'all';
  document.querySelectorAll('#builder-cost-pills .seg-btn').forEach((x) => x.classList.toggle('active', x.dataset.bcost === 'all'));
  renderBuilderView();
});

document.getElementById('btn-builder-clear').addEventListener('click', () => {
  getCurrentBuilderBoard().clear();
  state.builder.selectedCellKey = null;
  renderBuilderView();
});
document.getElementById('btn-builder-bis').addEventListener('click', () => {
  const board = getCurrentBuilderBoard();
  if (!board.size) { showToast('Hãy đặt tướng lên bàn trước!'); return; }
  const unitMap = new Map(state.db.units.map((u) => [u.apiName, u]));
  const itemByName = new Map(state.db.items.map((x) => [x.nameVI, x]));
  const targets = Array.from(board.values())
    .sort((a, b) => (b.isCore ? 1 : 0) - (a.isCore ? 1 : 0) || ((unitMap.get(b.apiName)?.cost || 1) - (unitMap.get(a.apiName)?.cost || 1)))
    .slice(0, 3);
  let attached = 0;
  for (const entry of targets) {
    const u = unitMap.get(entry.apiName);
    const coreList = u?.curatedBIS?.coreCraftables?.length ? u.curatedBIS.coreCraftables : (u?.bestItems || []);
    const recItems = coreList.slice(0, 3).map((b) => itemByName.get(b.nameVI)).filter(Boolean);
    if (recItems.length) {
      entry.items = recItems;
      entry.isCore = true;
      attached++;
    }
  }
  renderBuilderView();
  showToast(`Đã tự động gắn đồ chuẩn cho ${attached} chủ lực!`);
});

document.getElementById('btn-builder-copy').addEventListener('click', () => {
  const apis = Array.from(getCurrentBuilderBoard().values()).map((x) => x.apiName);
  if (!apis.length) { showToast('Hãy đặt ít nhất 1 tướng lên bàn!'); return; }
  const code = encodeTeamCode(apis);
  navigator.clipboard?.writeText(code);
  showToast(`Đã chép mã ${code}`);
});

document.getElementById('btn-builder-share').addEventListener('click', () => {
  const slots = serializeStageCells(state.builder.stages.final);
  if (!slots.length) { showToast('Hãy đặt tướng lên bàn trước khi chia sẻ!'); return; }
  const compact = {
    t: state.builder.title,
    p: state.builder.playstyle,
    e: state.builder.emblems,
    u: slots.map((s) => [s.row, s.col, s.apiName, s.star, s.isCore ? 1 : 0, s.items])
  };
  const encoded = btoa(unescape(encodeURIComponent(JSON.stringify(compact))));
  const shareUrl = `${window.location.origin}/#builder/${encoded}`;
  history.replaceState(null, '', `#builder/${encoded}`);
  navigator.clipboard?.writeText(shareUrl);
  showToast('Đã chép liên kết chia sẻ đội hình!');
});

document.getElementById('btn-builder-push-mac').addEventListener('click', () => pushCompToMacApp({ kind: 'builder' }));
document.getElementById('btn-builder-mirror').addEventListener('click', () => {
  const board = getCurrentBuilderBoard();
  const flipped = new Map();
  for (const [k, entry] of board.entries()) {
    const [r, c] = k.split('-').map(Number);
    flipped.set(`${r}-${Math.max(0, Math.min(6, 6 - c))}`, entry);
  }
  state.builder.stages[state.builder.activeStage] = flipped;
  state.builder.selectedCellKey = null;
  renderBuilderView();
  showToast('⇄ Đã lật gương trái ↔ phải bàn cờ 4×7!');
});

document.getElementById('btn-builder-save').addEventListener('click', async () => {
  const finalSlots = serializeStageCells(state.builder.stages.final);
  if (!finalSlots.length) { showToast('Hãy đặt ít nhất 1 tướng trên Đội hình đích để lưu!'); return; }
  const title = (document.getElementById('builder-comp-title').value || '').trim() || 'Đội Hình Tự Tạo';
  const teamCode = encodeTeamCode(finalSlots.map((s) => s.apiName));
  const compId = state.builder.editingId || `ucomp_${Date.now().toString(36)}`;
  const payload = {
    id: compId,
    title,
    playstyle: state.builder.playstyle,
    teamCode,
    emblems: state.builder.emblems,
    notes: state.builder.notes,
    slots: finalSlots,
    stages: {
      early: serializeStageCells(state.builder.stages.early),
      mid: serializeStageCells(state.builder.stages.mid)
    },
    updatedAt: new Date().toISOString()
  };

  state.builder.editingId = compId;
  state.myComps = [payload, ...state.myComps.filter((x) => x.id !== compId)];
  writeLocalMyComps(state.myComps);
  document.getElementById('tab-count-mycomps').textContent = String(state.myComps.length);

  if (state.user) {
    try {
      const res = await api('/api/user-comps', { method: 'POST', body: JSON.stringify(payload) });
      if (res?.comp?.id) state.builder.editingId = res.comp.id;
      showToast(`Đã lưu "${title}" vào Kho & Tài khoản!`);
    } catch (err) {
      showToast(`Đã lưu trên trình duyệt (${err.message})`);
    }
  } else {
    showToast(`Đã lưu "${title}" vào Đội Hình Của Tôi!`);
  }
});

document.getElementById('btn-builder-import').addEventListener('click', () => {
  const raw = document.getElementById('builder-import-input').value.trim();
  if (!raw.startsWith('02') || raw.length < 32) { showToast('Mã cần bắt đầu bằng 02...TFTSet19'); return; }
  const body = raw.slice(2, 32).toLowerCase();
  const byCode = new Map(state.db.units.filter((u) => u.code).map((u) => [String(u.code).toLowerCase().padStart(3, '0'), u]));
  const board = getCurrentBuilderBoard();
  board.clear();
  let placed = 0;
  for (let i = 0; i < 10; i++) {
    const chunk = body.slice(i * 3, i * 3 + 3); if (chunk === '000') continue;
    const u = byCode.get(chunk) || byCode.get(chunk.replace(/^0+/, ''));
    if (u) {
      board.set(`${u.role === 'tank' || u.role === 'fighter' ? 0 : 3}-${placed % 7}`, { apiName: u.apiName, star: 1, isCore: false, items: [] });
      placed++;
    }
  }
  renderBuilderView();
  showToast(`Đã nhập ${placed} tướng từ mã Team Planner!`);
});

// =========================================================================
// VIEW 4–10: OPENERS, PRO FLEX, SMEECH, ORNN, GPI, DATABASE & AUTH/BILLING
// =========================================================================
function renderOpenersView() {
  const unitMap = new Map(state.db.units.map((u) => [u.apiName, u]));
  const el = document.getElementById('openers-grid');
  const filtered = (state.db.earlyOpeners || []).filter((op) =>
    state.openerCondition === 'all' || op.conditionCategory === state.openerCondition
  );
  el.innerHTML = filtered.map((op) => {
    const localMap = new Map(unitMap);
    for (const u of op.units || []) localMap.set(u.apiName, { ...(unitMap.get(u.apiName) || {}), ...u });
    return `
      <div class="moba-card opener-card">
        <div class="opener-splash-top" style="background-image:url('${esc(op.splashUrl || '')}')">
          <div class="opener-splash-inner">
            <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;margin-bottom:6px;">
              <strong style="font-size:14.5px;">${esc(op.title)}</strong>
              <span class="style-pill" style="color:var(--gold);">${esc(op.stageHint)} · Lv.${op.level}</span>
            </div>
            <div class="synergy-hex-grid">
              ${(op.activeTraits || []).map((tr) => renderTraitHexPill(tr)).join('')}
            </div>
          </div>
        </div>
        <div class="opener-flow-strip">
          <span class="opener-flow-tag">${esc(op.conditionLabel || op.streakStyle)}</span>
          ${(op.recommendedComponents || []).map((cp) => `
            <span class="recipe-pill" title="Mảnh ưu tiên: ${esc(cp.nameVI)}">
              <img src="${esc(cp.iconUrl || '')}" alt=""/>${esc(cp.shortLabel)}
            </span>
          `).join('')}
          ${(op.slammableItems || []).length ? `
            <span class="muted" style="font-size:11px;">➔ Slam:</span>
            ${(op.slammableItems || []).map((sl) => `
              <span class="recipe-pill" data-tip-item="${esc(sl.nameVI)}">
                ${sl.iconUrl ? `<img src="${esc(sl.iconUrl)}" alt=""/>` : ''}${esc(sl.nameVI)}
              </span>
            `).join('')}
          ` : ''}
        </div>
        <div class="muted" style="font-size:12px;">${esc(op.holderNote)}</div>
        ${renderHoneycombBoard(op.positions, localMap, { size: 'mini' })}
        <div>
          <div class="micro-label" style="margin-bottom:6px;">Xoay sang ${(op.pivotComps || []).length} hướng Meta dùng chung đồ</div>
          <div style="display:flex;flex-wrap:wrap;gap:6px;">
            ${(op.pivotComps || []).map((pc) => `
              <button class="pivot-branch-btn jump-comp-btn" data-comp-id="${esc(pc.id)}">
                <span class="moba-tier ${esc(pc.tier)}" style="width:18px;height:20px;font-size:10px;">${esc(pc.tier)}</span>
                <span><strong>${esc(pc.title)}</strong> <small class="muted">· ${esc(pc.sharedReason || pc.style)}</small></span>
              </button>
            `).join('')}
          </div>
        </div>
      </div>
    `;
  }).join('') || `<div class="moba-card muted">Không có nhánh mở bài khớp điều kiện đang chọn.</div>`;
  el.querySelectorAll('.jump-comp-btn').forEach((btn) => btn.addEventListener('click', () => openCompGuide(btn.dataset.compId)));
}

document.getElementById('openers-condition-pills').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#openers-condition-pills .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active');
  state.openerCondition = p.dataset.opcond;
  renderOpenersView();
});

function renderFlexView() {
  const picker = document.getElementById('flex-component-picker');
  picker.innerHTML = state.db.components.map((c) => `
    <button class="comp-btn" data-flex-add="${esc(c.nameVI)}" data-flex-icon="${esc(c.iconUrl)}">
      <img src="${esc(c.iconUrl)}" alt="${esc(c.shortLabel)}" /><span>${esc(c.shortLabel)}</span>
    </button>
  `).join('');
  picker.querySelectorAll('[data-flex-add]').forEach((b) => b.addEventListener('click', () => {
    if (state.flexComponents.length >= 6) state.flexComponents.shift();
    state.flexComponents.push({ nameVI: b.dataset.flexAdd, iconUrl: b.dataset.flexIcon });
    renderFlexResults();
  }));

  const uq = norm(state.flexUnitQuery);
  const uPicker = document.getElementById('flex-unit-picker');
  uPicker.innerHTML = state.db.units.filter((u) => !uq || norm(u.nameVI).includes(uq)).slice(0, 25).map((u) => `
    <button class="comp-btn ${state.flexHeldUnitApis.includes(u.apiName) ? 'active' : ''}" data-flex-unit="${esc(u.apiName)}">
      <img src="${esc(u.iconUrl)}" alt="${esc(u.nameVI)}" /><span style="white-space:nowrap;overflow:hidden;max-width:52px;">${esc(u.nameVI)}</span>
    </button>
  `).join('');
  uPicker.querySelectorAll('[data-flex-unit]').forEach((b) => b.addEventListener('click', () => {
    const apiName = b.dataset.flexUnit;
    const idx = state.flexHeldUnitApis.indexOf(apiName);
    if (idx >= 0) state.flexHeldUnitApis.splice(idx, 1);
    else if (state.flexHeldUnitApis.length < 8) state.flexHeldUnitApis.push(apiName);
    renderFlexView();
  }));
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
    prevEl.innerHTML = `<div class="micro-label">Chi Tiết Đội Hình</div><div class="muted" style="font-size:12.5px;">Sơ đồ Lục giác và hướng dẫn Đi chợ sẽ hiện tại đây.</div>`;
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
            <strong style="color:var(--gold);">#1 Phương án Tối Ưu Nhất (Plus)</strong>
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
          <span class="metric-good" style="font-family:'JetBrains Mono',monospace;">${m.score}%</span>
        </div>
        <div class="muted" style="font-size:11.5px;margin-top:3px;">Slam: <strong style="color:var(--gold);">${esc(m.craftable.join(', ') || 'Tích thêm mảnh')}</strong> · TB ${Number(m.comp.avgPlacement).toFixed(2)}</div>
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
      <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;gap:6px;">
        <strong>[${esc(c.tier)}] ${esc(c.title)}</strong>
        <div style="display:flex;gap:5px;">
          <button class="btn btn-primary btn-xs push-flex-mac" data-id="${esc(c.id)}">App Mac</button>
          <button class="btn btn-dark btn-xs open-flex-guide" data-id="${esc(c.id)}">Giáo Án</button>
          <button class="btn btn-gold btn-xs copy-flex-code" data-code="${esc(c.teamCode)}">Chép mã</button>
        </div>
      </div>
      <div class="synergy-hex-grid" style="margin-bottom:9px;">${(c.activeTraits || []).map((tr) => renderTraitHexPill(tr)).join('')}</div>
      ${finalStep ? renderHoneycombBoard(finalStep.positions, compUnitMap, { unitItemsMap: itemMap, threeStarSet: new Set(c.threeStarApis || []), size: 'mini' }) : ''}
      <div class="carousel-chain" style="margin-top:10px;">
        <span class="muted" style="font-size:11.5px;font-weight:700;">Đi chợ:</span>
        ${(c.carouselPriority || []).map((cp, i) => `${i > 0 ? '<span class="priority-arrow">›</span>' : ''}<span class="car-item-box" data-tip-item="${esc(cp.nameVI)}"><img src="${esc(cp.iconUrl || '')}" alt=""/></span>`).join('')}
      </div>
    `;
    prevEl.querySelector('.push-flex-mac')?.addEventListener('click', () => pushCompToMacApp({ kind: 'comp', comp: c }));
    prevEl.querySelector('.copy-flex-code')?.addEventListener('click', (b) => { navigator.clipboard?.writeText(b.target.dataset.code); showToast(`Đã chép mã ${c.title}!`); });
    prevEl.querySelector('.open-flex-guide')?.addEventListener('click', (b) => openCompGuide(b.target.dataset.id));
  }
}
document.getElementById('flex-unit-search').addEventListener('input', (e) => { state.flexUnitQuery = e.target.value; renderFlexView(); });
document.getElementById('btn-clear-flex').addEventListener('click', () => { state.flexComponents = []; state.flexHeldUnitApis = []; renderFlexView(); });

// SMEECH 9 NON-UNIQUE TRAITS SOLVER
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
  const top3 = beam.slice(0, 3).map((b) => ({ board: b, ev: evaluateBoard(b), traits: computeActiveTraitsClient(b, emblems).list }));

  resultsEl.innerHTML = top3.map((sol, idx) => {
    const canUnlockSmeech = sol.ev.totalTraitsWithEmblems >= 9;
    const pos = sol.board.map((u, i) => ({ unitApi: u.apiName, row: u.role === 'tank' || u.role === 'fighter' ? 0 : 3, col: i % 7 }));
    const code = encodeTeamCode(sol.board.map((u) => u.apiName));
    return `
      <div class="moba-card">
        <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px;margin-bottom:10px;">
          <div>
            <strong>Phương án #${idx + 1} · ${sol.ev.totalTraitsWithEmblems} Tộc/Hệ Kích Hoạt</strong>
            <span class="diff-pill ${canUnlockSmeech ? 'easy' : 'medium'}" style="margin-left:6px;">
              ${canUnlockSmeech ? '✓ ĐỦ ĐIỀU KIỆN MỞ SMEECH' : 'Cần thêm Ấn/Tướng'}
            </span>
          </div>
          <div style="display:flex;gap:6px;">
            <button class="btn btn-dark btn-xs smeech-builder-btn" data-idx="${idx}">Mở trong Builder</button>
            <button class="btn btn-gold btn-xs smeech-copy-btn" data-code="${esc(code)}">Chép mã 02...</button>
          </div>
        </div>
        <div class="synergy-hex-grid" style="margin-bottom:10px;">
          ${sol.traits.map((t) => renderTraitHexPill(t)).join('')}
          ${emblems > 0 ? `<span class="curated-pill-badge">+${emblems} Ấn Tộc Hệ</span>` : ''}
        </div>
        ${renderHoneycombBoard(pos, unitMap)}
      </div>
    `;
  }).join('');

  resultsEl.querySelectorAll('.smeech-copy-btn').forEach((btn) => btn.addEventListener('click', () => { navigator.clipboard?.writeText(btn.dataset.code); showToast('Đã chép mã Smeech!'); }));
  resultsEl.querySelectorAll('.smeech-builder-btn').forEach((btn) => btn.addEventListener('click', () => {
    const b = top3[Number(btn.dataset.idx)].board;
    const pos = b.map((u, i) => ({ unitApi: u.apiName, row: u.role === 'tank' || u.role === 'fighter' ? 0 : 3, col: i % 7 }));
    loadCompIntoBuilder(b.map((u) => u.apiName), pos, new Map(), { title: `Smeech ${lv} Slot (${emblems} Ấn)`, emblems });
  }));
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

// ORNN ARTIFACTS & AUGMENTS COMP FINDER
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
          <h3 style="margin:0;">${esc(sel.nameVI)} <span class="style-pill" style="margin-left:6px;">Tier ${esc(sel.tier)} · TB ${Number(sel.avgPlacement).toFixed(2)}</span></h3>
          <div class="muted" style="font-size:12.5px;margin-top:3px;">${esc(sel.descVI)}</div>
        </div>
      </div>
      <div class="micro-label">Tướng Cầm Chuẩn Nhất</div>
      <div style="display:flex;flex-wrap:wrap;gap:6px;margin-bottom:16px;">
        ${(sel.topHolders || []).map((h) => `<span class="recipe-pill" data-tip-unit="${esc(h.apiName)}"><img src="${esc(h.iconUrl || '')}" alt=""/>${esc(h.nameVI)}</span>`).join('') || '<span class="muted">Đa dụng nhiều tướng</span>'}
      </div>
      <div class="micro-label">Đội Hình Khai Thác Tốt Nhất</div>
      <div style="display:flex;flex-direction:column;gap:8px;">
        ${matched.map((c) => `
          <div class="item-row-box">
            <div><span class="moba-tier ${esc(c.tier)}" style="width:22px;height:24px;font-size:11px;margin-right:6px;">${esc(c.tier)}</span><strong>${esc(c.title)}</strong> <span class="muted" style="font-size:12px;">· ${esc(c.style)} · TB ${Number(c.avgPlacement).toFixed(2)}</span></div>
            <button class="btn btn-gold btn-xs ornn-jump-comp" data-id="${esc(c.id)}">Xem Giáo Án</button>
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
        <img src="${esc(sel.iconUrl)}" style="width:48px;height:48px;border-radius:8px;border:1.5px solid var(--gold);" alt=""/>
        <div>
          <h3 style="margin:0;">${esc(sel.nameVI)} <span class="style-pill" style="margin-left:6px;">Tier ${esc(sel.tier)} · ${esc((sel.rounds || []).join('/'))}</span></h3>
          <div class="muted" style="font-size:12.5px;margin-top:3px;">${esc(sel.descVI)}</div>
        </div>
      </div>
      <div class="micro-label">Đội Hình Phù Hợp Với Lõi Này</div>
      <div style="display:flex;flex-direction:column;gap:8px;">
        ${listToShow.map((c) => `
          <div class="item-row-box">
            <div><span class="moba-tier ${esc(c.tier)}" style="width:22px;height:24px;font-size:11px;margin-right:6px;">${esc(c.tier)}</span><strong>${esc(c.title)}</strong> <span class="muted" style="font-size:12px;">· ${esc(c.style)} · TB ${Number(c.avgPlacement).toFixed(2)}</span></div>
            <button class="btn btn-gold btn-xs ornn-jump-comp" data-id="${esc(c.id)}">Xem Giáo Án</button>
          </div>
        `).join('')}
      </div>
    `;
  }
  out.querySelectorAll('.ornn-jump-comp').forEach((b) => b.addEventListener('click', () => openCompGuide(b.dataset.id)));
}
document.getElementById('ornn-mode-pills').addEventListener('click', (e) => {
  const p = e.target.closest('.pill'); if (!p) return;
  document.querySelectorAll('#ornn-mode-pills .pill').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.ornnView.mode = p.dataset.mode; state.ornnView.selectedId = null; renderOrnnAugView();
});
document.getElementById('ornn-search').addEventListener('input', (e) => { state.ornnView.query = e.target.value; renderOrnnAugView(); });

// 5-AXIS GPI RADAR
const GPI_PRESETS = {
  challenger: { scores: [91, 88, 94, 85, 89], insights: ['Kinh tế cực chặt: Không rò rỉ mốc 30/40/50 vàng ở Stage 3.', 'Tỉ lệ chuẩn đồ chủ lực đạt 94% theo Meta 1.56M trận.', 'Nhịp lên Cấp 8 vòng 4-2 giữ trên 38 vàng để roll dứt điểm.'] },
  diamond: { scores: [78, 82, 85, 72, 76], insights: ['Thỉnh thoảng roll sớm 1–2 lần ở Cấp 6 gây chậm nhịp Cấp 8 1 vòng.', 'Cân nhắc ghép sớm đồ thủ giữ máu đầu Stage 3 thay vì ôm mảnh quá lâu.'] },
  gold: { scores: [58, 64, 70, 55, 62], insights: ['Phát hiện rò rỉ lãi kép ở vòng 3-2 / 3-5 khi lên cấp làm tụt mốc 50 vàng.', 'Ưu tiên giữ 2★ đầu trận cầm hộ đồ thay vì chờ mua đúng tướng cuối mới ghép.'] }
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
    <svg width="54" height="54" viewBox="0 0 54 54">
      <circle cx="27" cy="27" r="22" fill="none" stroke="rgba(255,255,255,0.12)" stroke-width="4.5"/>
      <circle cx="27" cy="27" r="22" fill="none" stroke="url(#gpiGrad)" stroke-width="4.5" stroke-linecap="round"
        stroke-dasharray="${circum.toFixed(1)}" stroke-dashoffset="${offset.toFixed(1)}" transform="rotate(-90 27 27)"/>
      <defs><linearGradient id="gpiGrad" x1="0" y1="0" x2="1" y2="1"><stop offset="0%" stop-color="#4dabff"/><stop offset="100%" stop-color="#f2bf43"/></linearGradient></defs>
      <text x="27" y="31.5" text-anchor="middle" fill="#f2bf43" font-size="14" font-weight="800">${overall}</text>
    </svg>
  `;

  const cx = 148, cy = 145, R = 102;
  const point = (idx, ratio) => { const a = (-90 + idx * 72) * (Math.PI / 180); return [cx + Math.cos(a) * R * ratio, cy + Math.sin(a) * R * ratio]; };
  const rings = [0.25, 0.5, 0.75, 1.0].map((r) => `<polygon points="${labels.map((_, i) => point(i, r).join(',')).join(' ')}" fill="none" stroke="rgba(255,255,255,0.12)" stroke-width="1"/>`).join('');
  const axes = labels.map((lbl, i) => {
    const [x2, y2] = point(i, 1), [lx, ly] = point(i, 1.22);
    return `<line x1="${cx}" y1="${cy}" x2="${x2}" y2="${y2}" stroke="rgba(255,255,255,0.16)" stroke-width="1"/><text x="${lx}" y="${ly + 4}" text-anchor="middle" fill="#9b9bb4" font-size="11.5" font-weight="700">${lbl}</text>`;
  }).join('');
  const challPts = challBench.map((v, i) => point(i, v / 100).join(',')).join(' ');
  const polyPts = vals.map((v, i) => point(i, Math.max(0.15, v / 100)).join(',')).join(' ');

  document.getElementById('gpi-svg-wrap').innerHTML = `
    <svg width="296" height="290" viewBox="0 0 296 290">
      ${rings}${axes}
      <polygon points="${challPts}" fill="rgba(242,191,67,0.06)" stroke="#f2bf43" stroke-width="1.4" stroke-dasharray="4 3"/>
      <polygon points="${polyPts}" fill="rgba(77,171,255,0.24)" stroke="#4dabff" stroke-width="2.2"/>
      ${vals.map((v, i) => { const [px, py] = point(i, Math.max(0.15, v / 100)); return `<circle cx="${px}" cy="${py}" r="4.2" fill="#f2bf43" stroke="#12121f" stroke-width="1.5"/>`; }).join('')}
    </svg>
  `;
  document.getElementById('gpi-axes-bars').innerHTML = labels.map((lbl, i) => `
    <div>
      <div class="axis-row-top"><span>${lbl}</span><strong class="metric-good">${vals[i]} / 100</strong></div>
      <div class="axis-track"><div class="axis-fill" style="width:${vals[i]}%"></div></div>
    </div>
  `).join('');
  document.getElementById('gpi-insights-list').innerHTML = preset.insights.map((txt) => `<div class="insight-pill">${esc(txt)}</div>`).join('');

  const lobbyBox = document.getElementById('gpi-lobby-forensics');
  if (lobbyBox) {
    const standings = customData?.standings || [];
    if (!standings.length) {
      lobbyBox.classList.add('hidden');
      lobbyBox.innerHTML = '';
    } else {
      const unitMap = new Map(state.db.units.map((u) => [u.apiName, u]));
      lobbyBox.classList.remove('hidden');
      lobbyBox.innerHTML = `
        <div class="micro-label" style="margin-bottom:10px;">SOI BỂ CẢ 8 NHÀ TRONG PHÒNG (${esc(customData.headerLabel || 'TFTEoGStats.json')})</div>
        <div>
          ${standings.map((p) => `
            <div class="lobby-eog-row ${p.isMe ? 'me' : ''}">
              <strong style="color:${p.isMe ? 'var(--gold)' : (p.placement <= 4 ? 'var(--emerald)' : 'var(--muted)')};font-family:'JetBrains Mono',monospace;">#${p.placement}</strong>
              <strong style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(p.playerName)}${p.isMe ? ' (Bạn)' : ''}</strong>
              <div class="item-icons-row">
                ${(p.units || []).slice(0, 8).map((u) => {
                  const uRec = unitMap.get(u.apiName) || {};
                  const starStr = '★'.repeat(Math.max(1, u.starLevel || 1));
                  return `<img src="${esc(uRec.iconUrl || unitIconFallback(u.apiName))}" data-tip-unit="${esc(u.apiName)}" title="${esc(starStr + ' ' + (u.nameVI || u.apiName))}" style="border-radius:999px;border:1px solid ${u.starLevel >= 3 ? 'var(--gold)' : 'var(--border)'};" alt=""/>`;
                }).join('')}
              </div>
              <div>
                ${(p.contestedUnitsVI || []).length ? `<span class="delta-pill trap">Tranh: ${esc(p.contestedUnitsVI.slice(0, 2).join(', '))} (${p.contestedCopiesCount})</span>` : '<span class="muted" style="font-size:11px;">Không trùng carry</span>'}
              </div>
            </div>
          `).join('')}
        </div>
      `;
    }
  }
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
    const players = (json?.statsBlock?.players || []).slice().sort((a, b) => (a.ffaStanding || 8) - (b.ffaStanding || 8));
    const me = players[0];
    if (!me) { showToast('Không đọc được players từ file JSON'); return; }
    const standing = me.ffaStanding || 4;
    const unitMap = new Map(state.db.units.map((u) => [u.apiName, u]));
    const myUnits = me.boardPieces || [];
    const twoStars = myUnits.filter((p) => (p.starLevel || 1) >= 2).length;
    const totalPieces = Math.max(1, myUnits.length);
    const itemsEquipped = myUnits.reduce((acc, p) => acc + (p.itemNames?.length || 0), 0);

    const resolveUnitApi = (rawApi) => {
      if (unitMap.has(rawApi)) return rawApi;
      const clean = String(rawApi || '').replace(/^TFT19_/, '').replace(/^DA_/, '').replace(/19$/, '').toLowerCase();
      return state.db.units.find((u) => norm(u.apiName).includes(clean) || norm(u.nameEN) === clean)?.apiName || rawApi;
    };
    const myCarryApis = new Set(myUnits.filter((p) => (p.itemNames?.length || 0) >= 2 || (p.price || 1) >= 4).map((p) => resolveUnitApi(p.championName)));
    const contestedTotals = new Map();
    const standings = players.map((pl, idx) => {
      const pStanding = pl.ffaStanding || (idx + 1);
      const isMe = pl === me;
      const pName = pl.riotIdGameName ? (pl.riotIdTagLine ? `${pl.riotIdGameName}#${pl.riotIdTagLine}` : pl.riotIdGameName) : (pl.summonerName || `Nhà #${pStanding}`);
      const mappedUnits = (pl.boardPieces || []).map((bp) => {
        const apiName = resolveUnitApi(bp.championName);
        const uObj = unitMap.get(apiName);
        return { apiName, nameVI: uObj?.nameVI || apiName, starLevel: bp.starLevel || 1 };
      });
      const contestedUnitsVI = [];
      let contestedCopiesCount = 0;
      if (!isMe) {
        for (const u of mappedUnits) {
          if (myCarryApis.has(u.apiName)) {
            const copies = u.starLevel >= 3 ? 9 : (u.starLevel === 2 ? 3 : 1);
            contestedCopiesCount += copies;
            if (!contestedUnitsVI.includes(u.nameVI)) contestedUnitsVI.push(u.nameVI);
            contestedTotals.set(u.nameVI, (contestedTotals.get(u.nameVI) || 0) + copies);
          }
        }
      }
      return { placement: pStanding, playerName: pName, isMe, units: mappedUnits, contestedUnitsVI, contestedCopiesCount };
    });

    const insights = [
      `Trận vừa đọc: Top #${standing} · ${totalPieces} tướng trên bàn (${twoStars} tướng ≥ 2★).`,
      `Tổng trang bị gắn trên bàn: ${itemsEquipped} món.`,
      standing <= 4 ? 'Phong độ vào Top 4 ổn định — tiếp tục giữ mốc lợi tức đầu Stage 3.' : 'Cần nâng tỉ lệ 2★ sớm trước Stage 5 để hạn chế mất máu sâu.'
    ];
    let topContested = null;
    for (const [nm, copies] of contestedTotals.entries()) {
      if (copies >= 4 && (!topContested || copies > topContested.copies)) topContested = { nm, copies };
    }
    if (topContested) {
      insights.push(`🔍 Soi bể 8 nhà: Đối thủ trong phòng giữ ${topContested.copies} bản sao ${topContested.nm} — bể bị tranh mạnh.`);
    }

    renderGPIView({
      scores: [Math.min(98, Math.max(45, 92 - (standing - 1) * 6)), Math.min(96, 55 + totalPieces * 4), Math.min(98, 45 + itemsEquipped * 5), Math.min(95, Math.round(50 + (twoStars / totalPieces) * 45)), Math.min(98, Math.max(40, 95 - (standing - 1) * 7))],
      insights,
      standings,
      headerLabel: `${standings[0]?.playerName || 'Lobby'} · Top #${standing}`
    });
    showToast(`Đã phân tích đủ 8 nhà từ TFTEoGStats.json (Top #${standing})!`);
  } catch { showToast('File không đúng chuẩn TFTEoGStats.json'); }
});

// DATABASE VIEW (UNITS, ITEMS + 10x10 MATRIX, AUGMENTS, ORNN ARTIFACTS, CASHOUTS)
function activateDbTab(tabName) {
  document.querySelectorAll('#db-subtabs .u-tab').forEach((p) => p.classList.toggle('active', p.dataset.dbtab === tabName));
  document.querySelectorAll('.db-pane').forEach((pane) => pane.classList.toggle('hidden', pane.id !== `db-pane-${tabName}`));
}
document.getElementById('db-subtabs').addEventListener('click', (e) => { const p = e.target.closest('.u-tab'); if (p) activateDbTab(p.dataset.dbtab); });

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

  document.getElementById('units-tbody').innerHTML = filtered.map((u, idx) => {
    const bestDelta = (u.itemDeltas || [])[0];
    const deltaChip = bestDelta
      ? `<span class="delta-pill ${bestDelta.delta <= 0 ? 'good' : 'trap'}" title="${esc(bestDelta.nameVI)}: TB ${Number(bestDelta.avgPlacement).toFixed(2)}">Δ ${bestDelta.delta <= 0 ? '' : '+'}${Number(bestDelta.delta).toFixed(2)}</span>`
      : '';
    return `
      <tr>
        <td class="muted">${idx + 1}</td>
        <td><div class="unit-cell">${renderCircularUnit(u, [], {})}<div>${u.unlockVI ? `<div style="font-size:11px;color:var(--gold);font-weight:500;">Mở khóa: ${esc(u.unlockVI)}</div>` : ''}</div></div></td>
        <td><div class="synergy-hex-grid">${(u.traitObjs || []).map((t) => `<span class="style-pill" data-tip-trait="${esc(t.nameVI)}">${t.iconUrl ? `<img src="${esc(t.iconUrl)}" style="width:12px;height:12px;vertical-align:middle;margin-right:3px;" alt=""/>` : ''}${esc(t.nameVI)}</span>`).join('')}</div></td>
        <td><span class="moba-tier ${esc(u.tier)}" style="width:24px;height:27px;font-size:12px;">${esc(u.tier)}</span></td>
        <td class="${u.avgPlacement <= 4.0 ? 'metric-good' : ''}">${Number(u.avgPlacement).toFixed(2)}</td>
        <td><div>${Math.round(u.top4Rate)}%</div><div class="metric-bar-track" style="width:64px;"><div class="metric-bar-fill" style="width:${Math.round(u.top4Rate)}%"></div></div></td>
        <td>${Number(u.winRate).toFixed(1)}%</td>
        <td>
          <div style="display:flex;align-items:center;gap:6px;flex-wrap:wrap;">
            <div class="item-icons-row">${(u.bestItems || []).slice(0, 3).map((i) => `<img src="${esc(i.iconUrl || '')}" alt="" data-tip-item="${esc(i.nameVI)}" />`).join('')}</div>
            ${deltaChip}
          </div>
        </td>
        <td><button type="button" class="btn btn-dark btn-xs open-delta-btn" data-unit-api="${esc(u.apiName)}">Soi Δ</button></td>
      </tr>
    `;
  }).join('');

  document.querySelectorAll('.open-delta-btn').forEach((btn) => btn.addEventListener('click', () => {
    openUnitDeltaExplorer(btn.dataset.unitApi);
  }));
}

function openUnitDeltaExplorer(unitApi) {
  const u = (state.db.units || []).find((x) => x.apiName === unitApi);
  if (!u) return;
  const titleEl = document.getElementById('delta-modal-title');
  const bodyEl = document.getElementById('delta-modal-body');

  titleEl.innerHTML = `
    <div class="champ-circle-frame cost-${esc(u.cost)}" style="width:38px;height:38px;"><img src="${esc(u.iconUrl)}" alt="${esc(u.nameVI)}"/></div>
    <div>
      <strong style="font-size:15px;">Conditional Delta (Δ) · ${esc(u.nameVI)} (${u.cost}v)</strong>
      <div class="muted" style="font-size:11.5px;">TB #${Number(u.avgPlacement).toFixed(2)} · Top4 ${Math.round(u.top4Rate)}% · Thắng ${Number(u.winRate).toFixed(1)}%</div>
    </div>
  `;

  const deltas = u.itemDeltas || [];
  const trios = u.itemTrios || [];
  const matchingComps = (state.db.comps || []).filter((c) => (c.units || []).some((cu) => cu.apiName === u.apiName)).slice(0, 4);

  bodyEl.innerHTML = `
    ${u.unlockVI ? `<div class="insight-pill" style="margin-bottom:10px;"><strong style="color:var(--gold);">Điều kiện mở khóa:</strong> ${esc(u.unlockVI)}</div>` : ''}
    ${u.curatedBIS ? `<div style="margin-bottom:12px;"><div class="micro-label" style="margin-bottom:6px;color:var(--gold);">BIS 4 TẦNG THÁCH ĐẤU (${esc(u.curatedBIS.roleVI || '')})</div>${render4LayerBISHTML(u.curatedBIS)}</div>` : ''}
    <div class="delta-explorer-grid">
      <div>
        <div class="micro-label">ĐỘ CHÊNH HẠNG THỰC TẾ (Δ) KHI GHÉP ĐỒ LÊN ${esc(u.nameVI)}</div>
        <div style="display:flex;flex-direction:column;gap:6px;">
          ${deltas.length ? deltas.map((d) => `
            <div class="delta-item-row" data-tip-item="${esc(d.nameVI)}">
              <div style="display:flex;align-items:center;gap:8px;min-width:0;">
                ${d.iconUrl ? `<img src="${esc(d.iconUrl)}" style="width:26px;height:26px;border-radius:4px;border:1px solid var(--border);" alt=""/>` : ''}
                <div>
                  <div style="font-weight:600;font-size:12.5px;">${esc(d.nameVI)}</div>
                  <div style="display:flex;gap:4px;margin-top:2px;">
                    ${d.isSlammableEarly ? `<span class="style-pill" style="color:var(--cyan);font-size:10px;">Slam sớm giữ máu</span>` : ''}
                    ${d.isTrap ? `<span class="style-pill" style="color:var(--crimson);font-size:10px;">Bẫy stat</span>` : ''}
                  </div>
                </div>
              </div>
              <div style="display:flex;align-items:center;gap:8px;">
                <span class="muted" style="font-size:11.5px;">TB ${Number(d.avgPlacement).toFixed(2)}</span>
                <span class="delta-pill ${d.delta <= -0.25 ? 'good' : (d.delta > 0.15 ? 'trap' : 'mid')}">
                  ${d.delta <= 0 ? '' : '+'}${Number(d.delta).toFixed(2)}
                </span>
              </div>
            </div>
          `).join('') : `<div class="muted" style="font-size:12px;">Tướng phụ / hỗ trợ — dùng chung đồ chuẩn theo đội hình (${esc((u.bestItems || []).map((x) => x.nameVI).join(', ') || 'linh hoạt')}).</div>`}
        </div>
      </div>

      <div>
        <div class="micro-label">BỘ 3 ĐỒ CHUẨN CHỨNG THỰC (TRIOS)</div>
        <div style="display:flex;flex-direction:column;gap:7px;margin-bottom:14px;">
          ${trios.length ? trios.map((tr, idx) => `
            <div class="delta-trio-card">
              <div>
                <div style="font-size:11.5px;font-weight:700;color:var(--gold);margin-bottom:4px;">#${idx + 1} · ${esc(tr.compTitle)}</div>
                <div class="item-icons-row">
                  ${(tr.items || []).map((it) => `<img src="${esc(it.iconUrl || '')}" data-tip-item="${esc(it.nameVI)}" alt="${esc(it.nameVI)}"/>`).join('')}
                </div>
              </div>
              <button type="button" class="btn btn-dark btn-xs delta-open-guide" data-id="${esc(tr.compId)}">Giáo Án</button>
            </div>
          `).join('') : `<div class="muted" style="font-size:12px;">Chưa có trio cố định.</div>`}
        </div>

        <div class="micro-label">ĐỘI HÌNH SỬ DỤNG ${esc(u.nameVI)}</div>
        <div style="display:flex;flex-direction:column;gap:6px;">
          ${matchingComps.map((c) => `
            <div class="delta-trio-card">
              <div style="min-width:0;">
                <span class="moba-tier ${esc(c.tier)}" style="width:20px;height:22px;font-size:10px;margin-right:6px;">${esc(c.tier)}</span>
                <strong style="font-size:12px;">${esc(c.title)}</strong>
              </div>
              <div style="display:flex;gap:4px;">
                <button type="button" class="btn btn-primary btn-xs delta-push-mac" data-id="${esc(c.id)}">App Mac</button>
                <button type="button" class="btn btn-dark btn-xs delta-open-guide" data-id="${esc(c.id)}">Xem</button>
              </div>
            </div>
          `).join('')}
        </div>
      </div>
    </div>
  `;

  bodyEl.querySelectorAll('.delta-open-guide').forEach((b) => b.addEventListener('click', () => {
    document.getElementById('delta-explorer-modal').classList.add('hidden');
    openCompGuide(b.dataset.id);
  }));
  bodyEl.querySelectorAll('.delta-push-mac').forEach((b) => b.addEventListener('click', () => {
    const c = findCompOrPlaybookById(b.dataset.id);
    if (c) pushCompToMacApp({ kind: 'comp', comp: c });
  }));

  document.getElementById('delta-explorer-modal').classList.remove('hidden');
}
document.getElementById('units-search').addEventListener('input', (e) => { state.unitFilters.query = e.target.value; renderUnitsTable(); });
document.getElementById('units-cost-filters').addEventListener('click', (e) => {
  const p = e.target.closest('.seg-btn'); if (!p) return;
  document.querySelectorAll('#units-cost-filters .seg-btn').forEach((x) => x.classList.remove('active'));
  p.classList.add('active'); state.unitFilters.cost = p.dataset.cost; renderUnitsTable();
});
document.getElementById('units-tier-filters').addEventListener('click', (e) => {
  const p = e.target.closest('.seg-btn'); if (!p) return;
  document.querySelectorAll('#units-tier-filters .seg-btn').forEach((x) => x.classList.remove('active'));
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
  const proRank = { S: 0, A: 1, B: 2, C: 3 };
  const filtered = state.db.items.filter((it) => {
    if (state.itemFilters.component !== 'all' && !(it.compositionVI || []).includes(state.itemFilters.component)) return false;
    if (state.itemFilters.category !== 'all' && !String(it.category).includes(state.itemFilters.category)) return false;
    return !q || norm(it.nameVI).includes(q) || norm(it.descVI).includes(q);
  });
  if (state.itemFilters.category !== 'all') {
    filtered.sort((a, b) => ((proRank[a.proTier] ?? 9) - (proRank[b.proTier] ?? 9)) || (a.avgPlacement - b.avgPlacement));
  }
  document.getElementById('items-tbody').innerHTML = filtered.slice(0, 90).map((it) => `
    <tr data-tip-item="${esc(it.nameVI)}">
      <td>
        <div class="unit-cell">
          <img src="${esc(it.iconUrl)}" style="width:28px;height:28px;border-radius:6px;" alt=""/>
          <div>
            <div style="display:flex;align-items:center;gap:6px;">
              <span>${esc(it.nameVI)}</span>
              ${it.proTier ? `<span class="pro-tier-pill">PRO ${esc(it.proTier)}</span>` : ''}
            </div>
            <div class="muted" style="font-size:11px;font-weight:400;">${esc(it.category)}</div>
          </div>
        </div>
      </td>
      <td>${(it.recipe || []).length === 2 ? `<div class="recipe-pill"><img src="${esc(it.recipe[0].iconUrl || '')}" alt=""/><span>+</span><img src="${esc(it.recipe[1].iconUrl || '')}" alt=""/></div>` : `<span class="muted">${esc(it.category === 'Ánh Sáng' ? 'Ánh Sáng' : 'Đặc biệt')}</span>`}</td>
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
    <div class="micro-label">Ma Trận Ghép Đồ 10×10 Set 19 (Di chuột vào ô để xem công thức &amp; chỉ số)</div>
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
  const round = state.augmentFilters.round;
  const rarityMap = { Silver: 'Bạc', Gold: 'Vàng', Prismatic: 'Kim Cương' };
  const tierOrder = { S: 0, A: 1, B: 2, C: 3, D: 4 };
  const effTier = (ag) => (round !== 'all' && ag.stageTiers?.[round]) ? ag.stageTiers[round] : (ag.stageTiers?.All || ag.tier);

  const filtered = state.db.augments.filter((a) => {
    if (state.augmentFilters.rarity !== 'all' && a.rarity !== state.augmentFilters.rarity) return false;
    if (round !== 'all' && !(a.rounds || []).includes(round)) return false;
    return !q || norm(a.nameVI).includes(q) || norm(a.descVI).includes(q);
  }).slice().sort((a, b) => ((tierOrder[effTier(a)] ?? 9) - (tierOrder[effTier(b)] ?? 9)) || String(a.nameVI).localeCompare(String(b.nameVI), 'vi'));

  document.getElementById('augments-grid').innerHTML = filtered.slice(0, 120).map((a) => {
    const tBadge = effTier(a);
    const stageBadges = ['2-1', '3-2', '4-2']
      .filter((r) => a.stageTiers?.[r])
      .map((r) => `<span class="stage-tier-mini ${esc(a.stageTiers[r])}">${r}:${esc(a.stageTiers[r])}</span>`)
      .join('');
    return `
      <div class="aug-card ${esc(a.rarity)}" data-tip-aug="${esc(a.apiName)}">
        <img src="${esc(a.iconUrl)}" alt="${esc(a.nameVI)}" loading="lazy"/>
        <div style="flex:1;min-width:0;">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:6px;margin-bottom:4px;">
            <strong style="font-size:13px;">${esc(a.nameVI)}</strong>
            <span class="moba-tier ${esc(tBadge)}" style="width:22px;height:25px;font-size:11px;">${esc(tBadge)}</span>
          </div>
          <div style="display:flex;flex-wrap:wrap;gap:5px;margin-bottom:5px;">
            <span class="style-pill">${esc(rarityMap[a.rarity] || a.rarity)}</span>
            <span class="style-pill">${esc((a.rounds || []).join(' · '))}</span>
            ${stageBadges}
          </div>
          <div class="muted" style="font-size:12px;">${esc(a.descVI)}</div>
        </div>
      </div>
    `;
  }).join('');
}

function renderUnitBISTab() {
  const el = document.getElementById('bis-grid');
  if (!el) return;
  const q = norm(state.bisFilters.query);
  const filtered = (state.db.units || []).filter((u) => {
    if (!u.curatedBIS) return false;
    if (state.bisFilters.cost !== 'all') {
      if (state.bisFilters.cost === '5') { if (u.cost < 5) return false; }
      else if (u.cost !== Number(state.bisFilters.cost)) return false;
    }
    if (!q) return true;
    const bisNames = [
      ...(u.curatedBIS.coreCraftables || []),
      ...(u.curatedBIS.flexCraftables || []),
      ...(u.curatedBIS.radiants || []),
      ...(u.curatedBIS.artifacts || [])
    ].map((x) => x.nameVI).join(' ');
    return norm(`${u.nameVI} ${u.nameEN} ${u.curatedBIS.roleVI || ''} ${bisNames}`).includes(q);
  }).slice().sort((a, b) => (b.cost - a.cost) || (a.avgPlacement - b.avgPlacement));

  el.innerHTML = filtered.map((u) => `
    <div class="bis-unit-card">
      <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;">
        <div class="unit-cell">
          <div class="champ-circle-frame cost-${esc(u.cost)}" style="width:40px;height:40px;"><img src="${esc(u.iconUrl)}" alt="${esc(u.nameVI)}" loading="lazy"/></div>
          <div>
            <strong style="font-size:14px;">${esc(u.nameVI)} (${u.cost}v)</strong>
            <div class="muted" style="font-size:11.5px;">${esc(u.curatedBIS.roleVI || '')} · ${(u.traitsVI || []).join(' · ')}</div>
          </div>
        </div>
        <button type="button" class="btn btn-dark btn-xs bis-open-delta" data-unit-api="${esc(u.apiName)}">Soi Δ</button>
      </div>
      ${render4LayerBISHTML(u.curatedBIS)}
    </div>
  `).join('') || `<div class="moba-card muted">Không có tướng khớp bộ lọc BIS.</div>`;

  el.querySelectorAll('.bis-open-delta').forEach((btn) => {
    btn.addEventListener('click', () => openUnitDeltaExplorer(btn.dataset.unitApi));
  });
}

document.getElementById('bis-search')?.addEventListener('input', (e) => {
  state.bisFilters.query = e.target.value;
  renderUnitBISTab();
});
document.getElementById('bis-cost-filters')?.addEventListener('click', (e) => {
  const b = e.target.closest('.seg-btn'); if (!b) return;
  document.querySelectorAll('#bis-cost-filters .seg-btn').forEach((x) => x.classList.remove('active'));
  b.classList.add('active');
  state.bisFilters.cost = b.dataset.biscost;
  renderUnitBISTab();
});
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

function renderDbArtifactsGrid() {
  const q = norm(state.artifactQuery);
  const filtered = (state.db.artifacts || []).filter((a) => !q || norm(a.nameVI).includes(q) || norm(a.descVI).includes(q));
  document.getElementById('db-artifacts-grid').innerHTML = filtered.map((a) => `
    <div class="aug-card Gold" data-tip-item="${esc(a.nameVI)}">
      <img src="${esc(a.iconUrl)}" alt="${esc(a.nameVI)}" loading="lazy"/>
      <div style="flex:1;min-width:0;">
        <div style="display:flex;justify-content:space-between;align-items:center;gap:6px;margin-bottom:4px;">
          <strong style="font-size:13px;">${esc(a.nameVI)}</strong>
          <span class="moba-tier ${esc(a.tier)}" style="width:22px;height:25px;font-size:11px;">${esc(a.tier)}</span>
        </div>
        <div class="muted" style="font-size:12px;margin-bottom:6px;">${esc(a.descVI)}</div>
        <div class="item-icons-row">${(a.topHolders || []).map((h) => h.iconUrl ? `<img src="${esc(h.iconUrl)}" data-tip-unit="${esc(h.apiName)}" alt=""/>` : '').join('')}</div>
      </div>
    </div>
  `).join('');
}
document.getElementById('db-artifacts-search').addEventListener('input', (e) => { state.artifactQuery = e.target.value; renderDbArtifactsGrid(); });

function renderCashoutsAndEncounters() {
  const pillsEl = document.getElementById('cashout-table-pills');
  const tables = state.db.cashoutTables || [];
  if (!tables.some((t) => t.id === state.cashoutId) && tables[0]) state.cashoutId = tables[0].id;
  pillsEl.innerHTML = tables.map((t) => `
    <button class="pill ${t.id === state.cashoutId ? 'active' : ''}" data-cashout="${esc(t.id)}" style="border:1px solid var(--border);background:${t.id === state.cashoutId ? 'var(--elevated)' : 'var(--card)'};color:#fff;">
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
        <span style="color:var(--gold);font-family:'JetBrains Mono',monospace;">${esc(tr.approxGold)}</span>
        <div>${tr.rewards.map((r) => `<span class="style-pill" style="margin-right:5px;">${esc(r)}</span>`).join('')}</div>
      </div>
    `).join('')}
  ` : '';

  document.getElementById('encounters-grid').innerHTML = (state.db.encounters || []).map((en) => `
    <div class="moba-card">
      <div style="font-weight:700;font-size:14px;color:var(--gold);margin-bottom:4px;">${esc(en.nameVI)}</div>
      <div class="muted" style="font-size:12px;">${esc(en.descVI)}</div>
    </div>
  `).join('');
}

// SHOWCASE, AUTH, PRICING & ACCOUNT DASHBOARD
document.getElementById('showcase-tabs').addEventListener('click', (e) => {
  const btn = e.target.closest('.sc-tab'); if (!btn) return;
  document.querySelectorAll('.sc-tab').forEach((b) => b.classList.remove('active'));
  btn.classList.add('active');
  document.getElementById('showcase-img').src = btn.dataset.img;
  document.getElementById('showcase-caption').textContent = btn.dataset.cap;
});
document.querySelectorAll('[data-close]').forEach((btn) => btn.addEventListener('click', () => document.getElementById(btn.dataset.close).classList.add('hidden')));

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
    await syncMyComps();
    if (state.pendingPlanIdAfterAuth) { const pid = state.pendingPlanIdAfterAuth; state.pendingPlanIdAfterAuth = null; await startCheckout(pid); }
  } catch (err) { errEl.textContent = err.message; errEl.classList.remove('hidden'); }
});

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
        <button class="btn ${p.highlighted ? 'btn-gold' : 'btn-primary'} btn-full plan-select-btn" data-plan="${esc(p.id)}">${isFree ? 'Tải bản Starter' : `Chọn ${p.name}`}</button>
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
    nav.innerHTML = `<button class="btn btn-dark btn-sm" id="btn-open-login">Đăng nhập</button><button class="btn btn-primary btn-sm" id="btn-open-register">Đăng ký</button>`;
    document.getElementById('btn-open-login').addEventListener('click', () => openAuthModal('login'));
    document.getElementById('btn-open-register').addEventListener('click', () => openAuthModal('register'));
    if (state.activeView === 'account') switchView('comps');
    renderFlexResults();
    return;
  }
  nav.innerHTML = `<button class="btn btn-dark btn-sm" id="btn-open-account">${esc(state.user.displayName)}${state.user.role === 'admin' ? ' · Admin' : ''}</button>`;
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
      : data.licenses.map((l) => `<div class="item-row-box"><div><div style="font-weight:700;">${esc(l.planName)} <span class="style-pill">${esc(l.status)}</span></div><div style="margin-top:4px;"><code>${esc(l.licenseKey)}</code></div><div class="muted" style="font-size:11.5px;margin-top:4px;">Tối đa ${l.maxDevices} máy Mac</div></div><button class="btn btn-gold btn-sm copy-key-btn" data-key="${esc(l.licenseKey)}">Chép mã</button></div>`).join('');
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
    renderAdminRiotStatus(adm.riotApiStatus);
  } catch { /* ignore */ }
}

function renderAdminRiotStatus(st) {
  const el = document.getElementById('admin-riot-status');
  if (!el || !st) return;
  const badge = st.configured
    ? `<span class="delta-pill good">Đã gắn Key (${esc(st.maskedKey)})</span>`
    : `<span class="delta-pill mid">Chế độ Zero-Key Live Engine</span>`;
  const txtBadge = st.riotTxtConfigured
    ? ` · <span class="delta-pill good">/riot.txt OK</span>`
    : ` · <span class="muted">Chưa đặt /riot.txt</span>`;
  el.innerHTML = `${badge}${txtBadge} · Nguồn: <strong>${esc(st.activeEngine)}</strong>${st.lastTestMessage ? ` · ${esc(st.lastTestMessage)}` : ''}`;
  const txtInp = document.getElementById('admin-riot-txt-input');
  if (txtInp && !txtInp.value && st.riotTxtToken) txtInp.value = st.riotTxtToken;
}

document.getElementById('btn-save-riot-txt')?.addEventListener('click', async () => {
  const token = document.getElementById('admin-riot-txt-input')?.value.trim() || '';
  const resEl = document.getElementById('admin-riot-txt-result');
  try {
    const res = await api('/api/admin/riot-txt', { method: 'PUT', body: JSON.stringify({ token }) });
    if (resEl) resEl.textContent = res.message || 'Đã cập nhật /riot.txt';
    await refreshAdminConsole();
    showToast(res.configured ? 'Đã bật xác minh /riot.txt!' : 'Đã xóa /riot.txt');
  } catch (err) {
    if (resEl) resEl.textContent = `Lỗi: ${err.message}`;
  }
});

document.getElementById('btn-open-legal-modal')?.addEventListener('click', () => {
  document.getElementById('legal-modal')?.classList.remove('hidden');
});

document.getElementById('btn-save-riot-key')?.addEventListener('click', async () => {
  const rawKey = document.getElementById('admin-riot-key-input').value.trim();
  if (!rawKey) { showToast('Hãy dán mã RGAPI-... trước khi lưu'); return; }
  const resEl = document.getElementById('admin-riot-result');
  resEl.textContent = 'Đang kiểm tra kết nối trực tiếp tới máy chủ Riot VN2...';
  try {
    const res = await api('/api/admin/riot-key', { method: 'PUT', body: JSON.stringify({ apiKey: rawKey, testConnection: true }) });
    renderAdminRiotStatus(res.status);
    resEl.textContent = res.message || 'Đã lưu khóa Riot API Key.';
    document.getElementById('admin-riot-key-input').value = '';
    loadRecentLookupsBar();
    showToast(res.testOk ? 'Riot API Key hoạt động tốt!' : 'Đã lưu khóa Riot Key');
  } catch (err) {
    resEl.textContent = `Lỗi: ${err.message}`;
  }
});

document.getElementById('btn-clear-riot-key')?.addEventListener('click', async () => {
  try {
    const res = await api('/api/admin/riot-key', { method: 'PUT', body: JSON.stringify({ apiKey: '', testConnection: false }) });
    renderAdminRiotStatus(res.status);
    document.getElementById('admin-riot-result').textContent = res.message;
    loadRecentLookupsBar();
    showToast('Đã chuyển sang Zero-Key Engine');
  } catch (err) {
    document.getElementById('admin-riot-result').textContent = `Lỗi: ${err.message}`;
  }
});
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
document.getElementById('btn-logout').addEventListener('click', async () => { await api('/api/auth/logout', { method: 'POST' }); state.user = null; await refreshSessionUI(); await syncMyComps(); showToast('Đã đăng xuất'); });

// =========================================================================
// VIEW 8b: PLAYER LOOKUP, LEADERBOARDS & MULTI-SEARCH LOBBY SCOUT (v5.1)
// =========================================================================
function activatePlayersTab(tab) {
  state.playersView.tab = tab;
  document.querySelectorAll('#pl-subtabs .u-tab').forEach((b) => b.classList.toggle('active', b.dataset.pltab === tab));
  document.getElementById('pl-pane-profile')?.classList.toggle('hidden', tab !== 'profile');
  document.getElementById('pl-pane-leaderboard')?.classList.toggle('hidden', tab !== 'leaderboard');
  document.getElementById('pl-pane-lobby')?.classList.toggle('hidden', tab !== 'lobby');
  if (tab === 'leaderboard' && !state.playersView.leaderboard) {
    loadRegionalLeaderboardAndRender(state.playersView.lbRegion);
  }
}

async function loadRecentLookupsBar() {
  try {
    const res = await api('/api/players/recent?limit=8');
    state.playersView.recent = res.recent || [];
    state.playersView.riotStatus = res.riotStatus || null;
    const badge = document.getElementById('players-engine-badge');
    if (badge && res.riotStatus) {
      badge.textContent = res.riotStatus.configured ? 'Riot Official API + Live Cache' : 'Zero-Key Live Engine · SQLite';
    }
    const bar = document.getElementById('pl-recent-chips');
    if (!bar) return;
    const pinned = state.playersView.pinnedSelf;
    const samples = [
      { region: 'VN2', riotId: 'Amodess#DTV' },
      { region: 'VN2', riotId: 'SSC MeoM3o#3636' },
      { region: 'VN2', riotId: 'IS GIN#NPH' },
      { region: 'VN2', riotId: 'Bà Bướm#2008' }
    ];
    const merged = [];
    const seen = new Set();
    if (pinned?.riotId) {
      merged.push({ ...pinned, isSelf: true });
      seen.add(`${pinned.region}:${norm(pinned.riotId)}`);
    }
    for (const r of [...state.playersView.recent, ...samples]) {
      const k = `${r.region}:${norm(r.riotId)}`;
      if (seen.has(k)) continue;
      seen.add(k);
      merged.push(r);
    }
    bar.innerHTML = `<span class="muted" style="font-size:11.5px;margin-right:4px;">Gợi ý &amp; Đã xem:</span>` +
      merged.slice(0, 7).map((item) => `
        <button type="button" class="player-chip ${item.isSelf ? 'pinned-self' : ''}" data-pick-region="${esc(item.region)}" data-pick-id="${esc(item.riotId)}">
          <span>${item.isSelf ? '★ ' : ''}${esc(item.riotId)}</span>
          <span class="tag-mini">${esc(item.region)}${item.rankShortBadge ? ` · ${esc(item.rankShortBadge)}` : ''}</span>
        </button>
      `).join('');
    bar.querySelectorAll('.player-chip').forEach((btn) => {
      btn.addEventListener('click', () => lookupPlayerAndRender(btn.dataset.pickRegion, btn.dataset.pickId));
    });
  } catch { /* ignore */ }
}

function renderInlinePlayerGPIRadarSVG(gpi) {
  const labels = ['Kinh tế', 'Nhịp cấp', 'Chuẩn đồ', 'Linh hoạt', 'Giữ máu'];
  const vals = [gpi?.economy || 75, gpi?.tempo || 75, gpi?.itemization || 75, gpi?.upgrade || 75, gpi?.survivability || 75];
  const chall = [92, 88, 90, 86, 89];
  const overall = Math.round(vals.reduce((a, b) => a + b, 0) / 5);
  const cx = 122, cy = 104, R = 68;
  const pt = (idx, ratio) => {
    const a = (-90 + idx * 72) * (Math.PI / 180);
    return [cx + Math.cos(a) * R * ratio, cy + Math.sin(a) * R * ratio];
  };
  const rings = [0.33, 0.66, 1.0].map((r) => `<polygon points="${labels.map((_, i) => pt(i, r).join(',')).join(' ')}" fill="none" stroke="rgba(255,255,255,0.11)" stroke-width="1"/>`).join('');
  const axes = labels.map((lbl, i) => {
    const [x2, y2] = pt(i, 1);
    const [lx, ly] = pt(i, 1.25);
    return `<line x1="${cx}" y1="${cy}" x2="${x2}" y2="${y2}" stroke="rgba(255,255,255,0.13)" stroke-width="1"/><text x="${lx}" y="${ly + 3}" text-anchor="middle" fill="#9b9bb4" font-size="10.5" font-weight="700">${lbl}</text>`;
  }).join('');
  const challPts = chall.map((v, i) => pt(i, v / 100).join(',')).join(' ');
  const polyPts = vals.map((v, i) => pt(i, Math.max(0.18, v / 100)).join(',')).join(' ');

  return `
    <svg width="244" height="206" viewBox="0 0 244 206" aria-label="Biểu đồ GPI 5 trục">
      ${rings}${axes}
      <polygon points="${challPts}" fill="rgba(242,191,67,0.05)" stroke="#f2bf43" stroke-width="1.2" stroke-dasharray="3 3"/>
      <polygon points="${polyPts}" fill="rgba(77,171,255,0.26)" stroke="#4dabff" stroke-width="2"/>
      ${vals.map((v, i) => { const [px, py] = pt(i, Math.max(0.18, v / 100)); return `<circle cx="${px}" cy="${py}" r="3.6" fill="#f2bf43" stroke="#12121f" stroke-width="1.4"/>`; }).join('')}
      <text x="${cx}" y="${cy + 5}" text-anchor="middle" fill="#f2f2f8" font-size="14" font-weight="800" font-family="JetBrains Mono,monospace">${overall}</text>
    </svg>
  `;
}

function renderPlayerMatchListInto(prof) {
  const listEl = document.getElementById('pl-matches-list-inner');
  const countEl = document.getElementById('pl-matches-filter-count');
  if (!listEl || !prof) return;

  const filterMode = state.playersView.matchFilter || 'all';
  const q = norm(state.playersView.matchQuery || '');
  const unitLookup = new Map((state.db.units || []).map((u) => [u.apiName, u]));

  const filtered = (prof.matches || []).filter((m) => {
    if (filterMode === 'top1' && m.placement !== 1) return false;
    if (filterMode === 'top4' && m.placement > 4) return false;
    if (filterMode === 'bot4' && m.placement <= 4) return false;
    if (q) {
      const hitTitle = norm(m.compTitle).includes(q);
      const hitUnit = (m.units || []).some((u) => norm(u.nameVI).includes(q) || norm(u.apiName).includes(q));
      if (!hitTitle && !hitUnit) return false;
    }
    return true;
  });

  if (countEl) {
    const avgF = filtered.length ? (filtered.reduce((s, x) => s + x.placement, 0) / filtered.length).toFixed(2) : '—';
    countEl.textContent = `Hiện ${filtered.length}/${(prof.matches || []).length} trận · TB #${avgF}`;
  }

  listEl.innerHTML = filtered.map((m) => {
    const origIdx = (prof.matches || []).indexOf(m);
    const cardCls = m.placement === 1 ? 'p1' : (m.placement <= 4 ? 'p-top4' : 'p-bot4');
    const placeColor = m.placement === 1 ? 'var(--gold)' : (m.placement <= 4 ? 'var(--emerald)' : 'var(--crimson)');
    const whenStr = m.dateTime ? new Date(m.dateTime).toLocaleDateString('vi-VN', { day: '2-digit', month: '2-digit' }) : '';
    const durMin = m.durationSec ? `${Math.round(m.durationSec / 60)}p` : '';
    const hasSet19 = (m.units || []).some((u) => u.isCurrentSet);
    const isExpanded = state.playersView.expandedMatchIds.has(m.id);
    const lobbyList = Array.isArray(m.participants) ? m.participants : [];

    return `
      <div class="pl-match-wrap">
        <article class="pl-match-v2 ${cardCls}">
          <div>
            <div style="font-size:21px;font-weight:800;font-family:'JetBrains Mono',monospace;color:${placeColor};">#${m.placement}</div>
            <div style="font-size:11.5px;font-weight:700;">Lv.${m.level} · ${esc(m.queueLabelVI || 'ĐTCL')}</div>
            <div class="muted" style="font-size:11px;">${whenStr}${durMin ? ` · ${durMin}` : ''}</div>
          </div>
          <div>
            <div class="pl-match-head-row">
              <strong style="font-size:14px;">${esc(m.compTitle)}</strong>
              ${m.compId ? `<span class="style-pill">Khớp Meta</span>` : ''}
              ${m.playersEliminated > 0 ? `<span class="muted" style="font-size:11px;">· Hạ ${m.playersEliminated} nhà</span>` : ''}
              ${m.teamCode ? `<button type="button" class="btn btn-dark btn-xs pl-copy-code-btn" data-code="${esc(m.teamCode)}" title="Chép mã Riot Team Planner">Mã ${esc(m.teamCode.slice(0, 10))}…</button>` : ''}
            </div>
            ${(m.activeTraits || []).length ? `<div class="pl-match-traits-row">${m.activeTraits.map((tr) => renderTraitHexPill(tr)).join('')}</div>` : ''}
            <div class="pl-match-units">
              ${(m.units || []).map((u) => {
                const fullRec = unitLookup.get(u.apiName);
                return renderCircularUnit({
                  apiName: u.apiName,
                  nameVI: fullRec?.nameVI || u.nameVI,
                  cost: fullRec?.cost || u.cost || 1,
                  iconUrl: fullRec?.iconUrl || u.iconUrl,
                  isUnlockable: Boolean(fullRec?.isUnlockable),
                  unlockVI: fullRec?.unlockVI || ''
                }, u.items || [], { stars: u.tier || 1, showName: true, showUnlock: false, lazy: false });
              }).join('')}
            </div>
          </div>
          <div class="pl-match-actions">
            ${lobbyList.length ? `<button type="button" class="btn ${isExpanded ? 'btn-gold' : 'btn-dark'} btn-xs pl-toggle-lobby-btn" data-match-id="${esc(m.id)}">${isExpanded ? 'Thu gọn 8 nhà ▴' : 'Chi tiết 8 nhà ▾'}</button>` : ''}
            ${hasSet19 ? `<button type="button" class="btn btn-dark btn-xs pl-match-builder-btn" data-match-idx="${origIdx}">Mở Team Builder</button>` : '<span class="muted" style="font-size:11px;">Trận mùa trước</span>'}
            ${m.deepLink ? `<button type="button" class="btn btn-gold btn-xs pl-match-push-btn" data-match-idx="${origIdx}">Đẩy sang App Mac</button>` : ''}
          </div>
        </article>
        ${isExpanded && lobbyList.length ? `
          <div class="pl-lobby-drawer">
            <div class="micro-label" style="margin-bottom:8px;">BẢNG XẾP HẠNG CẢ 8 NHÀ TRONG VÁN (BẤM TÊN ĐỂ SOI HỒ SƠ ĐỐI THỦ)</div>
            ${lobbyList.map((op) => `
              <div class="pl-lobby-row ${op.isMe ? 'is-me' : ''}">
                <strong style="font-family:'JetBrains Mono',monospace;color:${op.placement === 1 ? 'var(--gold)' : (op.placement <= 4 ? 'var(--emerald)' : 'var(--muted)')};">#${op.placement}</strong>
                <div style="min-width:0;">
                  <button type="button" class="pl-lobby-player-btn" data-jump-region="${esc(prof.region)}" data-jump-id="${esc(op.riotId)}">${esc(op.riotId)}${op.isMe ? ' (Đang xem)' : ''}</button>
                  <div class="muted" style="font-size:11px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">Lv.${op.level} · ${esc(op.compTitle)}</div>
                </div>
                <div class="pl-lobby-units-mini">
                  ${(op.units || []).slice(0, 9).map((pu) => {
                    const fRec = unitLookup.get(pu.apiName);
                    return renderCircularUnit({
                      apiName: pu.apiName,
                      nameVI: fRec?.nameVI || pu.nameVI,
                      cost: fRec?.cost || pu.cost || 1,
                      iconUrl: fRec?.iconUrl || pu.iconUrl
                    }, pu.items || [], { stars: pu.tier || 1, showName: false, showUnlock: false, lazy: false });
                  }).join('')}
                </div>
                <div>
                  ${(op.contestedUnitsVI || []).length ? `<span class="delta-pill trap">Tranh: ${esc(op.contestedUnitsVI.slice(0, 2).join(', '))}</span>` : `<span class="muted" style="font-size:11px;">${op.totalDamage ? `${op.totalDamage} ST` : '—'}</span>`}
                </div>
              </div>
            `).join('')}
          </div>
        ` : ''}
      </div>
    `;
  }).join('') || `<div class="moba-card"><p class="muted" style="margin:0;">Không có trận đấu nào khớp bộ lọc hiện tại.</p></div>`;

  listEl.querySelectorAll('.pl-copy-code-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      navigator.clipboard?.writeText(btn.dataset.code);
      showToast('Đã chép mã Team Planner!');
    });
  });
  listEl.querySelectorAll('.pl-toggle-lobby-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      const id = btn.dataset.matchId;
      if (state.playersView.expandedMatchIds.has(id)) state.playersView.expandedMatchIds.delete(id);
      else state.playersView.expandedMatchIds.add(id);
      renderPlayerMatchListInto(prof);
    });
  });
  listEl.querySelectorAll('.pl-lobby-player-btn').forEach((btn) => {
    btn.addEventListener('click', () => lookupPlayerAndRender(btn.dataset.jumpRegion, btn.dataset.jumpId));
  });
  listEl.querySelectorAll('.pl-match-builder-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      const m = prof.matches[Number(btn.dataset.matchIdx)];
      if (!m?.builderPayload) return;
      loadCompIntoBuilder([], [], new Map(), {
        title: `${prof.gameName}: ${m.builderPayload.t}`,
        playstyle: m.builderPayload.p || 'Fast 8',
        emblems: 0,
        slots: m.builderPayload.slots || []
      });
      showToast(`Đã nạp đội hình của ${prof.gameName} vào Bàn 4×7`);
    });
  });
  listEl.querySelectorAll('.pl-match-push-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      const m = prof.matches[Number(btn.dataset.matchIdx)];
      if (!m?.deepLink) return;
      if (m.teamCode) navigator.clipboard?.writeText(m.teamCode).catch(() => {});
      window.location.href = m.deepLink;
      showToast(`⚡ Đang đẩy đội hình trận #${m.placement} sang App Mac!`);
    });
  });
}

function renderPlayerUnitsOrCompsPanel(prof) {
  const box = document.getElementById('pl-bento-units-body');
  if (!box || !prof) return;
  const mode = state.playersView.unitViewMode || 'carry';
  if (mode === 'comps') {
    const comps = prof.topComps || [];
    box.innerHTML = comps.length
      ? comps.map((c) => `
          <div class="pl-unit-stat-row">
            <div style="min-width:0;">
              <strong style="font-size:12.5px;display:block;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(c.title)}</strong>
              <div class="muted" style="font-size:11px;">${c.games} trận (${c.pctOfRecent}%) · Top4 ${c.top4Rate}%</div>
            </div>
            <span class="delta-pill ${c.avgPlace <= 4.1 ? 'good' : 'mid'}">TB #${c.avgPlace}</span>
          </div>
        `).join('')
      : `<div class="muted" style="font-size:12px;">Chưa phát hiện bài đánh lặp lại nhiều.</div>`;
    return;
  }

  const list = (prof.carryUnits && prof.carryUnits.length ? prof.carryUnits : prof.topUnits) || [];
  box.innerHTML = list.slice(0, 5).map((u) => `
    <div class="pl-unit-stat-row">
      <div style="display:flex;align-items:center;gap:8px;min-width:0;">
        <img src="${esc(u.iconUrl)}" style="width:28px;height:28px;border-radius:999px;border:1.5px solid var(--gold);flex-shrink:0;" data-tip-unit="${esc(u.apiName)}" onerror="this.style.opacity='0.3'" alt="" />
        <div style="min-width:0;">
          <strong style="font-size:12.5px;display:block;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${esc(u.nameVI)}</strong>
          <div class="muted" style="font-size:11px;">${u.games} trận · Top4 ${u.top4Rate}%</div>
        </div>
      </div>
      <span class="delta-pill ${u.avgPlace <= 4.1 ? 'good' : 'mid'}">TB #${u.avgPlace}</span>
    </div>
  `).join('') || `<div class="muted" style="font-size:12px;">Chưa có thống kê chủ lực.</div>`;
}

function renderPlayerProfileCard(prof) {
  const container = document.getElementById('pl-profile-content');
  if (!container) return;
  if (!prof) {
    container.innerHTML = `<div class="moba-card"><p class="muted" style="margin:0;">Nhập <b>Tên Riot#TAG</b> ở thanh phía trên (ví dụ <code>Amodess#DTV</code> hoặc <code>SSC MeoM3o#3636</code>) hoặc bấm vào tab <b>BXH Thách Đấu / Cao Thủ</b> để xem chi tiết.</p></div>`;
    return;
  }

  const dist = prof.placementDist || [0, 0, 0, 0, 0, 0, 0, 0];
  const maxDist = Math.max(1, ...dist);
  const isPinnedSelf = state.playersView.pinnedSelf && norm(state.playersView.pinnedSelf.riotId) === norm(prof.riotId) && state.playersView.pinnedSelf.region === prof.region;
  const fallbackIcon = `https://ddragon.leagueoflegends.com/cdn/14.24.1/img/profileicon/28.png`;

  container.innerHTML = `
    <div class="pl-hero-banner">
      ${prof.heroSplashUrl ? `<div class="pl-hero-splash" style="background-image:url('${esc(prof.heroSplashUrl)}');"></div>` : ''}
      <div class="pl-identity">
        <div class="pl-avatar-ring">
          <img src="${esc(prof.summonerIconUrl || fallbackIcon)}" alt="${esc(prof.riotId)}" onerror="this.src='${fallbackIcon}'" />
          <span class="pl-tier-chip-abs">${esc(prof.rankShortBadge || 'UR')}</span>
        </div>
        <div>
          <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
            <h2 style="margin:0;font-size:22px;letter-spacing:-0.01em;">${esc(prof.riotId)}</h2>
            <span class="style-pill">${esc(prof.region)}</span>
            <span class="delta-pill good">${esc(prof.source)}</span>
            ${prof.otpComp ? `<span class="delta-pill mid">OTP: ${esc(prof.otpComp.title)}</span>` : ''}
          </div>
          <div class="muted" style="margin-top:5px;font-size:13px;">
            <strong style="color:var(--gold);">${esc(prof.rankLabel)}</strong>
            ${prof.localRank ? ` · Top #${Number(prof.localRank.rank).toLocaleString('vi-VN')} (${prof.localRank.topPct}%)` : ''}
            · Mùa: <b>${prof.seasonStats?.games || 0}</b> trận
          </div>
        </div>
      </div>

      <div class="pl-hero-actions">
        <button type="button" class="btn ${isPinnedSelf ? 'btn-gold' : 'btn-dark'} btn-sm" id="btn-pl-pin-self">${isPinnedSelf ? '★ Đã ghim hồ sơ' : '☆ Ghim làm của tôi'}</button>
        <button type="button" class="btn btn-gold btn-sm" id="btn-pl-open-gpi">Mở GPI Chi Tiết</button>
        <button type="button" class="btn btn-dark btn-sm" id="btn-pl-copy-link">Chép Link</button>
        <button type="button" class="btn btn-dark btn-sm" id="btn-pl-refresh">Làm Mới</button>
      </div>
    </div>

    <div class="pl-bento-3col">
      <div class="moba-card pl-bento-card">
        <div>
          <div class="micro-label">PHONG ĐỘ ${prof.recentStats?.sampleSize || 0} TRẬN GẦN NHẤT</div>
          <div class="pl-kpi-strip">
            <div class="pl-kpi-box"><div class="k-val">#${prof.recentStats?.avgPlace ?? '4.5'}</div><div class="k-lbl">Hạng TB</div></div>
            <div class="pl-kpi-box"><div class="k-val metric-good">${prof.recentStats?.top4Rate ?? 50}%</div><div class="k-lbl">Top 4%</div></div>
            <div class="pl-kpi-box"><div class="k-val gold-text">${prof.recentStats?.winRate ?? 12}%</div><div class="k-lbl">Top 1%</div></div>
            <div class="pl-kpi-box"><div class="k-val">${prof.seasonStats?.games || 0}</div><div class="k-lbl">Trận mùa</div></div>
          </div>

          <div class="micro-label" style="margin-top:12px;">CHUỖI HẠNG GẦN ĐÂY</div>
          <div class="pl-streak-strip">
            ${(prof.matches || []).slice(0, 12).map((m) => `<span class="pl-streak-pill ${m.placement === 1 ? 'p1' : (m.placement <= 4 ? 'top4' : 'bot4')}" title="${esc(m.compTitle)}">#${m.placement}</span>`).join('')}
          </div>
        </div>

        <div>
          <div class="micro-label" style="margin-top:12px;">PHÂN BỐ HẠNG #1 → #8</div>
          <div class="pl-dist-bars">
            ${dist.map((cnt, i) => {
              const pct = Math.round((cnt / maxDist) * 44);
              const cls = i === 0 ? 'top1' : (i < 4 ? 'top4' : 'bot4');
              return `<div class="pl-dist-col"><span style="font-size:10px;font-weight:700;">${cnt}</span><div class="pl-dist-fill ${cls}" style="height:${Math.max(4, pct)}px;"></div><span class="pl-dist-lbl">#${i + 1}</span></div>`;
            }).join('')}
          </div>
        </div>
      </div>

      <div class="moba-card pl-bento-card">
        <div>
          <div class="micro-label">RADAR PHONG ĐỘ GPI 5 TRỤC</div>
          <div class="pl-inline-radar-box">${renderInlinePlayerGPIRadarSVG(prof.gpi)}</div>
        </div>
        <div class="gpi-insights" style="gap:6px;">
          ${(prof.insightsVI || []).slice(0, 3).map((t) => `<div class="insight-pill" style="font-size:11.5px;padding:7px 9px;">${esc(t)}</div>`).join('')}
        </div>
      </div>

      <div class="moba-card pl-bento-card">
        <div>
          <div style="display:flex;justify-content:space-between;align-items:center;gap:6px;margin-bottom:8px;">
            <span class="micro-label" style="margin:0;">TƯỚNG GÁNH ĐỘI &amp; BÀI TỦ</span>
            <div class="pl-mini-seg" id="pl-unit-mode-seg">
              <button type="button" class="${state.playersView.unitViewMode !== 'comps' ? 'active' : ''}" data-umode="carry">Tướng Carry</button>
              <button type="button" class="${state.playersView.unitViewMode === 'comps' ? 'active' : ''}" data-umode="comps">Bài Tủ</button>
            </div>
          </div>
          <div class="stack-list" id="pl-bento-units-body" style="gap:6px;"></div>
        </div>
      </div>
    </div>

    <div class="pl-matches-toolbar">
      <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
        <div class="tier-seg-group" id="pl-match-filter-pills">
          <button type="button" class="seg-btn ${state.playersView.matchFilter === 'all' ? 'active' : ''}" data-mf="all">Tất cả</button>
          <button type="button" class="seg-btn ${state.playersView.matchFilter === 'top1' ? 'active' : ''}" data-mf="top1">Top 1</button>
          <button type="button" class="seg-btn ${state.playersView.matchFilter === 'top4' ? 'active' : ''}" data-mf="top4">Top 4</button>
          <button type="button" class="seg-btn ${state.playersView.matchFilter === 'bot4' ? 'active' : ''}" data-mf="bot4">Bot 4</button>
        </div>
        <input type="search" id="pl-match-search-box" class="moba-input" value="${esc(state.playersView.matchQuery || '')}" placeholder="Lọc theo tướng hoặc đội hình..." style="width:220px;" />
      </div>
      <span class="muted" id="pl-matches-filter-count" style="font-size:12px;"></span>
    </div>

    <div id="pl-matches-list-inner"></div>
  `;

  renderPlayerUnitsOrCompsPanel(prof);
  renderPlayerMatchListInto(prof);

  document.getElementById('pl-unit-mode-seg')?.addEventListener('click', (e) => {
    const b = e.target.closest('button[data-umode]');
    if (!b) return;
    state.playersView.unitViewMode = b.dataset.umode;
    document.querySelectorAll('#pl-unit-mode-seg button').forEach((x) => x.classList.toggle('active', x === b));
    renderPlayerUnitsOrCompsPanel(prof);
  });
  document.getElementById('pl-match-filter-pills')?.addEventListener('click', (e) => {
    const b = e.target.closest('.seg-btn[data-mf]');
    if (!b) return;
    state.playersView.matchFilter = b.dataset.mf;
    document.querySelectorAll('#pl-match-filter-pills .seg-btn').forEach((x) => x.classList.toggle('active', x === b));
    renderPlayerMatchListInto(prof);
  });
  document.getElementById('pl-match-search-box')?.addEventListener('input', (e) => {
    state.playersView.matchQuery = e.target.value;
    renderPlayerMatchListInto(prof);
  });
  document.getElementById('btn-pl-pin-self')?.addEventListener('click', () => {
    if (isPinnedSelf) {
      state.playersView.pinnedSelf = null;
      localStorage.removeItem('tftoverlay_self_riot');
      showToast('Đã bỏ ghim hồ sơ mặc định');
    } else {
      state.playersView.pinnedSelf = { region: prof.region, riotId: prof.riotId, rankShortBadge: prof.rankShortBadge };
      localStorage.setItem('tftoverlay_self_riot', JSON.stringify(state.playersView.pinnedSelf));
      showToast(`★ Đã ghim ${prof.riotId} làm hồ sơ của bạn!`);
    }
    loadRecentLookupsBar();
    renderPlayerProfileCard(prof);
  });
  document.getElementById('btn-pl-refresh')?.addEventListener('click', () => lookupPlayerAndRender(prof.region, prof.riotId, { forceRefresh: true }));
  document.getElementById('btn-pl-copy-link')?.addEventListener('click', () => {
    const shareUrl = `${window.location.origin}/#player/${encodeURIComponent(prof.region)}/${encodeURIComponent(prof.riotId)}`;
    navigator.clipboard?.writeText(shareUrl);
    showToast(`Đã chép liên kết hồ sơ ${prof.riotId}`);
  });
  document.getElementById('btn-pl-open-gpi')?.addEventListener('click', () => {
    const g = prof.gpi || {};
    switchView('gpi');
    renderGPIView({
      scores: [g.economy || 75, g.tempo || 75, g.itemization || 75, g.upgrade || 75, g.survivability || 75],
      insights: prof.insightsVI?.length ? prof.insightsVI : [`Hồ sơ ${prof.riotId} (${prof.rankLabel})`],
      standings: []
    });
  });
}

async function lookupPlayerAndRender(region, riotId, { forceRefresh = false, updateHash = true } = {}) {
  const cleanId = String(riotId || '').trim();
  const reg = String(region || state.playersView.region || 'VN2').toUpperCase();
  state.playersView.region = reg;
  const sel = document.getElementById('pl-region-select');
  const inp = document.getElementById('pl-search-input');
  const clr = document.getElementById('pl-search-clear');
  if (sel) sel.value = reg;
  if (inp && cleanId) inp.value = cleanId;
  if (clr) clr.classList.toggle('hidden', !(inp && inp.value));

  switchView('players', { updateHash: false });
  activatePlayersTab('profile');
  if (updateHash && cleanId) {
    history.replaceState(null, '', `#player/${encodeURIComponent(reg)}/${encodeURIComponent(cleanId)}`);
  }

  const content = document.getElementById('pl-profile-content');
  if (!cleanId) { renderPlayerProfileCard(null); return; }
  if (content) content.innerHTML = `<div class="moba-card"><p class="muted" style="margin:0;">Đang tải dữ liệu trực tiếp cho <b>${esc(cleanId)}</b> (${esc(reg)})...</p></div>`;

  try {
    const prof = await api(`/api/players/lookup?region=${encodeURIComponent(reg)}&riotId=${encodeURIComponent(cleanId)}${forceRefresh ? '&refresh=1' : ''}`);
    state.playersView.profile = prof;
    state.playersView.expandedMatchIds = new Set();
    renderPlayerProfileCard(prof);
    loadRecentLookupsBar();
  } catch (err) {
    if (content) {
      content.innerHTML = `<div class="moba-card"><div class="error-banner" style="margin-bottom:8px;">${esc(err.message)}</div><p class="muted" style="margin:0;">Mẹo: Hãy nhập đầy đủ <code>Tên#TAG</code> (ví dụ <code>Amodess#DTV</code> hoặc <code>SSC MeoM3o#3636</code>).</p></div>`;
    }
  }
}

function renderLeaderboardTable(lb) {
  const podiumEl = document.getElementById('lb-podium-wrap');
  const tbody = document.getElementById('lb-table-body');
  const cutEl = document.getElementById('lb-cutoffs-label');
  if (!tbody || !lb) return;
  if (cutEl) {
    const [chCut, gmCut] = lb.thresholds || [];
    cutEl.textContent = chCut ? `Mốc TĐ: ${chCut} LP · ĐCT: ${gmCut} LP · ${lb.source}` : `${lb.source}`;
  }

  const q = norm(state.playersView.lbFilter || '');
  const unitLookup = new Map((state.db.units || []).map((u) => [u.apiName, u]));
  const rows = (lb.entries || []).filter((e) => {
    if (!q) return true;
    return norm(e.riotId).includes(q) || (e.topUnits || []).some((u) => norm(u.nameVI).includes(q));
  });

  if (podiumEl) {
    const top3 = rows.slice(0, 3);
    const crownMap = { 1: '👑 Hạng #1', 2: '🥈 Hạng #2', 3: '🥉 Hạng #3' };
    podiumEl.innerHTML = !q && top3.length >= 3
      ? top3.map((e) => `
          <div class="lb-podium-card rank-${e.rankNum}" data-region="${esc(e.region)}" data-riotid="${esc(e.riotId)}">
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <span style="font-size:12px;font-weight:800;color:${e.rankNum === 1 ? 'var(--gold)' : 'var(--muted)'};">${crownMap[e.rankNum]}</span>
              <span class="delta-pill mid">${esc(e.rankLabel)}</span>
            </div>
            <div>
              <strong style="font-size:15px;">${esc(e.gameName)}</strong>
              <span class="muted" style="font-size:12px;">#${esc(e.tagLine)}</span>
            </div>
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <span class="muted" style="font-size:12px;">${e.games} trận · <b class="metric-good">${e.top4Rate}% Top 4</b></span>
              <div class="item-icons-row">
                ${(e.topUnits || []).slice(0, 3).map((u) => {
                  const fullRec = unitLookup.get(u.apiName);
                  return `<img src="${esc(fullRec?.iconUrl || u.iconUrl)}" data-tip-unit="${esc(u.apiName)}" style="width:24px;height:24px;border-radius:999px;border:1px solid var(--border-mid);" onerror="this.style.opacity='0.3'" alt=""/>`;
                }).join('')}
              </div>
            </div>
          </div>
        `).join('')
      : '';
    podiumEl.querySelectorAll('.lb-podium-card').forEach((card) => {
      card.addEventListener('click', () => lookupPlayerAndRender(card.dataset.region, card.dataset.riotid));
    });
  }

  tbody.innerHTML = rows.map((e) => `
    <tr>
      <td><strong style="color:${e.rankNum <= 3 ? 'var(--gold)' : 'var(--text)'};">#${e.rankNum}</strong></td>
      <td>
        <button type="button" class="btn-link lb-open-player" data-region="${esc(e.region)}" data-riotid="${esc(e.riotId)}" style="background:none;border:none;color:var(--text);font-weight:700;cursor:pointer;padding:0;text-align:left;">
          ${esc(e.gameName)} <span class="muted" style="font-weight:500;">#${esc(e.tagLine)}</span>
        </button>
      </td>
      <td><span class="delta-pill ${e.tier === 'CHALLENGER' ? 'mid' : 'good'}">${esc(e.rankLabel)}</span></td>
      <td>${e.games}</td>
      <td>
        <span class="metric-good" style="font-weight:700;">${e.top4Rate}%</span>
        <span class="lb-rate-track"><span class="lb-rate-fill" style="width:${Math.min(100, Math.round(e.top4Rate))}%;"></span></span>
      </td>
      <td class="gold-text">${e.winRate}%</td>
      <td>
        <div class="item-icons-row">
          ${(e.topUnits || []).length
            ? (e.topUnits || []).map((u) => {
                const fullRec = unitLookup.get(u.apiName);
                return `<img src="${esc(fullRec?.iconUrl || u.iconUrl)}" data-tip-unit="${esc(u.apiName)}" style="width:26px;height:26px;border-radius:999px;border:1px solid var(--border-mid);" onerror="this.style.opacity='0.3'" alt=""/>`;
              }).join('')
            : `<span class="muted" style="font-size:11px;">Xem chi tiết ➔</span>`}
        </div>
      </td>
      <td><button type="button" class="btn btn-dark btn-xs lb-open-player" data-region="${esc(e.region)}" data-riotid="${esc(e.riotId)}">Soi Hồ Sơ</button></td>
    </tr>
  `).join('') || `<tr><td colspan="8" class="muted">Không có người chơi nào khớp bộ lọc.</td></tr>`;

  tbody.querySelectorAll('.lb-open-player').forEach((btn) => {
    btn.addEventListener('click', () => lookupPlayerAndRender(btn.dataset.region, btn.dataset.riotid));
  });
}

async function loadRegionalLeaderboardAndRender(region = 'VN2', { forceRefresh = false } = {}) {
  state.playersView.lbRegion = region;
  document.querySelectorAll('#lb-region-pills .seg-btn').forEach((b) => b.classList.toggle('active', b.dataset.region === region));
  const tbody = document.getElementById('lb-table-body');
  if (tbody) tbody.innerHTML = `<tr><td colspan="8" class="muted">Đang tải bảng xếp hạng ${esc(region)}...</td></tr>`;
  try {
    const lb = await api(`/api/players/leaderboard?region=${encodeURIComponent(region)}&limit=60${forceRefresh ? '&refresh=1' : ''}`);
    state.playersView.leaderboard = lb;
    renderLeaderboardTable(lb);
  } catch (err) {
    if (tbody) tbody.innerHTML = `<tr><td colspan="8" class="error-banner">${esc(err.message)}</td></tr>`;
  }
}

async function runWebLobbyScout() {
  const raw = document.getElementById('lobby-multi-textarea')?.value || '';
  const region = document.getElementById('lobby-multi-region')?.value || 'VN2';
  const lines = raw.split(/\r?\n|,/).map((s) => s.trim()).filter(Boolean).slice(0, 8);
  const resBox = document.getElementById('lobby-scout-results');
  if (!lines.length) { showToast('Hãy nhập ít nhất 1 Riot ID!'); return; }
  if (resBox) resBox.innerHTML = `<div class="muted">Đang soi đồng loạt ${lines.length} nhà trong sảnh ${esc(region)}...</div>`;
  try {
    const data = await api('/api/players/lobby-scout', { method: 'POST', body: JSON.stringify({ region, players: lines }) });
    resBox.innerHTML = `<div class="lobby-scout-grid">${(data.players || []).map((p) => `
      <div class="lobby-scout-card ${p.threatLevel === 'high' ? 'threat-high' : ''}">
        <div style="display:flex;justify-content:space-between;align-items:center;gap:6px;">
          <button type="button" class="lb-scout-open" data-region="${esc(data.region)}" data-riotid="${esc(p.riotId)}" style="background:none;border:none;color:var(--text);font-weight:700;cursor:pointer;padding:0;font-size:13.5px;">${esc(p.riotId)}</button>
          <span class="delta-pill ${p.threatLevel === 'high' ? 'trap' : 'good'}">${esc(p.rankShortBadge)}</span>
        </div>
        <div class="muted" style="font-size:12px;">${esc(p.rankLabel)}${p.avgPlace ? ` · TB #${p.avgPlace} · Top4 ${p.top4Rate}%` : ''}</div>
        ${p.otpCompTitle ? `<div class="delta-pill mid" style="width:fit-content;">⚠ Hay spam: ${esc(p.otpCompTitle)}</div>` : ''}
        <div class="item-icons-row">
          ${(p.topUnits || []).map((u) => `<img src="${esc(u.iconUrl)}" data-tip-unit="${esc(u.apiName)}" style="width:24px;height:24px;border-radius:999px;" onerror="this.style.opacity='0.3'" alt=""/>`).join('')}
        </div>
      </div>
    `).join('')}</div>`;
    resBox.querySelectorAll('.lb-scout-open').forEach((btn) => {
      btn.addEventListener('click', () => lookupPlayerAndRender(btn.dataset.region, btn.dataset.riotid));
    });
  } catch (err) {
    if (resBox) resBox.innerHTML = `<div class="error-banner">${esc(err.message)}</div>`;
  }
}

document.getElementById('pl-search-input')?.addEventListener('input', (e) => {
  document.getElementById('pl-search-clear')?.classList.toggle('hidden', !e.target.value);
});
document.getElementById('pl-search-clear')?.addEventListener('click', () => {
  const inp = document.getElementById('pl-search-input');
  if (inp) { inp.value = ''; inp.focus(); }
  document.getElementById('pl-search-clear')?.classList.add('hidden');
});
document.getElementById('player-lookup-form')?.addEventListener('submit', (e) => {
  e.preventDefault();
  const region = document.getElementById('pl-region-select')?.value || 'VN2';
  const riotId = document.getElementById('pl-search-input')?.value || '';
  lookupPlayerAndRender(region, riotId);
});
document.getElementById('pl-subtabs')?.addEventListener('click', (e) => {
  const tabBtn = e.target.closest('.u-tab');
  if (tabBtn?.dataset.pltab) activatePlayersTab(tabBtn.dataset.pltab);
});
document.getElementById('lb-region-pills')?.addEventListener('click', (e) => {
  const b = e.target.closest('.seg-btn');
  if (b?.dataset.region) loadRegionalLeaderboardAndRender(b.dataset.region);
});
document.getElementById('lb-filter-input')?.addEventListener('input', (e) => {
  state.playersView.lbFilter = e.target.value;
  if (state.playersView.leaderboard) renderLeaderboardTable(state.playersView.leaderboard);
});
document.getElementById('btn-lb-refresh')?.addEventListener('click', () => loadRegionalLeaderboardAndRender(state.playersView.lbRegion, { forceRefresh: true }));
document.getElementById('btn-run-lobby-scout')?.addEventListener('click', runWebLobbyScout);
document.getElementById('btn-fill-sample-lobby')?.addEventListener('click', () => {
  const ta = document.getElementById('lobby-multi-textarea');
  if (ta) ta.value = 'Amodess#DTV\nSSC MeoM3o#3636\nBà Bướm#2008\nIS GIN#NPH';
});

// HASH NAVIGATION RESOLVER
function applyHashRoute() {
  const hash = window.location.hash || '';
  if (hash.startsWith('#player/')) {
    const parts = hash.slice(8).split('/');
    const reg = decodeURIComponent(parts[0] || 'VN2');
    const rid = decodeURIComponent(parts.slice(1).join('/') || '');
    if (rid) lookupPlayerAndRender(reg, rid, { updateHash: false });
    else { switchView('players', { updateHash: false }); activatePlayersTab('leaderboard'); }
    return;
  }
  if (hash.startsWith('#leaderboard/')) {
    const reg = decodeURIComponent(hash.slice(13) || 'VN2').toUpperCase();
    switchView('players', { updateHash: false });
    activatePlayersTab('leaderboard');
    loadRegionalLeaderboardAndRender(reg);
    return;
  }
  if (hash === '#players') {
    switchView('players', { updateHash: false });
    if (state.playersView.pinnedSelf?.riotId && !state.playersView.profile) {
      lookupPlayerAndRender(state.playersView.pinnedSelf.region, state.playersView.pinnedSelf.riotId, { updateHash: false });
    } else if (!state.playersView.profile) {
      renderPlayerProfileCard(null);
      activatePlayersTab('leaderboard');
    }
    return;
  }
  if (hash.startsWith('#comp/')) {
    const id = decodeURIComponent(hash.slice(6));
    if (id && state.db.comps.length) openCompGuide(id, { updateHash: false });
    return;
  }
  if (hash.startsWith('#builder/')) {
    const payloadStr = hash.slice(9);
    try {
      const compact = JSON.parse(decodeURIComponent(escape(atob(payloadStr))));
      const slots = (compact.u || []).map((arr) => ({
        row: arr[0], col: arr[1], apiName: arr[2], star: arr[3] || 1, isCore: Boolean(arr[4]), items: arr[5] || []
      }));
      loadCompIntoBuilder([], [], new Map(), { title: compact.t || 'Đội Hình Chia Sẻ', playstyle: compact.p || 'Fast 8', emblems: compact.e || 0, slots });
      return;
    } catch { /* ignore invalid share hash */ }
  }
  if (hash.startsWith('#gpi/')) {
    const gpiId = decodeURIComponent(hash.slice(5));
    switchView('gpi', { updateHash: false });
    if (gpiId) {
      api(`/api/v1/client/gpi-reports/${encodeURIComponent(gpiId)}`)
        .then((payload) => {
          const avgGpi = payload.profile?.avgGPI || payload.report?.gpi || {};
          const rep = payload.report || null;
          const insights = [...(rep?.coachInsightsVI || [])];
          if (payload.profile?.primaryLeakVI) insights.unshift(payload.profile.primaryLeakVI);
          if (payload.profile?.topPlaybookTitle) insights.unshift(`👑 Bài tủ ổn định nhất: ${payload.profile.topPlaybookTitle} (Hạng TB #${Number(payload.profile.avgPlacement || 4).toFixed(2)})`);
          renderGPIView({
            scores: [avgGpi.economy || 75, avgGpi.tempo || 75, avgGpi.itemization || 75, avgGpi.upgrade || 75, avgGpi.survivability || 75],
            insights: insights.length ? insights : ['Đã đồng bộ dữ liệu GPI từ TFTOverlay macOS.'],
            standings: rep?.lobbyStandings || [],
            headerLabel: `Đồng bộ macOS · ${payload.playerName || 'Tactician'}`
          });
        })
        .catch(() => showToast('Không tải được báo cáo GPI từ Cloud'));
    }
    return;
  }
  const cleanView = hash.replace(/^#/, '');
  if (cleanView && VIEW_LABELS[cleanView] && cleanView !== 'comp-guide') {
    switchView(cleanView, { updateHash: false });
  }
}
window.addEventListener('hashchange', applyHashRoute);

// BOOTSTRAP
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
    document.getElementById('header-set-pill').textContent = setNum;
    document.getElementById('hero-kpi-comps').textContent = String(full.counts.comps || 63);
    document.getElementById('hero-kpi-units').textContent = String(full.counts.units || 94);
    const curatedCount = full.counts.curatedPlaybooks || (full.curatedPlaybooks || []).length || 7;
    document.getElementById('tab-count-curated').textContent = String(curatedCount);
    document.getElementById('intro-curated-count').textContent = String(curatedCount);
    const matchStr = full.totalMatchesAnalyzed ? `${(full.totalMatchesAnalyzed / 1_000_000).toFixed(2)}M+` : '1.56M+';
    document.getElementById('hero-kpi-matches').textContent = matchStr;
    document.getElementById('header-meta-stats').textContent = `Patch 19.1b · ${matchStr} trận · ${curatedCount} giáo án · SQLite`;

    populateTraitFilterSelect();
    renderItemsFilterPopover();
    renderCompsList();
    renderOpenersView();
    renderBuilderView();
    renderFlexView();
    solveMultiTraitBoards();
    renderOrnnAugView();
    renderGPIView();
    renderUnitsTable();
    renderUnitBISTab();
    renderItemsComponentBar();
    renderItemsTable();
    renderItemsMatrix10x10();
    renderAugmentsGrid();
    renderDbArtifactsGrid();
    renderCashoutsAndEncounters();
  } catch { /* ignore */ }
}

async function bootstrap() {
  await Promise.all([loadPlans(), loadReleaseAndMeta(), loadRecentLookupsBar()]);
  try { state.user = (await api('/api/auth/me')).user; } catch { state.user = null; }
  await refreshSessionUI();
  await syncMyComps();
  applyHashRoute();
}

bootstrap();
