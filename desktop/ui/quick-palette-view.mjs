import { createMetaIndex, createQuickSearchIndex, searchQuickPalette } from './vendor/tft-domain/index.mjs';
import { formatErr, invokeCmd, listenEvent } from './ipc-bridge.mjs';

const inputEl = document.getElementById('palette-input');
const resultsEl = document.getElementById('palette-results');
const closeBtn = document.getElementById('btn-close-palette');

let searchIndex = null;
let currentResults = [];
let activeIdx = 0;

async function init() {
  const bundleCache = await invokeCmd('get_bootstrap_bundle');
  const metaIndex = createMetaIndex({
    snapshot: bundleCache.snapshot,
    curatedPlaybooks: bundleCache.curatedPlaybooks,
    academySeed: bundleCache.academy,
    extras: bundleCache.extras
  });
  searchIndex = createQuickSearchIndex(metaIndex, bundleCache.extras);
  renderResults('');

  inputEl.addEventListener('input', () => {
    activeIdx = 0;
    renderResults(inputEl.value);
  });

  inputEl.addEventListener('keydown', async (ev) => {
    if (ev.key === 'Escape') {
      ev.preventDefault();
      await dismiss();
    } else if (ev.key === 'ArrowDown') {
      ev.preventDefault();
      if (currentResults.length) activeIdx = (activeIdx + 1) % currentResults.length;
      highlightActive();
    } else if (ev.key === 'ArrowUp') {
      ev.preventDefault();
      if (currentResults.length) activeIdx = (activeIdx - 1 + currentResults.length) % currentResults.length;
      highlightActive();
    } else if (ev.key === 'Enter' && currentResults[activeIdx]) {
      ev.preventDefault();
      await selectEntry(currentResults[activeIdx]);
    }
  });

  closeBtn.addEventListener('click', () => dismiss());

  resultsEl.addEventListener('click', async (ev) => {
    const row = ev.target.closest('[data-idx]');
    if (!row) return;
    const entry = currentResults[Number(row.dataset.idx)];
    if (entry) await selectEntry(entry);
  });

  listenEvent('quick-palette-opened', () => {
    inputEl.value = '';
    activeIdx = 0;
    renderResults('');
    setTimeout(() => inputEl.focus(), 20);
  });
}

function renderResults(query) {
  currentResults = searchQuickPalette(searchIndex, query, { limit: 12 });
  resultsEl.innerHTML = currentResults
    .map(
      (item, idx) => `<div class="card ${idx === activeIdx ? 'active-row' : ''}" data-idx="${idx}" role="button" style="display:flex;justify-content:space-between;align-items:center;border-color:${idx === activeIdx ? 'var(--gold)' : 'rgba(255,255,255,0.08)'}">
        <div>
          <span class="badge">${escapeHtml(item.badge || item.category)}</span>
          <strong style="margin-left:6px;">${escapeHtml(item.title)}</strong>
          <div style="font-size:10px;color:var(--muted);margin-top:2px;">${escapeHtml(item.subtitle || '')}</div>
        </div>
        ${item.teamCode ? '<span class="badge tier-a">Ghim & Copy</span>' : '<span class="badge">Chọn</span>'}
      </div>`
    )
    .join('') || '<div class="card" style="color:var(--muted);">Không tìm thấy kết quả phù hợp.</div>';
}

function highlightActive() {
  for (const el of resultsEl.querySelectorAll('[data-idx]')) {
    const isSel = Number(el.dataset.idx) === activeIdx;
    el.style.borderColor = isSel ? 'var(--gold)' : 'rgba(255,255,255,0.08)';
  }
}

async function selectEntry(entry) {
  if (entry.compIdToPin || entry.teamCode) {
    await invokeCmd('set_pinned_comp', {
      compId: entry.compIdToPin || null,
      teamCode: entry.teamCode || null
    });
  }
  await dismiss();
}

async function dismiss() {
  await invokeCmd('dismiss_quick_palette');
}

function escapeHtml(str) {
  return String(str || '').replace(/[&<>"']/g, (m) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[m]);
}

init().catch((err) => {
  resultsEl.innerHTML = `<div class="warning-banner">${escapeHtml(formatErr(err))}</div>`;
});
