const UTF8_ENC = new TextEncoder();
const UTF8_DEC = new TextDecoder();
const MAX_PAYLOAD_CHARS = 16_384;

export const PLAYSTYLE_LABELS = {
  fast9: 'Fast 9 / 10',
  fast8: 'Fast 8 Chuẩn',
  reroll6: 'Reroll Cấp 6',
  reroll7: 'Reroll Cấp 7',
  flex: 'Linh Hoạt (Flex)'
};

function fnv1aHex(str) {
  let h = 0x811c9dc5;
  for (let i = 0; i < str.length; i += 1) {
    h ^= str.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h.toString(16);
}

export function mapPlaystyle(raw) {
  const low = String(raw || '').toLowerCase();
  if (low.includes('fast 9') || low.includes('9')) return PLAYSTYLE_LABELS.fast9;
  if (low.includes('reroll') && low.includes('7')) return PLAYSTYLE_LABELS.reroll7;
  if (low.includes('reroll')) return PLAYSTYLE_LABELS.reroll6;
  if (low.includes('flex') || low.includes('linh')) return PLAYSTYLE_LABELS.flex;
  return PLAYSTYLE_LABELS.fast8;
}

export function encodeBase64UrlUtf8(obj) {
  const bytes = UTF8_ENC.encode(JSON.stringify(obj));
  let bin = '';
  for (let i = 0; i < bytes.length; i += 1) bin += String.fromCharCode(bytes[i]);
  return btoa(bin).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
}

export function decodeBase64Flexible(raw) {
  const trimmed = String(raw || '').trim();
  if (!trimmed || trimmed.length > MAX_PAYLOAD_CHARS) return null;
  try {
    let b64 = trimmed.replaceAll('-', '+').replaceAll('_', '/');
    const rem = b64.length % 4;
    if (rem > 0) b64 += '='.repeat(4 - rem);
    const bin = atob(b64);
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i += 1) bytes[i] = bin.charCodeAt(i);
    const parsed = JSON.parse(UTF8_DEC.decode(bytes));
    return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : null;
  } catch {
    return null;
  }
}

const cleanItems = (arr) => (Array.isArray(arr) ? arr : [])
  .filter((x) => typeof x === 'string' && x.trim().length > 0)
  .slice(0, 3)
  .map((x) => x.trim().slice(0, 64));

function clampSlot(s) {
  if (Array.isArray(s)) {
    const row = Math.trunc(Number(s[0]) || 0);
    const col = Math.trunc(Number(s[1]) || 0);
    const star = Math.trunc(Number(s[3]) || 1);
    return {
      row: Math.max(0, Math.min(3, row)),
      col: Math.max(0, Math.min(6, col)),
      apiName: typeof s[2] === 'string' ? s[2].trim().slice(0, 80) : '',
      star: Math.max(1, Math.min(3, star)),
      isCore: Boolean(s[4]),
      items: cleanItems(s[5])
    };
  }
  if (!s || typeof s !== 'object') return { row: 0, col: 0, apiName: '', star: 1, isCore: false, items: [] };
  const row = Math.trunc(Number(s.row) || 0);
  const col = Math.trunc(Number(s.col) || 0);
  const star = Math.trunc(Number(s.star) || 1);
  return {
    row: Math.max(0, Math.min(3, row)),
    col: Math.max(0, Math.min(6, col)),
    apiName: typeof s.apiName === 'string' ? s.apiName.trim().slice(0, 80) : '',
    star: Math.max(1, Math.min(3, star)),
    isCore: Boolean(s.isCore),
    items: cleanItems(s.items)
  };
}

function makeStep(targetLevel, title, stageHint, levelAction, rollAction, rollTone, rawSlots, notes) {
  const uniqueApis = [...new Set(rawSlots.map((s) => s.apiName).filter(Boolean))];
  const positions = rawSlots.map((s) => ({ unitApi: s.apiName, row: s.row, col: s.col }));
  const itemHolders = rawSlots
    .filter((s) => s.items.length > 0)
    .map((s) => ({ holderApi: s.apiName, forCarryNameVI: null, itemsVI: s.items.slice(0, 3) }));
  return {
    targetLevel, title, stageHint, levelAction, rollAction, rollTone,
    unitApis: uniqueApis, positions, itemHolders,
    altOpeners: [], benchHoldApis: [], transitionOutApis: [], transitionInApis: [],
    checklist: notes ? [notes] : ['Đồng bộ trực tiếp từ Web Team Builder.']
  };
}

