import { createMetaIndex, parseObservations } from './vendor/tft-domain/index.mjs';
import { formatErr, invokeCmd } from './ipc-bridge.mjs';

const SCENARIOS = [
  { id: 0, title: '1. Vòng 2-1: Chọn 3 Lõi', stage: '2-1', hp: 100, lv: 4, gold: 10, augments: ['Rich Get Richer', 'Component Buffet', 'Pandora Items'], shop: ['Lillia', 'Neeko', 'Gragas', 'Jhin', 'Zac'] },
  { id: 1, title: '2. Vòng 4-1: 52 Máu', stage: '4-1', hp: 52, lv: 8, gold: 54, augments: [], shop: ['Leona', 'Galio', 'Ahri', 'Thresh', 'Vayne'] },
  { id: 2, title: '3. Vòng 4-5: 74 Máu', stage: '4-5', hp: 74, lv: 9, gold: 42, augments: [], shop: ['Bard', 'Ekko', 'Mel', 'Leona', 'Mundo'] },
  { id: 3, title: '4. Vòng 5-1: Cấp 10', stage: '5-1', hp: 18, lv: 10, gold: 36, augments: [], shop: ['Smeech', 'Sona', 'Rakan', 'Rell', 'Viego'] }
];

let activeIdx = 0;
let metaIndex = null;
let lastScan = null;
let lastParsed = null;

const bodyEl = document.getElementById('sim-body');
const titleEl = document.getElementById('sim-title');

async function init() {
  const bundle = await invokeCmd('get_bootstrap_bundle');
  metaIndex = createMetaIndex({
    snapshot: bundle.snapshot,
    curatedPlaybooks: bundle.curatedPlaybooks,
    academySeed: bundle.academy,
    extras: bundle.extras
  });

  for (const btn of document.querySelectorAll('[data-sc]')) {
    btn.addEventListener('click', () => {
      activeIdx = Number(btn.dataset.sc);
      lastScan = null;
      lastParsed = null;
      render();
    });
  }
  document.getElementById('btn-run-ocr').addEventListener('click', runOcr);
  render();
}

async function runOcr() {
  const btn = document.getElementById('btn-run-ocr');
  btn.disabled = true;
  btn.textContent = 'Đang chạy ONNX...';
  try {
    lastScan = await invokeCmd('run_demo_scenario_ocr', { scenarioIndex: activeIdx });
    lastParsed = parseObservations(metaIndex, lastScan.observations || [], lastScan.sourceName);
  } catch (err) {
    lastScan = { error: String(err) };
  } finally {
    btn.disabled = false;
    btn.textContent = 'Chạy Quét ONNX OCR';
    render();
  }
}

function render() {
  const sc = SCENARIOS[activeIdx];
  titleEl.textContent = sc.title;
  const augHtml = sc.augments.length
    ? `<div style="display:grid;grid-template-columns:repeat(3,1fr);gap:10px;margin:12px 0;">${sc.augments.map((a) => `<div class="card" style="text-align:center;border-color:var(--gold);padding:16px;"><b>${esc(a)}</b></div>`).join('')}</div>`
    : '';
  const shopHtml = `<div style="display:grid;grid-template-columns:repeat(5,1fr);gap:8px;margin-top:8px;">${sc.shop.map((u) => `<div class="card" style="text-align:center;"><b>${esc(u)}</b></div>`).join('')}</div>`;
  const resultHtml = lastScan
    ? `<div class="card"><b>Kết quả ONNX RapidOCR (${Number(lastScan.elapsedMs || 0)}ms • ${esc(lastScan.scanTier || 'err')})</b>
        <pre style="white-space:pre-wrap;color:var(--muted);margin-top:6px;">${esc(JSON.stringify(lastScan.error ? lastScan : { stage: lastParsed?.stage?.label, level: lastParsed?.level, gold: lastParsed?.gold, hp: lastParsed?.playerHP, shopUnits: (lastParsed?.shopUnits || []).map((u) => u.nameVI || u.apiName), rawTexts: (lastScan.observations || []).map((o) => o.text) }, null, 2))}</pre></div>`
    : '<div class="card" style="color:var(--muted);">Nhấn "Chạy Quét ONNX OCR" để dựng khung hình 1080p GDI thật và chạy PP-OCRv4 + Latin Rec qua ONNX Runtime.</div>';

  bodyEl.innerHTML = `
    <div class="card" style="display:flex;justify-content:space-between;">
      <span>Stage <b>${esc(sc.stage)}</b></span><span>HP <b>${sc.hp}</b></span><span>Lv <b>${sc.lv}</b></span><span>Gold <b>${sc.gold}</b></span>
    </div>
    ${augHtml}
    ${shopHtml}
    ${resultHtml}`;
}

const esc = (s) => String(s || '').replace(/[&<>"']/g, (m) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[m]);
init().catch((err) => { bodyEl.innerHTML = `<div class="warning-banner">${esc(formatErr(err))}</div>`; });