function buildPlaybookFromWire(wire, snapshot) {
  const byApi = new Map((snapshot?.units || []).map((u) => [u.apiName, u]));
  const rawTitle = typeof (wire.t ?? wire.title) === 'string' ? (wire.t ?? wire.title).trim() : '';
  const title = rawTitle ? rawTitle.slice(0, 80) : 'Đội Hình Từ Web';
  const playstyle = mapPlaystyle(wire.p ?? wire.playstyle);
  const notes = typeof (wire.n ?? wire.notes) === 'string' ? (wire.n ?? wire.notes).trim().slice(0, 500) : '';
  const rawList = Array.isArray(wire.slots) && wire.slots.length ? wire.slots : (Array.isArray(wire.u) ? wire.u : []);
  const finalSlots = rawList.slice(0, 14).map(clampSlot).filter((s) => s.apiName.length > 0);
  const earlyRaw = Array.isArray(wire.stages?.early) ? wire.stages.early.slice(0, 14).map(clampSlot).filter((s) => s.apiName) : [];
  const midRaw = Array.isArray(wire.stages?.mid) ? wire.stages.mid.slice(0, 14).map(clampSlot).filter((s) => s.apiName) : [];
  if (!finalSlots.length && !earlyRaw.length && !midRaw.length) return null;

  const stages = [];
  if (earlyRaw.length) stages.push(makeStep(Math.max(4, Math.min(6, earlyRaw.length)), 'Đầu trận', '2-1 → 2-6', 'Lên Cấp 4–5 giữ máu', 'Tích 50v lợi tức', 'hold', earlyRaw, notes));
  if (midRaw.length) {
    const isReroll6 = playstyle === PLAYSTYLE_LABELS.reroll6;
    stages.push(makeStep(Math.max(6, Math.min(8, midRaw.length)), 'Giữa trận', '3-2 → 3-7', 'Đẩy Cấp 6–7 ổn định khung', isReroll6 ? 'Slow-roll 50v' : 'Giữ vốn lên Cấp 8', isReroll6 ? 'slow' : 'hold', midRaw, notes));
  }
  const finalLevel = Math.max(7, Math.min(10, finalSlots.length));
  stages.push(makeStep(finalLevel, `Cấp ${finalLevel}`, '4-2+', `Hoàn thiện khung Cấp ${finalLevel}`, 'Xả vàng roll 2★ chủ lực', 'allin', finalSlots, notes));

  let carries = finalSlots.filter((s) => s.isCore || s.items.length > 0).slice(0, 3).map((s) => ({
    unitApi: s.apiName, unitNameVI: byApi.get(s.apiName)?.nameVI || s.apiName, itemsVI: s.items.slice(0, 3)
  }));
  if (!carries.length) {
    carries = finalSlots.map((s) => byApi.get(s.apiName)).filter(Boolean)
      .sort((a, b) => b.cost - a.cost).slice(0, 2)
      .map((u) => ({ unitApi: u.apiName, unitNameVI: u.nameVI, itemsVI: (u.bestItemsVI || []).slice(0, 3) }));
  }

  const cleanId = typeof wire.id === 'string' ? wire.id.trim().replace(/[^A-Za-z0-9_-]/g, '').slice(0, 64) : '';
  return {
    id: cleanId || `web_${fnv1aHex(title)}`,
    title, authorTag: 'Đồng bộ từ Web', tier: 'S', playstyle, carries,
    carryItemsSummary: carries.map((c) => `${c.unitNameVI}: ${c.itemsVI.join(', ')}`).join(' • '),
    generalNote: notes || 'Đồng bộ 1-chạm từ Web TFTOverlay.',
    stages, commitWhen: [], avoidWhen: [], unlockSecrets: [], positioningTips: [], pivotRoutes: []
  };
}

export function parseDeepLink(rawUrl, snapshot) {
  let url;
  try { url = new URL(String(rawUrl || '')); } catch { return null; }
  if (url.protocol.toLowerCase() !== 'tftoverlay:') return null;
  const host = url.hostname.toLowerCase();
  const pathSeg = url.pathname.replace(/^\/+/, '').split('/')[0]?.toLowerCase() || '';
  if (host && pathSeg) return null;
  const action = host || pathSeg;
  const param = (name) => {
    for (const [k, v] of url.searchParams.entries()) if (k.toLowerCase() === name) return v;
    return null;
  };
  if (action === 'pin') {
    const id = String(param('comp') || '').trim().slice(0, 80);
    return id ? { type: 'pinComp', id } : null;
  }
  if (action === 'code') {
    const code = String(param('code') || '').trim().slice(0, 80);
    if (!code) return null;
    const title = String(param('title') || '').trim().slice(0, 80) || 'Đội Hình Từ Web';
    return { type: 'importTeamCode', title, code, playstyle: mapPlaystyle(param('style')) };
  }
  if (action === 'import') {
    const wire = decodeBase64Flexible(param('payload'));
    const pb = wire ? buildPlaybookFromWire(wire, snapshot) : null;
    return pb ? { type: 'importPlaybook', playbook: pb } : null;
  }
  return null;
}

export function encodePlaybookUrl(playbook) {
  const finalStep = playbook?.stages?.[playbook.stages.length - 1];
  if (!finalStep) return null;
  const holderMap = new Map((finalStep.itemHolders || []).map((h) => [h.holderApi, h.itemsVI || []]));
  const carryMap = new Map((playbook.carries || []).map((c) => [c.unitApi, c.itemsVI || []]));
  const positions = finalStep.positions?.length
    ? finalStep.positions
    : (finalStep.unitApis || []).map((api, idx) => ({ unitApi: api, row: idx < 4 ? 0 : 3, col: idx % 7 }));
  const u = positions.map((p) => [p.row, p.col, p.unitApi, 2, carryMap.has(p.unitApi) ? 1 : 0, holderMap.get(p.unitApi) || carryMap.get(p.unitApi) || []]);
  if (!u.length) return null;
  const b64 = encodeBase64UrlUtf8({ id: playbook.id, t: playbook.title, p: playbook.playstyle, n: playbook.generalNote || '', u });
  return `tftoverlay://import?payload=${encodeURIComponent(b64)}`;
}
