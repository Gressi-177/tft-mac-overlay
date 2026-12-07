import { getFullMetaDatabase } from './metaService.mjs';

export const REGION_CONFIGS = {
  VN2: { region: 'VN2', platform: 'vn2', accountHost: 'asia', matchHost: 'sea', trackerSlug: 'vn', defaultTag: 'VN2', labelVI: 'Việt Nam (VN2)' },
  KR: { region: 'KR', platform: 'kr', accountHost: 'asia', matchHost: 'asia', trackerSlug: 'kr', defaultTag: 'KR1', labelVI: 'Hàn Quốc (KR)' },
  TW2: { region: 'TW2', platform: 'tw2', accountHost: 'asia', matchHost: 'sea', trackerSlug: 'tw', defaultTag: 'TW2', labelVI: 'Đài Loan (TW2)' },
  SG2: { region: 'SG2', platform: 'sg2', accountHost: 'asia', matchHost: 'sea', trackerSlug: 'sg', defaultTag: 'SG2', labelVI: 'Đông Nam Á (SG2)' },
  NA1: { region: 'NA1', platform: 'na1', accountHost: 'americas', matchHost: 'americas', trackerSlug: 'na', defaultTag: 'NA1', labelVI: 'Bắc Mỹ (NA1)' },
  EUW1: { region: 'EUW1', platform: 'euw1', accountHost: 'europe', matchHost: 'europe', trackerSlug: 'euw', defaultTag: 'EUW', labelVI: 'Tây Âu (EUW1)' },
  JP1: { region: 'JP1', platform: 'jp1', accountHost: 'asia', matchHost: 'asia', trackerSlug: 'jp', defaultTag: 'JP1', labelVI: 'Nhật Bản (JP1)' },
  OC1: { region: 'OC1', platform: 'oc1', accountHost: 'americas', matchHost: 'sea', trackerSlug: 'oce', defaultTag: 'OCE', labelVI: 'Châu Đại Dương (OC1)' }
};

const REGION_ALIASES = {
  VN: 'VN2', VN2: 'VN2',
  KR: 'KR',
  TW: 'TW2', TW2: 'TW2',
  SG: 'SG2', SG2: 'SG2', TH2: 'SG2', PH2: 'SG2', SEA: 'VN2',
  NA: 'NA1', NA1: 'NA1',
  EUW: 'EUW1', EUW1: 'EUW1',
  JP: 'JP1', JP1: 'JP1',
  OCE: 'OC1', OC1: 'OC1'
};

const PLAYER_CACHE_TTL_MS = 10 * 60 * 1000;
const LEADERBOARD_CACHE_TTL_MS = 30 * 60 * 1000;
const PROFILE_SCHEMA_VER = 4;
const RIOT_CONFIG_KEY = 'riot_api_config';
const RIOT_TXT_KEY = 'riot_txt_token';

const RANK_TIER_ORDER = {
  UNRANKED: 0,
  IRON: 1,
  BRONZE: 2,
  SILVER: 3,
  GOLD: 4,
  PLATINUM: 5,
  EMERALD: 6,
  DIAMOND: 7,
  MASTER: 8,
  GRANDMASTER: 9,
  CHALLENGER: 10
};

function rankEmblemUrl(tier) {
  const t = String(tier || '').toLowerCase().trim();
  const valid = ['iron', 'bronze', 'silver', 'gold', 'platinum', 'emerald', 'diamond', 'master', 'grandmaster', 'challenger'];
  if (!valid.includes(t)) return null;
  return `https://cdn.metatft.com/file/metatft/ranks/${t}.png`;
}

function rankMiniCrestUrl(tier) {
  const t = String(tier || '').toLowerCase().trim();
  const valid = ['iron', 'bronze', 'silver', 'gold', 'platinum', 'emerald', 'diamond', 'master', 'grandmaster', 'challenger'];
  if (!valid.includes(t)) return null;
  return `https://raw.communitydragon.org/latest/plugins/rcp-fe-lol-static-assets/global/default/images/ranked-mini-crests/${t}.svg`;
}

function formatSetLabelVI(setCode) {
  const n = Number(setCode || 0);
  if (!n) return 'Mùa cũ';
  if (n % 10 === 5) return `Mùa ${Math.floor(n / 10)}.5`;
  return `Mùa ${Math.round(n / 10)}`;
}

function gpiGradeForScore(score) {
  const s = Number(score || 0);
  if (s >= 90) return 'S+';
  if (s >= 82) return 'S';
  if (s >= 73) return 'A';
  if (s >= 62) return 'B';
  return 'C';
}

export const FEATURED_SET19_PLAYERS = [
  { region: 'VN2', gameName: 'SSC Inusaki', tagLine: 'giang', riotId: 'SSC Inusaki#giang', tier: 'GRANDMASTER', lp: 478, rankShortBadge: 'ĐCT 478' },
  { region: 'VN2', gameName: 'toi se tro lai', tagLine: '2311', riotId: 'toi se tro lai#2311', tier: 'GRANDMASTER', lp: 328, rankShortBadge: 'ĐCT 328' },
  { region: 'VN2', gameName: 'IS GIN', tagLine: 'NPH', riotId: 'IS GIN#NPH', tier: 'GRANDMASTER', lp: 291, rankShortBadge: 'ĐCT 291' },
  { region: 'VN2', gameName: 'SSC MeoM3o', tagLine: '3636', riotId: 'SSC MeoM3o#3636', tier: 'GRANDMASTER', lp: 98, rankShortBadge: 'ĐCT 98' },
  { region: 'VN2', gameName: 'Sống Về Đêm', tagLine: '1206', riotId: 'Sống Về Đêm#1206', tier: 'MASTER', lp: 242, rankShortBadge: 'CT 242' }
];

const QUEUE_LABELS_VI = {
  1100: 'Xếp Hạng',
  1160: 'Cặp Đôi',
  1090: 'Đấu Thường',
  1130: 'Xúc Xắc',
  1150: 'Đấu Đôi'
};

function summonerProfileIconUrl(iconId) {
  const id = Number(iconId) > 0 ? Number(iconId) : 28;
  return `https://raw.communitydragon.org/latest/plugins/rcp-be-lol-game-data/global/default/v1/profile-icons/${id}.jpg`;
}

function championSplashUrl(apiName, width = 960) {
  const low = String(apiName || 'da_19_ahri').toLowerCase();
  return `https://cdn.metatft.com/cdn-cgi/image/width=${width},format=webp,quality=82/https://cdn.metatft.com/file/metatft/championsplashes/${low}.png`;
}

export function resolveRegionConfig(rawRegion) {
  const key = REGION_ALIASES[String(rawRegion || 'VN2').trim().toUpperCase()] || 'VN2';
  return REGION_CONFIGS[key];
}

function normStr(str) {
  return String(str || '')
    .replaceAll('đ', 'd')
    .replaceAll('Đ', 'd')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .trim();
}

export function parseRiotIdInput(rawInput, defaultTag = 'VN2') {
  const cleaned = String(rawInput || '').trim().replace(/\s+/g, ' ');
  if (!cleaned) return { gameName: '', tagLine: '', explicitTag: false };
  const hashIdx = cleaned.lastIndexOf('#');
  if (hashIdx > 0 && hashIdx < cleaned.length - 1) {
    return {
      gameName: cleaned.slice(0, hashIdx).trim(),
      tagLine: cleaned.slice(hashIdx + 1).trim(),
      explicitTag: true
    };
  }
  return {
    gameName: cleaned.replace(/#$/, '').trim(),
    tagLine: defaultTag,
    explicitTag: false
  };
}

function buildCacheKey(region, gameName, tagLine) {
  return `${region}:${normStr(gameName)}#${normStr(tagLine)}`;
}

function formatRankBadge(tier, rankDiv, lp) {
  const t = String(tier || '').toUpperCase().trim();
  if (!t || t === 'UNRANKED') return { label: 'Chưa xếp hạng', shortBadge: 'UR' };
  const tierVI = {
    CHALLENGER: 'Thách Đấu',
    GRANDMASTER: 'Đại Cao Thủ',
    MASTER: 'Cao Thủ',
    DIAMOND: 'Kim Cương',
    EMERALD: 'Lục Bảo',
    PLATINUM: 'Bạch Kim',
    GOLD: 'Vàng',
    SILVER: 'Bạc',
    BRONZE: 'Đồng',
    IRON: 'Sắt'
  };
  const shortMap = {
    CHALLENGER: 'TĐ',
    GRANDMASTER: 'ĐCT',
    MASTER: 'CT',
    DIAMOND: 'KC',
    EMERALD: 'LB',
    PLATINUM: 'BK',
    GOLD: 'V',
    SILVER: 'B',
    BRONZE: 'Đ',
    IRON: 'S'
  };
  const divMap = { I: 'I', II: 'II', III: 'III', IV: 'IV' };
  const isApex = t === 'CHALLENGER' || t === 'GRANDMASTER' || t === 'MASTER';
  const baseName = tierVI[t] || t;
  const divStr = !isApex && rankDiv ? ` ${divMap[rankDiv] || rankDiv}` : '';
  const lpNum = Number.isFinite(Number(lp)) ? Math.round(Number(lp)) : 0;
  return {
    label: `${baseName}${divStr} · ${lpNum} LP`,
    shortBadge: `${shortMap[t] || t.slice(0, 2)}${isApex ? '' : (rankDiv || '')} ${lpNum}`.trim()
  };
}

function splitRankedTier(rawTierAndDiv) {
  const raw = String(rawTierAndDiv || '').trim().toUpperCase();
  if (!raw) return { tier: 'UNRANKED', rankDiv: '' };
  const parts = raw.split(/\s+/);
  const tier = parts[0] || 'UNRANKED';
  const isApex = tier === 'CHALLENGER' || tier === 'GRANDMASTER' || tier === 'MASTER';
  return { tier, rankDiv: isApex ? '' : (parts[1] || '') };
}

function formatRankTopPct(rawFraction) {
  const pct = Number(rawFraction) * 100;
  if (!Number.isFinite(pct) || pct <= 0) return 0;
  if (pct < 0.01) return Math.max(0.001, Math.round(pct * 1000) / 1000);
  if (pct < 0.1) return Math.round(pct * 100) / 100;
  return Math.round(pct * 10) / 10;
}

function roundToStageLabel(lastRound) {
  const r = Math.max(1, Math.round(Number(lastRound) || 1));
  if (r <= 4) return `Stage 1-${r}`;
  const stage = Math.floor((r - 5) / 7) + 2;
  const round = ((r - 5) % 7) + 1;
  return `Stage ${stage}-${round}`;
}

function cleanFallbackApiName(apiName) {
  return String(apiName || '')
    .replace(/^DA_\d*_?/i, '')
    .replace(/^TFT\d+_/i, '')
    .replace(/(1[0-9])$/, '')
    .replace(/_/g, ' ')
    .trim() || String(apiName || 'Tướng');
}

function readStoredRiotConfig(db) {
  try {
    const row = db.prepare('SELECT payload_json, updated_at FROM ota_configs WHERE key = ?').get(RIOT_CONFIG_KEY);
    if (row?.payload_json) {
      const parsed = JSON.parse(row.payload_json);
      if (parsed && typeof parsed.apiKey === 'string' && parsed.apiKey.trim()) {
        return {
          apiKey: parsed.apiKey.trim(),
          updatedAt: parsed.updatedAt || row.updated_at,
          lastTestOk: parsed.lastTestOk ?? null,
          lastTestMessage: parsed.lastTestMessage || null,
          fromEnv: false
        };
      }
    }
  } catch { /* ignore */ }

  const envKey = String(process.env.RIOT_API_KEY || '').trim();
  if (envKey) {
    return {
      apiKey: envKey,
      updatedAt: null,
      lastTestOk: null,
      lastTestMessage: 'Đang đọc từ biến môi trường RIOT_API_KEY',
      fromEnv: true
    };
  }
  return { apiKey: '', updatedAt: null, lastTestOk: null, lastTestMessage: null, fromEnv: false };
}

export function maskRiotKey(key) {
  const clean = String(key || '').trim();
  if (!clean) return '';
  if (clean.length <= 12) return `${clean.slice(0, 5)}••••`;
  return `${clean.slice(0, 8)}••••••${clean.slice(-4)}`;
}

export function getRiotTxtToken(db) {
  try {
    const row = db.prepare('SELECT payload_json FROM ota_configs WHERE key = ?').get(RIOT_TXT_KEY);
    if (row?.payload_json) {
      const parsed = JSON.parse(row.payload_json);
      if (parsed && typeof parsed.token === 'string' && parsed.token.trim()) {
        return parsed.token.trim();
      }
    }
  } catch { /* ignore */ }
  return String(process.env.RIOT_TXT_TOKEN || '').trim();
}

export function saveRiotTxtToken(db, rawToken) {
  const token = String(rawToken || '').trim().slice(0, 512);
  const nowIso = new Date().toISOString();
  if (!token) {
    db.prepare('DELETE FROM ota_configs WHERE key = ?').run(RIOT_TXT_KEY);
    return { ok: true, token: '', configured: false, message: 'Đã xóa mã xác minh riot.txt.' };
  }
  db.prepare('INSERT OR REPLACE INTO ota_configs (key, payload_json, updated_at) VALUES (?, ?, ?)').run(
    RIOT_TXT_KEY,
    JSON.stringify({ token, updatedAt: nowIso }),
    nowIso
  );
  return { ok: true, token, configured: true, message: 'Đã lưu mã /riot.txt lên máy chủ.' };
}

export function getRiotApiStatus(db) {
  const cfg = readStoredRiotConfig(db);
  const riotTxtToken = getRiotTxtToken(db);
  return {
    configured: Boolean(cfg.apiKey),
    maskedKey: maskRiotKey(cfg.apiKey),
    source: cfg.fromEnv ? 'env' : (cfg.apiKey ? 'admin_db' : 'none'),
    updatedAt: cfg.updatedAt,
    lastTestOk: cfg.lastTestOk,
    lastTestMessage: cfg.lastTestMessage,
    activeEngine: cfg.apiKey ? 'Riot Official API + Dự phòng Công khai' : 'Zero-Key Live Tracker Engine (Không cần Key)',
    riotTxtConfigured: Boolean(riotTxtToken),
    riotTxtToken,
    portalUrl: 'https://developer.riotgames.com/'
  };
}

export async function saveAndTestRiotApiKey(db, rawKey, { testConnection = true, fetchImpl = globalThis.fetch } = {}) {
  const cleaned = String(rawKey || '').trim();
  const nowIso = new Date().toISOString();

  if (!cleaned) {
    db.prepare('DELETE FROM ota_configs WHERE key = ?').run(RIOT_CONFIG_KEY);
    return {
      ok: true,
      cleared: true,
      status: getRiotApiStatus(db),
      message: 'Đã xóa khóa Riot API Key. Hệ thống tự chuyển sang Zero-Key Live Tracker Engine.'
    };
  }

  let testOk = null;
  let testMsg = 'Đã lưu khóa vào SQLite.';

  if (testConnection) {
    try {
      const res = await fetchImpl('https://vn2.api.riotgames.com/tft/status/v1/platform-data', {
        headers: { 'X-Riot-Token': cleaned },
        signal: AbortSignal.timeout(8_000)
      });
      if (res.ok) {
        testOk = true;
        testMsg = 'Kết nối trực tiếp máy chủ Riot VN2 thành công (HTTP 200).';
      } else if (res.status === 401 || res.status === 403) {
        testOk = false;
        testMsg = `Khóa bị Riot từ chối (HTTP ${res.status} — Kiểm tra lại key hoặc key Dev 24h đã hết hạn).`;
      } else {
        testOk = false;
        testMsg = `Riot API phản hồi HTTP ${res.status}.`;
      }
    } catch (err) {
      testOk = false;
      testMsg = `Không kết nối được tới Riot API: ${err?.message || 'Lỗi mạng'}`;
    }
  }

  db.prepare('INSERT OR REPLACE INTO ota_configs (key, payload_json, updated_at) VALUES (?, ?, ?)').run(
    RIOT_CONFIG_KEY,
    JSON.stringify({
      apiKey: cleaned,
      updatedAt: nowIso,
      lastTestOk: testOk,
      lastTestMessage: testMsg
    }),
    nowIso
  );

  return {
    ok: testOk !== false,
    testOk,
    message: testMsg,
    status: getRiotApiStatus(db)
  };
}

function buildMetaLookup(db) {
  const meta = getFullMetaDatabase(db);
  const unitByLower = new Map();
  for (const u of meta.units || []) {
    if (u.apiName) unitByLower.set(String(u.apiName).toLowerCase(), u);
  }
  const itemByLower = new Map();
  for (const it of [...(meta.items || []), ...(meta.artifacts || []), ...(meta.components || [])]) {
    if (it.apiName && !itemByLower.has(String(it.apiName).toLowerCase())) {
      itemByLower.set(String(it.apiName).toLowerCase(), it);
    }
  }
  const traitByNameVI = new Map();
  const traitByApiLower = new Map();
  for (const t of meta.traits || []) {
    if (t.nameVI) traitByNameVI.set(t.nameVI, t);
    if (t.apiName) traitByApiLower.set(String(t.apiName).toLowerCase(), t);
  }
  return { meta, unitByLower, itemByLower, traitByNameVI, traitByApiLower };
}

function resolveMatchTraits(info, units, traitByNameVI, traitByApiLower) {
  if (Array.isArray(info?.traits) && info.traits.length > 0) {
    const out = [];
    for (const rawTr of info.traits) {
      const tierNum = Number(rawTr.currentTier || rawTr.tier_current || 0);
      const count = Number(rawTr.numUnits || rawTr.num_units || 0);
      if (tierNum <= 0 || count <= 0) continue;
      const metaTr = traitByApiLower.get(String(rawTr.name || '').toLowerCase());
      let tierStyle = 'bronze', tierOrder = 4;
      if (metaTr?.isUnique) {
        tierStyle = 'unique';
        tierOrder = 1;
      } else if (tierNum >= 4) {
        tierStyle = 'prismatic';
        tierOrder = 0;
      } else if (tierNum === 3) {
        tierStyle = 'gold';
        tierOrder = 2;
      } else if (tierNum === 2) {
        tierStyle = 'silver';
        tierOrder = 3;
      } else {
        const bps = Array.isArray(metaTr?.breakpoints) ? metaTr.breakpoints : [];
        if (bps.length === 1) {
          tierStyle = 'gold';
          tierOrder = 2;
        }
      }
      const apiLow = String(metaTr?.apiName || rawTr.name || '').toLowerCase();
      out.push({
        apiName: metaTr?.apiName || rawTr.name || '',
        nameVI: metaTr?.nameVI || cleanFallbackApiName(rawTr.name),
        count,
        tierStyle,
        tierOrder,
        iconUrl: metaTr?.iconUrl || `https://cdn.metatft.com/file/metatft/traits/${apiLow}.png`
      });
    }
    if (out.length > 0) {
      return out.sort((a, b) => a.tierOrder - b.tierOrder || b.count - a.count).slice(0, 8);
    }
  }
  return computeMatchActiveTraits(units, traitByNameVI);
}

function computeMatchActiveTraits(units, traitByNameVI) {
  const seenApis = new Set();
  const counts = new Map();
  for (const u of units || []) {
    if (!u || !u.apiName || seenApis.has(u.apiName)) continue;
    seenApis.add(u.apiName);
    for (const tn of u.traitsVI || []) {
      counts.set(tn, (counts.get(tn) || 0) + 1);
    }
  }
  const out = [];
  for (const [nameVI, count] of counts.entries()) {
    const tr = traitByNameVI.get(nameVI);
    if (!tr) continue;
    const bps = Array.isArray(tr.breakpoints) && tr.breakpoints.length ? tr.breakpoints : [2];
    if (count < bps[0]) continue;
    let tierStyle = 'bronze', tierOrder = 4;
    if (tr.isUnique) {
      tierStyle = 'unique'; tierOrder = 1;
    } else {
      let bpIdx = 0;
      for (let i = 0; i < bps.length; i++) if (count >= bps[i]) bpIdx = i;
      if (bps.length === 1) { tierStyle = 'gold'; tierOrder = 2; }
      else if (bpIdx === bps.length - 1) { tierStyle = bps[bpIdx] >= 7 ? 'prismatic' : 'gold'; tierOrder = tierStyle === 'prismatic' ? 0 : 2; }
      else if (bpIdx === 0) { tierStyle = 'bronze'; tierOrder = 4; }
      else if (bpIdx === 1 && bps.length >= 3) { tierStyle = 'silver'; tierOrder = 3; }
      else { tierStyle = 'gold'; tierOrder = 2; }
    }
    out.push({
      apiName: tr.apiName || '',
      nameVI: tr.nameVI,
      count,
      tierStyle,
      tierOrder,
      iconUrl: tr.iconUrl || `https://cdn.metatft.com/file/metatft/traits/${String(tr.apiName).toLowerCase()}.png`
    });
  }
  return out.sort((a, b) => a.tierOrder - b.tierOrder || b.count - a.count).slice(0, 7);
}

function resolveUnitInfo(rawApi, unitByLower) {
  const low = String(rawApi || '').toLowerCase();
  const hit = unitByLower.get(low);
  if (hit) {
    return {
      apiName: hit.apiName,
      nameVI: hit.nameVI,
      cost: hit.cost || 1,
      code: hit.code || '',
      traitsVI: hit.traitsVI || [],
      role: hit.role || 'caster',
      iconUrl: hit.iconUrl,
      isCurrentSet: true
    };
  }
  return {
    apiName: rawApi,
    nameVI: cleanFallbackApiName(rawApi),
    cost: 1,
    code: '',
    traitsVI: [],
    role: 'caster',
    iconUrl: `https://cdn.metatft.com/file/metatft/champions/${low}.png`,
    isCurrentSet: false
  };
}

function resolveItemInfo(rawApi, itemByLower) {
  const low = String(rawApi || '').toLowerCase();
  const hit = itemByLower.get(low);
  if (hit) {
    return {
      apiName: hit.apiName,
      nameVI: hit.nameVI,
      iconUrl: hit.iconUrl || `https://cdn.metatft.com/file/metatft/items/${low}.png`
    };
  }
  return {
    apiName: rawApi,
    nameVI: cleanFallbackApiName(rawApi),
    iconUrl: `https://cdn.metatft.com/file/metatft/items/${low}.png`
  };
}

function encodeBoardSlotsAndComp(mappedUnits, metaComps) {
  const currentSetUnits = mappedUnits.filter((u) => u.isCurrentSet && u.code);
  const unitApisLower = new Set(mappedUnits.map((u) => String(u.apiName).toLowerCase()));

  let matchedComp = null;
  let bestScore = 0;
  for (const c of metaComps || []) {
    const cApis = (c.units || []).map((u) => String(u.apiName).toLowerCase());
    if (!cApis.length) continue;
    let overlap = 0;
    for (const a of cApis) if (unitApisLower.has(a)) overlap += 1;
    const ratio = overlap / Math.max(4, cApis.length);
    const score = overlap * 10 + ratio * 15;
    if (overlap >= 4 && score > bestScore) {
      bestScore = score;
      matchedComp = { id: c.id, title: c.title, tier: c.tier || 'S', style: c.style || 'Fast 8', overlap };
    }
  }

  let teamCode = '';
  if (currentSetUnits.length > 0) {
    const sorted = currentSetUnits.slice(0, 10).sort((a, b) => (a.cost || 1) - (b.cost || 1));
    let raw = '02';
    for (let i = 0; i < 10; i++) {
      raw += i < sorted.length ? String(sorted[i].code).toLowerCase().padStart(3, '0') : '000';
    }
    teamCode = raw + 'TFTSet19';
  }

  // Place frontline vs backline cleanly on 4x7 hex board for instant 1-click import
  const frontQueue = [];
  const backQueue = [];
  for (const u of currentSetUnits.slice(0, 10)) {
    const r = String(u.role || '').toLowerCase();
    if (r.includes('tank') || r.includes('fighter') || r.includes('bruiser')) {
      frontQueue.push(u);
    } else {
      backQueue.push(u);
    }
  }

  const frontCoords = [[0, 3], [0, 2], [0, 4], [0, 1], [0, 5], [1, 3], [1, 2]];
  const backCoords = [[3, 0], [3, 6], [3, 1], [3, 5], [3, 2], [3, 4], [2, 1], [2, 5]];
  const builderPositions = [];

  const placeList = (arr, coords) => {
    arr.forEach((u, idx) => {
      const [row, col] = coords[idx % coords.length];
      builderPositions.push({
        row,
        col,
        apiName: u.apiName,
        star: u.tier >= 3 ? 3 : (u.tier === 2 ? 2 : 1),
        isCore: idx === 0 || (u.items || []).length >= 2,
        items: (u.items || []).slice(0, 3).map((it) => it.nameVI)
      });
    });
  };

  placeList(frontQueue, frontCoords);
  placeList(backQueue, backCoords);

  const builderPayload = {
    t: matchedComp ? matchedComp.title : (currentSetUnits[0] ? `Bài ${currentSetUnits[0].nameVI}` : 'Đội hình lịch sử'),
    p: matchedComp?.style || 'Fast 8',
    e: 0,
    slots: builderPositions
  };

  let deepLink = '';
  if (matchedComp?.id) {
    deepLink = `tftoverlay://pin?comp=${encodeURIComponent(matchedComp.id)}`;
  } else if (builderPositions.length > 0) {
    const payloadObj = {
      t: builderPayload.t,
      p: builderPayload.p,
      slots: builderPositions
    };
    deepLink = `tftoverlay://import?payload=${Buffer.from(JSON.stringify(payloadObj), 'utf8').toString('base64url')}`;
  } else if (teamCode) {
    deepLink = `tftoverlay://code?code=${encodeURIComponent(teamCode)}`;
  }

  return { matchedComp, teamCode, builderPayload, deepLink };
}

function mapRawUnits(rawUnits, unitByLower, itemByLower) {
  const units = (rawUnits || []).map((u) => {
    const api = u.id || u.character_id || u.apiName || '';
    const resolved = resolveUnitInfo(api, unitByLower);
    const rawItems = (Array.isArray(u.items2) && u.items2.length ? u.items2 : u.items) || [];
    const items = rawItems.map((it) => resolveItemInfo(it, itemByLower));
    return { ...resolved, tier: Number(u.tier || 1), items };
  });
  units.sort((a, b) => (b.items.length - a.items.length) || (b.tier - a.tier) || (b.cost - a.cost));
  return units;
}

function enrichParticipantsList(rawParticipants, unitByLower, itemByLower, traitByNameVI, metaComps, { selfRiotId = '', selfCarryNames = null } = {}) {
  const selfParsed = selfRiotId ? parseRiotIdInput(selfRiotId) : null;
  const selfFullNorm = selfRiotId ? normStr(selfRiotId) : '';
  const selfNameNorm = selfParsed?.gameName ? normStr(selfParsed.gameName) : '';

  const mapped = (Array.isArray(rawParticipants) ? rawParticipants : []).map((p) => {
    const pUnits = mapRawUnits(p.units, unitByLower, itemByLower);
    const pTraits = computeMatchActiveTraits(pUnits, traitByNameVI).slice(0, 5);
    const pEncoded = encodeBoardSlotsAndComp(pUnits, metaComps);
    const gName = String(p.riotIdGameName || p.name || '').trim();
    const tLine = String(p.riotIdTagline || p.tag || '').trim();
    const pName = gName
      ? (tLine ? `${gName}#${tLine}` : gName)
      : (p.riotId || `Nhà #${p.placement || '?'}`);
    const isMe = Boolean(
      p.isMe
      || (selfFullNorm && normStr(pName) === selfFullNorm)
      || (selfNameNorm && gName && normStr(gName) === selfNameNorm)
    );
    return {
      placement: Number(p.placement || 4),
      gameName: gName || pName,
      tagLine: tLine,
      riotId: pName,
      tier: p.tier || null,
      lp: Number.isFinite(Number(p.lp)) ? Math.round(Number(p.lp)) : null,
      rankLabel: p.rankLabel || null,
      rankShortBadge: p.rankShortBadge || null,
      isMe,
      level: Number(p.level || 8),
      lastRound: Number(p.lastRound || 30),
      stageLabel: roundToStageLabel(p.lastRound || 30),
      playersEliminated: Number(p.playersEliminated || 0),
      totalDamage: Number(p.totalDamage || p.totalDamageToPlayers || 0),
      compTitle: pEncoded.matchedComp?.title || (pUnits[0] ? `Bài ${pUnits[0].nameVI}` : 'Đội hình'),
      compId: pEncoded.matchedComp?.id || null,
      teamCode: pEncoded.teamCode || '',
      builderPayload: pEncoded.builderPayload || null,
      deepLink: pEncoded.deepLink || '',
      activeTraits: pTraits,
      units: pUnits
    };
  });

  // Compute self carry set if not provided directly
  let carries = selfCarryNames;
  if (!carries || carries.size === 0) {
    carries = new Set();
    const meRow = mapped.find((op) => op.isMe);
    if (meRow) {
      for (const u of meRow.units) {
        if (u.isCurrentSet && (u.cost >= 3 || u.items.length >= 2 || u.tier >= 2)) {
          carries.add(u.nameVI);
        }
      }
    }
  }

  return mapped
    .map((op) => ({
      ...op,
      contestedUnitsVI: op.isMe
        ? []
        : Array.from(new Set(op.units.filter((pu) => pu.isCurrentSet && carries.has(pu.nameVI) && pu.tier >= 2).map((pu) => pu.nameVI)))
    }))
    .sort((a, b) => a.placement - b.placement);
}

function computeMatchBoardGold(units) {
  let sum = 0;
  for (const u of units || []) {
    const cost = Math.max(1, Number(u.cost || 1));
    const t = Number(u.tier || 1);
    const mult = t >= 3 ? 9 : (t === 2 ? 3 : 1);
    sum += cost * mult;
  }
  return sum;
}

function summarizeMatchWindow(matchesSlice, fallbackMeta = {}) {
  const list = Array.isArray(matchesSlice) ? matchesSlice : [];
  const placementDist = [0, 0, 0, 0, 0, 0, 0, 0];
  const unitCounts = new Map();
  const carryCounts = new Map();
  const traitCounts = new Map();
  const itemCounts = new Map();
  const compCounts = new Map();

  let totalLevel = 0;
  let lv8PlusCount = 0;
  let totalLastRound = 0;
  let twoThreeStarSum = 0;
  let carryFullItemsCount = 0;
  let totalPlacementSum = 0;
  let totalBoardGold = 0;
  let top4Count = 0;
  let winCount = 0;
  let netLpDelta = 0;
  let hasLpDelta = false;

  for (const m of list) {
    const placement = Math.min(8, Math.max(1, Number(m.placement || 4)));
    placementDist[placement - 1] += 1;
    totalPlacementSum += placement;
    if (placement <= 4) top4Count += 1;
    if (placement === 1) winCount += 1;
    if (typeof m.lpDiff === 'number' && Number.isFinite(m.lpDiff)) {
      netLpDelta += m.lpDiff;
      hasLpDelta = true;
    }

    const level = Number(m.level || 8);
    totalLevel += level;
    if (level >= 8) lv8PlusCount += 1;
    totalLastRound += Number(m.lastRound || 30);
    totalBoardGold += Number(m.boardGold || 0);

    let matchTwoThreeStars = 0;
    let maxUnitItems = 0;
    const seenTraits = new Set();

    for (const u of m.units || []) {
      const uTier = Number(u.tier || 1);
      const uItems = Array.isArray(u.items) ? u.items : [];
      if (uTier >= 2) matchTwoThreeStars += 1;
      if (uItems.length > maxUnitItems) maxUnitItems = uItems.length;
      if (!u.isCurrentSet) continue;

      const uKey = String(u.apiName).toLowerCase();
      const prev = unitCounts.get(uKey) || {
        ...u,
        games: 0,
        top4: 0,
        wins: 0,
        placeSum: 0,
        threeStarGames: 0,
        itemFreq: new Map()
      };
      prev.games += 1;
      prev.placeSum += placement;
      if (placement <= 4) prev.top4 += 1;
      if (placement === 1) prev.wins += 1;
      if (uTier >= 3) prev.threeStarGames += 1;
      for (const it of uItems) {
        const itKey = String(it.apiName || it.nameVI || '').toLowerCase();
        if (itKey) {
          const curIt = prev.itemFreq.get(itKey) || { apiName: it.apiName, nameVI: it.nameVI, iconUrl: it.iconUrl, count: 0 };
          curIt.count += 1;
          prev.itemFreq.set(itKey, curIt);

          const gIt = itemCounts.get(itKey) || {
            apiName: it.apiName,
            nameVI: it.nameVI,
            iconUrl: it.iconUrl,
            games: 0,
            top4: 0,
            wins: 0,
            placeSum: 0
          };
          gIt.games += 1;
          gIt.placeSum += placement;
          if (placement <= 4) gIt.top4 += 1;
          if (placement === 1) gIt.wins += 1;
          itemCounts.set(itKey, gIt);
        }
      }
      unitCounts.set(uKey, prev);

      if (uItems.length >= 2 || (u.cost >= 4 && uItems.length >= 1)) {
        const cPrev = carryCounts.get(uKey) || {
          ...u,
          games: 0,
          top4: 0,
          wins: 0,
          placeSum: 0,
          threeStarGames: 0,
          itemFreq: new Map()
        };
        cPrev.games += 1;
        cPrev.placeSum += placement;
        if (placement <= 4) cPrev.top4 += 1;
        if (placement === 1) cPrev.wins += 1;
        if (uTier >= 3) cPrev.threeStarGames += 1;
        for (const it of uItems) {
          const itKey = String(it.apiName || it.nameVI || '').toLowerCase();
          if (itKey) {
            const curIt = cPrev.itemFreq.get(itKey) || { apiName: it.apiName, nameVI: it.nameVI, iconUrl: it.iconUrl, count: 0 };
            curIt.count += 1;
            cPrev.itemFreq.set(itKey, curIt);
          }
        }
        carryCounts.set(uKey, cPrev);
      }
    }

    for (const tr of m.activeTraits || []) {
      const tKey = String(tr.nameVI || tr.apiName || '').toLowerCase();
      if (!tKey || seenTraits.has(tKey)) continue;
      seenTraits.add(tKey);
      const tPrev = traitCounts.get(tKey) || {
        apiName: tr.apiName || '',
        nameVI: tr.nameVI,
        iconUrl: tr.iconUrl,
        tierStyle: tr.tierStyle,
        games: 0,
        top4: 0,
        wins: 0,
        placeSum: 0,
        unitCountSum: 0
      };
      tPrev.games += 1;
      tPrev.placeSum += placement;
      tPrev.unitCountSum += Number(tr.count || 0);
      if (placement <= 4) tPrev.top4 += 1;
      if (placement === 1) tPrev.wins += 1;
      if (tr.tierOrder != null && (tPrev.bestTierOrder == null || tr.tierOrder < tPrev.bestTierOrder)) {
        tPrev.bestTierOrder = tr.tierOrder;
        tPrev.tierStyle = tr.tierStyle;
      }
      traitCounts.set(tKey, tPrev);
    }

    if (m.compId && m.compTitle) {
      const cPrev = compCounts.get(m.compId) || {
        id: m.compId,
        title: m.compTitle,
        tier: m.compTier || 'S',
        games: 0,
        top4: 0,
        wins: 0,
        placeSum: 0
      };
      cPrev.games += 1;
      cPrev.placeSum += placement;
      if (placement <= 4) cPrev.top4 += 1;
      if (placement === 1) cPrev.wins += 1;
      compCounts.set(m.compId, cPrev);
    }

    twoThreeStarSum += matchTwoThreeStars;
    if (maxUnitItems >= 3) carryFullItemsCount += 1;
  }

  const games = list.length;
  const denom = games || 1;
  const avgPlace = games ? Math.round((totalPlacementSum / denom) * 100) / 100 : (Number(fallbackMeta.seasonAvgPlace) || 0);
  const top4Rate = games ? Math.round((top4Count / denom) * 1000) / 10 : (Number(fallbackMeta.seasonTop4Rate) || 0);
  const winRate = games ? Math.round((winCount / denom) * 1000) / 10 : (Number(fallbackMeta.seasonWinRate) || 0);
  const avgLevel = games ? Math.round((totalLevel / denom) * 10) / 10 : 8.0;
  const lv8Ratio = games ? lv8PlusCount / denom : 0.6;
  const lv8PlusRate = games ? Math.round(lv8Ratio * 1000) / 10 : 0;
  const avgLastRound = games ? Math.round((totalLastRound / denom) * 10) / 10 : 30;
  const avgStageLabel = games ? roundToStageLabel(avgLastRound) : '—';
  const avgStarLevel = games ? Math.round((twoThreeStarSum / denom) * 10) / 10 : 0;
  const avgBoardGold = games ? Math.round(totalBoardGold / denom) : 0;
  const itemRatio = games ? carryFullItemsCount / denom : 0.7;
  const fullCarryItemRate = games ? Math.round(itemRatio * 1000) / 10 : 0;

  const mapUnitList = (mapObj, limitCount) => Array.from(mapObj.values())
    .sort((a, b) => b.games - a.games || (a.placeSum / a.games) - (b.placeSum / b.games))
    .slice(0, limitCount)
    .map((u) => ({
      apiName: u.apiName,
      nameVI: u.nameVI,
      cost: u.cost,
      iconUrl: u.iconUrl,
      games: u.games,
      wins: u.wins,
      top4: u.top4,
      threeStarGames: u.threeStarGames,
      avgPlace: Math.round((u.placeSum / u.games) * 100) / 100,
      top4Rate: Math.round((u.top4 / u.games) * 1000) / 10,
      winRate: Math.round((u.wins / u.games) * 1000) / 10,
      isCurrentSet: u.isCurrentSet,
      topItems: Array.from(u.itemFreq.values())
        .sort((a, b) => b.count - a.count)
        .slice(0, 3)
        .map((it) => ({ apiName: it.apiName, nameVI: it.nameVI, iconUrl: it.iconUrl, count: it.count }))
    }));

  const unitStats = mapUnitList(unitCounts, 30);
  const carryStats = mapUnitList(carryCounts, 16);
  const traitStats = Array.from(traitCounts.values())
    .sort((a, b) => b.games - a.games || (a.placeSum / a.games) - (b.placeSum / b.games))
    .slice(0, 25)
    .map((tr) => ({
      apiName: tr.apiName,
      nameVI: tr.nameVI,
      iconUrl: tr.iconUrl,
      tierStyle: tr.tierStyle,
      games: tr.games,
      wins: tr.wins,
      top4: tr.top4,
      avgUnits: Math.round((tr.unitCountSum / tr.games) * 10) / 10,
      avgPlace: Math.round((tr.placeSum / tr.games) * 100) / 100,
      top4Rate: Math.round((tr.top4 / tr.games) * 1000) / 10,
      winRate: Math.round((tr.wins / tr.games) * 1000) / 10
    }));

  const itemStats = Array.from(itemCounts.values())
    .sort((a, b) => b.games - a.games || (a.placeSum / a.games) - (b.placeSum / b.games))
    .slice(0, 24)
    .map((it) => ({
      apiName: it.apiName,
      nameVI: it.nameVI,
      iconUrl: it.iconUrl,
      games: it.games,
      wins: it.wins,
      top4: it.top4,
      avgPlace: Math.round((it.placeSum / it.games) * 100) / 100,
      top4Rate: Math.round((it.top4 / it.games) * 1000) / 10,
      winRate: Math.round((it.wins / it.games) * 1000) / 10
    }));

  const compStats = Array.from(compCounts.values())
    .sort((a, b) => b.games - a.games || (a.placeSum / a.games) - (b.placeSum / b.games))
    .slice(0, 15)
    .map((c) => ({
      id: c.id,
      title: c.title,
      tier: c.tier,
      games: c.games,
      wins: c.wins,
      top4: c.top4,
      pctOfRecent: Math.round((c.games / denom) * 100),
      avgPlace: Math.round((c.placeSum / c.games) * 100) / 100,
      top4Rate: Math.round((c.top4 / c.games) * 1000) / 10,
      winRate: Math.round((c.wins / c.games) * 1000) / 10
    }));

  const otpComp = compStats[0] && (compStats[0].games >= 3 || compStats[0].pctOfRecent >= 28) ? compStats[0] : null;

  const clamp = (v) => Math.max(20, Math.min(99, Math.round(v)));
  const econScore = clamp(45 + lv8Ratio * 42 + Math.max(0, avgLevel - 7.5) * 10);
  const tempoScore = clamp(40 + (top4Rate / 100) * 48 + (winRate / 100) * 12);
  const itemScore = clamp(42 + itemRatio * 45 + (5.2 - Math.min(5.2, avgPlace || 4.5)) * 8);
  const upgradeScore = clamp(38 + Math.min(8, avgStarLevel || 5.0) * 6.5 + (winRate / 100) * 14);
  const survScore = clamp(35 + Math.min(38, avgLastRound) * 1.15 + (top4Rate / 100) * 20);
  const overall = Math.round((econScore + tempoScore + itemScore + upgradeScore + survScore) / 5);

  return {
    games,
    wins: winCount,
    top4: top4Count,
    bot4: Math.max(0, games - top4Count),
    avgPlace,
    top4Rate,
    winRate,
    netLpDelta: hasLpDelta ? Math.round(netLpDelta) : null,
    avgLevel,
    lv8PlusRate,
    avgLastRound,
    avgStageLabel,
    avgStarLevel,
    avgBoardGold,
    fullCarryItemRate,
    placementDist,
    gpi: {
      overall,
      overallGrade: gpiGradeForScore(overall),
      economy: econScore,
      economyGrade: gpiGradeForScore(econScore),
      tempo: tempoScore,
      tempoGrade: gpiGradeForScore(tempoScore),
      itemization: itemScore,
      itemizationGrade: gpiGradeForScore(itemScore),
      upgrade: upgradeScore,
      upgradeGrade: gpiGradeForScore(upgradeScore),
      survivability: survScore,
      survivabilityGrade: gpiGradeForScore(survScore)
    },
    unitStats,
    topUnits: unitStats.slice(0, 10),
    carryUnits: carryStats.slice(0, 8),
    traitStats,
    itemStats,
    compStats,
    topComps: compStats.slice(0, 6),
    otpComp
  };
}

function enrichMatchesAndComputeGPI(rawMatches, db, playerMeta) {
  const { meta, unitByLower, itemByLower, traitByNameVI, traitByApiLower } = buildMetaLookup(db);
  const annotated = (rawMatches || []).map((m) => {
    const info = m.info || {};
    const units = mapRawUnits(info.units, unitByLower, itemByLower);
    const isSet19 = Number(m.patch || 0) >= 16240 || units.some((u) => u.isCurrentSet);
    return { m, info, units, isSet19 };
  });

  const set19All = annotated.filter((item) => item.isSet19);
  const archivedMatchCount = Math.max(0, annotated.length - set19All.length);
  const seasonSet19 = set19All.slice(0, 300);

  const enrichedMatches = seasonSet19.map(({ m, info, units }) => {
    const placement = Math.min(8, Math.max(1, Number(info.placement || m.placement || 4)));
    const level = Number(info.level || 8);
    const lastRound = Number(info.lastRound || 30);

    const myCarryNames = new Set();
    for (const u of units) {
      if (u.isCurrentSet && (u.cost >= 3 || u.items.length >= 2)) {
        myCarryNames.add(u.nameVI);
      }
    }

    const activeTraits = resolveMatchTraits(info, units, traitByNameVI, traitByApiLower);
    const { matchedComp, teamCode, builderPayload, deepLink } = encodeBoardSlotsAndComp(units, meta.comps);
    const boardGold = computeMatchBoardGold(units);

    const participants = Array.isArray(m.participants) && m.participants.length > 0
      ? enrichParticipantsList(m.participants, unitByLower, itemByLower, traitByNameVI, meta.comps, { selfCarryNames: myCarryNames })
      : [];

    let rankAfterShort = null;
    if (Array.isArray(m.rankAfter) && m.rankAfter[0]) {
      const { tier: rTier, rankDiv: rDiv } = splitRankedTier(m.rankAfter[0]);
      rankAfterShort = formatRankBadge(rTier, rDiv, m.rankAfter[1] ?? 0).shortBadge;
    }

    const lpDiffRaw = Number(m.lpDiff);
    const lpDiff = Number.isFinite(lpDiffRaw) && m.lpDiff !== null && m.lpDiff !== undefined ? Math.round(lpDiffRaw) : null;
    const qId = Number(m.queueId || 1100);

    return {
      id: m.id,
      dateTime: m.dateTime || null,
      durationSec: Math.round(Number(m.duration || 0)),
      queueId: qId,
      queueLabelVI: QUEUE_LABELS_VI[qId] || 'ĐTCL',
      placement,
      level,
      lastRound,
      stageLabel: roundToStageLabel(lastRound),
      boardGold,
      lpDiff,
      rankAfterShort,
      playersEliminated: Number(info.playersEliminated || 0),
      totalDamage: Number(info.totalDamageToPlayers || 0),
      compTitle: matchedComp?.title || (units[0] ? `Bài ${units[0].nameVI}` : 'Đội hình linh hoạt'),
      compId: matchedComp?.id || null,
      compTier: matchedComp?.tier || 'S',
      activeTraits,
      teamCode,
      builderPayload,
      deepLink,
      units,
      participants,
      canLoadParticipants: Boolean(participants.length > 0 || /^[A-Z0-9]{2,6}_[A-Z0-9_]+$/i.test(String(m.id || '')))
    };
  });

  const seasonWin = summarizeMatchWindow(enrichedMatches, playerMeta);
  const last50Win = summarizeMatchWindow(enrichedMatches.slice(0, 50), playerMeta);
  const recent20Win = summarizeMatchWindow(enrichedMatches.slice(0, 20), playerMeta);

  const insightsVI = [];
  if (seasonWin.otpComp) {
    insightsVI.push(`🎯 Tủ bài chủ đạo "${seasonWin.otpComp.title}" (${seasonWin.otpComp.games}/${seasonWin.games} trận Mùa 19 · TB #${seasonWin.otpComp.avgPlace}).`);
  } else if (seasonWin.topComps.length >= 2) {
    insightsVI.push(`🧭 Lối chơi linh hoạt đa bài (${seasonWin.topComps.slice(0, 3).map((c) => c.title).join(' · ')}).`);
  }
  if (seasonWin.games > 0) {
    insightsVI.push(`📊 Thống kê ${seasonWin.games} trận Mùa 19 gần nhất: Hạng TB #${seasonWin.avgPlace} • Top 4 ${seasonWin.top4Rate}% • Vô địch ${seasonWin.winRate}% • TB Giá trị đội ${seasonWin.avgBoardGold}v.`);
    if (recent20Win.games >= 10 && seasonWin.games > 25) {
      if (recent20Win.avgPlace <= seasonWin.avgPlace - 0.35) {
        insightsVI.push(`🔥 Phong độ 20 trận gần nhất đang thăng hoa: TB #${recent20Win.avgPlace} (Top 1 ${recent20Win.winRate}%), cải thiện rõ rệt so với cả mùa (#${seasonWin.avgPlace}).`);
      } else if (recent20Win.avgPlace >= seasonWin.avgPlace + 0.45) {
        insightsVI.push(`📉 20 trận gần đây hơi chững (TB #${recent20Win.avgPlace} vs cả mùa #${seasonWin.avgPlace}) — cân nhắc đổi bài meta hoặc ổn định máu Stage 3.`);
      }
    }
    if (seasonWin.gpi.economy >= 80) {
      insightsVI.push(`💰 Giữ kinh tế rất chắc (${seasonWin.lv8PlusRate}% trận chạm Cấp 8–9, trung bình Lv.${seasonWin.avgLevel}).`);
    } else if (seasonWin.gpi.economy < 65) {
      insightsVI.push(`⚠️ Nhịp lên cấp hơi chậm (TB Lv.${seasonWin.avgLevel}) — chú ý mốc lãi kép Stage 3 và tránh xả cạn vàng quá sớm.`);
    }
    if (seasonWin.gpi.itemization < 68) {
      insightsVI.push(`⚔️ Chủ lực đôi khi chưa đủ 3 món chuẩn hoàn chỉnh — tận dụng nút Soi Δ trang bị trước khi ghép.`);
    }
  } else {
    insightsVI.push('ℹ️ Tài khoản này chưa có trận ĐTCL Mùa 19 nào được ghi nhận gần đây.');
  }

  return {
    enrichedMatches,
    archivedMatchCount,
    analyticsWindows: {
      season: seasonWin,
      last50: last50Win,
      recent20: recent20Win
    },
    placementDist: seasonWin.placementDist,
    recentStats: {
      games: recent20Win.games,
      sampleSize: recent20Win.games,
      avgPlace: recent20Win.avgPlace,
      top4Rate: recent20Win.top4Rate,
      winRate: recent20Win.winRate,
      netLpDelta: recent20Win.netLpDelta,
      avgLevel: recent20Win.avgLevel,
      avgBoardGold: recent20Win.avgBoardGold,
      avgStageLabel: recent20Win.avgStageLabel
    },
    topUnits: seasonWin.topUnits,
    carryUnits: seasonWin.carryUnits,
    topComps: seasonWin.topComps,
    otpComp: seasonWin.otpComp,
    gpi: seasonWin.gpi,
    insightsVI
  };
}

// MARK: - Provider 1: Official Riot Games API

async function riotFetchJSON(url, riotKey, fetchImpl) {
  const res = await fetchImpl(url, {
    headers: { 'X-Riot-Token': riotKey, 'User-Agent': 'TFTOverlay/5.0' },
    signal: AbortSignal.timeout(9_000)
  });
  if (!res.ok) {
    const err = new Error(`RIOT_HTTP_${res.status}`);
    err.status = res.status;
    throw err;
  }
  return res.json();
}

async function mapConcurrent(items, limit, worker) {
  const results = new Array(items.length);
  let idx = 0;
  const workers = Array.from({ length: Math.min(limit, items.length) }, async () => {
    while (idx < items.length) {
      const cur = idx++;
      try {
        results[cur] = await worker(items[cur], cur);
      } catch {
        results[cur] = null;
      }
    }
  });
  await Promise.all(workers);
  return results;
}

async function fetchPlayerViaRiot(regionCfg, gameName, tagLine, riotKey, fetchImpl) {
  const accUrl = `https://${regionCfg.accountHost}.api.riotgames.com/riot/account/v1/accounts/by-riot-id/${encodeURIComponent(gameName)}/${encodeURIComponent(tagLine)}`;
  const acc = await riotFetchJSON(accUrl, riotKey, fetchImpl);
  const puuid = acc.puuid;
  if (!puuid) throw new Error('RIOT_MISSING_PUUID');

  const leagueUrl = `https://${regionCfg.platform}.api.riotgames.com/tft/league/v1/by-puuid/${encodeURIComponent(puuid)}`;
  const summonerUrl = `https://${regionCfg.platform}.api.riotgames.com/tft/summoner/v1/summoners/by-puuid/${encodeURIComponent(puuid)}`;
  const idsUrl = `https://${regionCfg.matchHost}.api.riotgames.com/tft/match/v1/matches/by-puuid/${encodeURIComponent(puuid)}/ids?start=0&count=12`;

  const [entriesRaw, summonerRaw, matchIdsRaw] = await Promise.all([
    riotFetchJSON(leagueUrl, riotKey, fetchImpl).catch(() => []),
    riotFetchJSON(summonerUrl, riotKey, fetchImpl).catch(() => null),
    riotFetchJSON(idsUrl, riotKey, fetchImpl).catch(() => [])
  ]);

  const rankedEntry = (Array.isArray(entriesRaw) ? entriesRaw : []).find((e) => e.queueType === 'RANKED_TFT') || entriesRaw?.[0] || null;
  const tier = rankedEntry?.tier || 'UNRANKED';
  const rankDiv = rankedEntry?.rank || '';
  const lp = Number(rankedEntry?.leaguePoints || 0);
  const wins = Number(rankedEntry?.wins || 0);
  const losses = Number(rankedEntry?.losses || 0);
  const totalGames = wins + losses;

  const matchIds = Array.isArray(matchIdsRaw) ? matchIdsRaw.slice(0, 12) : [];
  const rawMatches = (await mapConcurrent(matchIds, 4, async (mid) => {
    const mUrl = `https://${regionCfg.matchHost}.api.riotgames.com/tft/match/v1/matches/${encodeURIComponent(mid)}`;
    const m = await riotFetchJSON(mUrl, riotKey, fetchImpl);
    const me = (m?.info?.participants || []).find((p) => p.puuid === puuid);
    if (!me) return null;
    return {
      id: mid,
      dateTime: m.info?.game_datetime || null,
      duration: m.info?.game_length || 0,
      queueId: m.info?.queue_id || 1100,
      info: {
        level: me.level || 8,
        lastRound: me.last_round || 30,
        placement: me.placement || 4,
        playersEliminated: me.players_eliminated || 0,
        totalDamageToPlayers: me.total_damage_to_players || 0,
        units: (me.units || []).map((u) => ({
          id: u.character_id,
          items2: u.itemNames || [],
          rarity: u.rarity || 1,
          tier: u.tier || 1
        }))
      },
      participants: (m?.info?.participants || []).map((p) => ({
        puuid: p.puuid || '',
        riotIdGameName: p.riotIdGameName || '',
        riotIdTagline: p.riotIdTagline || '',
        level: p.level || 8,
        lastRound: p.last_round || 30,
        placement: p.placement || 4,
        playersEliminated: p.players_eliminated || 0,
        totalDamage: p.total_damage_to_players || 0,
        isMe: p.puuid === puuid,
        units: (p.units || []).map((u) => ({
          id: u.character_id,
          items2: u.itemNames || [],
          rarity: u.rarity || 1,
          tier: u.tier || 1
        }))
      }))
    };
  })).filter(Boolean);

  return {
    source: 'Riot Official API',
    puuid,
    gameName: acc.gameName || gameName,
    tagLine: acc.tagLine || tagLine,
    profileIconId: Number(summonerRaw?.profileIconId || 29),
    tier,
    rankDiv,
    lp,
    localRank: null,
    globalRank: null,
    seasonStats: {
      games: totalGames,
      wins: 0,
      top4: wins,
      bot4: Math.max(0, totalGames - wins),
      avgPlace: 0,
      top4Rate: totalGames ? Math.round((wins / totalGames) * 1000) / 10 : 50,
      winRate: totalGames ? Math.round((wins / Math.max(1, totalGames * 4)) * 1000) / 10 : 12.5,
      isExactWinRate: false,
      topCarryApi: null
    },
    pastSetRanks: [],
    queueBreakdown: [],
    rankHistory: [],
    rawMatches
  };
}

// MARK: - Provider 2: Public Tracker SSR Engine (Zero-Key Live Fallback)

async function fetchNextDataJSON(url, fetchImpl) {
  const res = await fetchImpl(url, {
    headers: {
      'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
      Accept: 'text/html,application/xhtml+xml'
    },
    signal: AbortSignal.timeout(12_000)
  });
  if (!res.ok) {
    const err = new Error(`TRACKER_HTTP_${res.status}`);
    err.status = res.status;
    throw err;
  }
  const html = await res.text();
  const match = html.match(/<script id="__NEXT_DATA__"[^>]*>([\s\S]*?)<\/script>/);
  if (!match) {
    const err = new Error('TRACKER_NO_NEXT_DATA');
    err.status = 502;
    throw err;
  }
  return JSON.parse(match[1]);
}

function normalizePublicPlayerStatsPayload(data, gameName, tagLine, { isPureSet19 = false } = {}) {
  const pInfo = data?.playerInfo;
  if (!pInfo || !pInfo.puuid) {
    const err = new Error('PLAYER_NOT_FOUND');
    err.status = 404;
    throw err;
  }

  const rankedLeague = Array.isArray(pInfo.rankedLeague) ? pInfo.rankedLeague : [];
  const { tier, rankDiv } = splitRankedTier(rankedLeague[0]);
  const lp = Number(rankedLeague[1] || 0);
  const playedSet19 = isPureSet19
    ? true
    : (Array.isArray(pInfo.setsRanks) ? pInfo.setsRanks.some((s) => Number(s.set) === 190 && s.played) : true);
  const qStatsObj = (data.queueSeasonStats && typeof data.queueSeasonStats === 'object') ? data.queueSeasonStats : {};
  const sStat = playedSet19 ? (qStatsObj['1100'] || data.seasonStats || {}) : {};
  const games = playedSet19 ? Number(sStat.games || 0) : 0;
  const top4 = playedSet19 ? Number(sStat.top4 || 0) : 0;
  const wins = playedSet19 ? Number(sStat.win || 0) : 0;

  const pastSetRanks = (Array.isArray(pInfo.setsRanks) ? pInfo.setsRanks : [])
    .map((s) => {
      if (!s || s.played === false || !Array.isArray(s.ranked)) return null;
      const rArr = s.ranked;
      const startsWithTs = typeof rArr[0] === 'number' || /^\d{8,}$/.test(String(rArr[0] || '').trim());
      const rawTierStr = startsWithTs ? rArr[1] : rArr[0];
      if (!rawTierStr) return null;
      const { tier: sTier, rankDiv: sDiv } = splitRankedTier(rawTierStr);
      const sLp = Number((startsWithTs ? rArr[2] : rArr[1]) || 0);
      const sGames = Number((startsWithTs ? rArr[3] : rArr[2]) || 0);
      return {
        setCode: Number(s.set || 0),
        setLabel: formatSetLabelVI(s.set),
        tier: sTier,
        rankDiv: sDiv,
        lp: sLp,
        games: sGames,
        shortBadge: formatRankBadge(sTier, sDiv, sLp).shortBadge,
        emblemUrl: rankEmblemUrl(sTier),
        miniCrestUrl: rankMiniCrestUrl(sTier)
      };
    })
    .filter(Boolean)
    .sort((a, b) => b.setCode - a.setCode)
    .slice(0, 8);

  const queueBreakdown = Object.entries(qStatsObj)
    .filter(([, qv]) => qv && Number(qv.games || 0) > 0)
    .map(([qKey, qv]) => {
      const qId = Number(qKey);
      const qGames = Number(qv.games || 0);
      const qTop4 = Number(qv.top4 || 0);
      const qWin = Number(qv.win || 0);
      return {
        queueId: qId,
        labelVI: QUEUE_LABELS_VI[qId] || `Queue ${qKey}`,
        games: qGames,
        top4: qTop4,
        wins: qWin,
        avgPlace: Math.round(Number(qv.avgPlace || 4.5) * 100) / 100,
        top4Rate: qGames ? Math.round((qTop4 / qGames) * 1000) / 10 : 0,
        winRate: qGames ? Math.round((qWin / qGames) * 1000) / 10 : 0
      };
    })
    .sort((a, b) => b.games - a.games);

  return {
    source: 'Live Tracker Engine',
    puuid: pInfo.puuid,
    gameName: pInfo.name || gameName,
    tagLine: pInfo.tag || tagLine,
    profileIconId: Number(pInfo.profileIconId || 29),
    tier,
    rankDiv,
    lp,
    localRank: Array.isArray(pInfo.localRank) && Number(pInfo.localRank[0]) > 0
      ? { rank: Number(pInfo.localRank[0]), topPct: formatRankTopPct(pInfo.localRank[1]) }
      : null,
    globalRank: Array.isArray(pInfo.globalRank) && Number(pInfo.globalRank[0]) > 0
      ? { rank: Number(pInfo.globalRank[0]), topPct: formatRankTopPct(pInfo.globalRank[1]) }
      : null,
    seasonStats: {
      games,
      wins,
      top4,
      bot4: Math.max(0, games - top4),
      avgPlace: playedSet19 && games ? Math.round(Number(sStat.avgPlace || 4.5) * 100) / 100 : 0,
      top4Rate: playedSet19 && games ? Math.round((top4 / games) * 1000) / 10 : 0,
      winRate: playedSet19 && games ? Math.round((wins / games) * 1000) / 10 : 0,
      isExactWinRate: true,
      topCarryApi: sStat.topCarry || data.seasonStats?.topCarry || null
    },
    pastSetRanks,
    queueBreakdown,
    rankHistory: (data.rankHistory || []).slice(0, 200).map((row) => ({
      ts: Number(row[0] || 0),
      rankStr: String(row[1] || ''),
      lp: Number(row[2] || 0),
      games: Number(row[3] || 0)
    })),
    rawMatches: Array.isArray(data.matches) ? data.matches : []
  };
}

async function fetchPlayerViaPublicTracker(regionCfg, gameName, tagLine, fetchImpl) {
  // Primary: Pure Set 19 (190) full-season JSON endpoint (up to 1000 matches, without Set 18 / PvE pollution)
  const set19Url = `https://ap.tft.tools/player/stats2/${encodeURIComponent(regionCfg.platform)}/${encodeURIComponent(gameName)}/${encodeURIComponent(tagLine)}/190/1000`;
  try {
    const res = await fetchImpl(set19Url, {
      headers: {
        'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
        Accept: 'application/json'
      },
      signal: AbortSignal.timeout(14_000)
    });
    if (res.status === 404) {
      const txt = await res.text().catch(() => '');
      let parsed = null;
      try { parsed = JSON.parse(txt); } catch { parsed = null; }
      if (parsed?.status === 404 && parsed?.message === 'Not found') {
        const err = new Error('PLAYER_NOT_FOUND');
        err.status = 404;
        throw err;
      }
      // Otherwise (e.g. plain-text 404 in test harness mocks) fall through cleanly to SSR
    } else if (res.ok) {
      const jsonData = await res.json().catch(() => null);
      if (jsonData?.playerInfo?.puuid) {
        return normalizePublicPlayerStatsPayload(jsonData, gameName, tagLine, { isPureSet19: true });
      }
    }
  } catch (err) {
    if (err?.status === 404 || err?.message === 'PLAYER_NOT_FOUND') throw err;
    // Otherwise fall through smoothly to SSR fallback
  }

  // Fallback: SSR Next.js page (supports players with 0 Set 19 games or test harness mocks)
  const url = `https://tactics.tools/player/${encodeURIComponent(regionCfg.trackerSlug)}/${encodeURIComponent(gameName)}/${encodeURIComponent(tagLine)}`;
  const nd = await fetchNextDataJSON(url, fetchImpl);
  const pp = nd?.props?.pageProps || {};
  const init = pp.initialData || {};
  return normalizePublicPlayerStatsPayload(init, gameName, tagLine, { isPureSet19: false });
}

async function fetchLeaderboardViaPublicTracker(regionCfg, limit, fetchImpl) {
  const url = `https://tactics.tools/leaderboards/${encodeURIComponent(regionCfg.trackerSlug)}`;
  const nd = await fetchNextDataJSON(url, fetchImpl);
  const data = nd?.props?.pageProps?.data || {};
  const entries = Array.isArray(data.entries) ? data.entries : [];
  return {
    source: 'Live Tracker Engine',
    date: data.date || new Date().toISOString(),
    thresholds: Array.isArray(data.thresholds) ? data.thresholds : [500, 200],
    entries: entries.slice(0, limit).map((e, i) => {
      const { tier, rankDiv } = splitRankedTier(e.rank?.[0]);
      const lp = Number(e.rank?.[1] || 0);
      const games = Number(e.games || 0);
      const top4 = Number(e.top4 || 0);
      const won = Number(e.won || 0);
      const patchGames = Number(e.patchGames || 0);
      const patchTop4 = Number(e.patchTop4 || 0);
      const patchWon = Number(e.patchWon || 0);
      return {
        rankNum: Number(e.num ?? i) + 1,
        region: regionCfg.region,
        gameName: e.playerName || '',
        tagLine: e.tag || regionCfg.defaultTag,
        tier,
        rankDiv,
        lp,
        rankLabel: formatRankBadge(tier, rankDiv, lp).label,
        rankEmblemUrl: rankEmblemUrl(tier),
        rankMiniCrestUrl: rankMiniCrestUrl(tier),
        games,
        top4,
        won,
        top4Rate: games ? Math.round((top4 / games) * 1000) / 10 : 0,
        winRate: games ? Math.round((won / games) * 1000) / 10 : 0,
        patchGames,
        patchTop4,
        patchWon,
        patchTop4Rate: patchGames ? Math.round((patchTop4 / patchGames) * 1000) / 10 : 0,
        patchWinRate: patchGames ? Math.round((patchWon / patchGames) * 1000) / 10 : 0,
        mostPlayedUnits: e.mostPlayedUnits || e.patchMostPlayedUnits || [],
        patchMostPlayedUnits: e.patchMostPlayedUnits || e.mostPlayedUnits || []
      };
    })
  };
}

async function fetchLeaderboardViaRiot(regionCfg, limit, riotKey, fetchImpl) {
  const chalUrl = `https://${regionCfg.platform}.api.riotgames.com/tft/league/v1/challenger?queue=RANKED_TFT`;
  const chal = await riotFetchJSON(chalUrl, riotKey, fetchImpl);
  let rawEntries = Array.isArray(chal?.entries) ? chal.entries.map((e) => ({ ...e, tier: 'CHALLENGER' })) : [];
  if (rawEntries.length < limit) {
    const gmUrl = `https://${regionCfg.platform}.api.riotgames.com/tft/league/v1/grandmaster?queue=RANKED_TFT`;
    const gm = await riotFetchJSON(gmUrl, riotKey, fetchImpl).catch(() => ({ entries: [] }));
    rawEntries = rawEntries.concat((gm?.entries || []).map((e) => ({ ...e, tier: 'GRANDMASTER' })));
  }
  if (rawEntries.length < limit) {
    const masterUrl = `https://${regionCfg.platform}.api.riotgames.com/tft/league/v1/master?queue=RANKED_TFT`;
    const master = await riotFetchJSON(masterUrl, riotKey, fetchImpl).catch(() => ({ entries: [] }));
    rawEntries = rawEntries.concat((master?.entries || []).map((e) => ({ ...e, tier: 'MASTER' })));
  }
  rawEntries.sort((a, b) => Number(b.leaguePoints || 0) - Number(a.leaguePoints || 0));
  const sliced = rawEntries.slice(0, Math.min(limit, 20));

  const resolved = await mapConcurrent(sliced, 4, async (entry, idx) => {
    let gameName = entry.summonerName || '';
    let tagLine = regionCfg.defaultTag;
    if (entry.puuid) {
      const accUrl = `https://${regionCfg.accountHost}.api.riotgames.com/riot/account/v1/accounts/by-puuid/${encodeURIComponent(entry.puuid)}`;
      const acc = await riotFetchJSON(accUrl, riotKey, fetchImpl).catch(() => null);
      if (acc?.gameName) {
        gameName = acc.gameName;
        tagLine = acc.tagLine || regionCfg.defaultTag;
      }
    }
    const wins = Number(entry.wins || 0);
    const losses = Number(entry.losses || 0);
    const games = wins + losses;
    const lp = Number(entry.leaguePoints || 0);
    return {
      rankNum: idx + 1,
      region: regionCfg.region,
      gameName: gameName || `Player #${idx + 1}`,
      tagLine,
      tier: entry.tier || 'CHALLENGER',
      rankDiv: '',
      lp,
      rankLabel: formatRankBadge(entry.tier || 'CHALLENGER', '', lp).label,
      rankEmblemUrl: rankEmblemUrl(entry.tier || 'CHALLENGER'),
      rankMiniCrestUrl: rankMiniCrestUrl(entry.tier || 'CHALLENGER'),
      games,
      top4: wins,
      won: 0,
      top4Rate: games ? Math.round((wins / games) * 1000) / 10 : 50,
      winRate: games ? Math.round((wins / Math.max(1, games * 4)) * 1000) / 10 : 12.5,
      patchGames: 0,
      patchTop4: 0,
      patchWon: 0,
      patchTop4Rate: 0,
      patchWinRate: 0,
      mostPlayedUnits: [],
      patchMostPlayedUnits: []
    };
  });

  return {
    source: 'Riot Official API',
    date: new Date().toISOString(),
    thresholds: [0, 0],
    entries: resolved.filter(Boolean)
  };
}

// MARK: - Public Cohesive API

export async function getRegionalLeaderboard(db, { region = 'VN2', limit = 150, forceRefresh = false, fetchImpl = globalThis.fetch } = {}) {
  const regionCfg = resolveRegionConfig(region);
  const clampedLimit = Math.max(10, Math.min(250, Number(limit) || 150));

  if (!forceRefresh) {
    const cached = db.prepare('SELECT payload_json, fetched_at FROM leaderboards_cache WHERE region = ?').get(regionCfg.region);
    if (cached && (Date.now() - Date.parse(cached.fetched_at)) < LEADERBOARD_CACHE_TTL_MS) {
      const parsed = JSON.parse(cached.payload_json);
      if (parsed.schemaVer === PROFILE_SCHEMA_VER) {
        return {
          ...parsed,
          cached: true,
          entries: (parsed.entries || []).slice(0, clampedLimit)
        };
      }
    }
  }

  const riotKey = readStoredRiotConfig(db).apiKey;
  let riotLb = null;
  let trackerLb = null;

  if (riotKey) {
    const [riotRes, trackerRes] = await Promise.allSettled([
      fetchLeaderboardViaRiot(regionCfg, clampedLimit, riotKey, fetchImpl),
      fetchLeaderboardViaPublicTracker(regionCfg, Math.max(250, clampedLimit), fetchImpl)
    ]);
    if (riotRes.status === 'fulfilled' && riotRes.value?.entries?.length) riotLb = riotRes.value;
    if (trackerRes.status === 'fulfilled' && trackerRes.value?.entries?.length) trackerLb = trackerRes.value;
  } else {
    trackerLb = await fetchLeaderboardViaPublicTracker(regionCfg, Math.max(250, clampedLimit), fetchImpl);
  }

  let rawLb = riotLb || trackerLb;
  if (!rawLb) {
    throw new Error('Không tải được bảng xếp hạng từ Riot hoặc Tracker.');
  }

  if (riotLb && trackerLb) {
    const trackerByName = new Map();
    for (const te of trackerLb.entries || []) {
      const k = normStr(te.gameName);
      if (k && !trackerByName.has(k)) trackerByName.set(k, te);
    }
    const riotIdsSeen = new Set();
    const mergedEntries = (riotLb.entries || []).map((re) => {
      const k = normStr(re.gameName);
      riotIdsSeen.add(k);
      const matchTe = trackerByName.get(k);
      return {
        ...re,
        won: matchTe ? matchTe.won : re.won,
        winRate: matchTe ? matchTe.winRate : re.winRate,
        patchGames: matchTe?.patchGames || 0,
        patchTop4: matchTe?.patchTop4 || 0,
        patchWon: matchTe?.patchWon || 0,
        patchTop4Rate: matchTe?.patchTop4Rate || 0,
        patchWinRate: matchTe?.patchWinRate || 0,
        mostPlayedUnits: (re.mostPlayedUnits?.length ? re.mostPlayedUnits : matchTe?.mostPlayedUnits) || [],
        patchMostPlayedUnits: (matchTe?.patchMostPlayedUnits || re.patchMostPlayedUnits || re.mostPlayedUnits) || []
      };
    });
    for (const te of trackerLb.entries || []) {
      if (mergedEntries.length >= Math.max(250, clampedLimit)) break;
      const k = normStr(te.gameName);
      if (!riotIdsSeen.has(k)) {
        mergedEntries.push({ ...te, rankNum: mergedEntries.length + 1 });
      }
    }
    rawLb = {
      source: 'Riot Official API + Live Tracker',
      date: riotLb.date,
      thresholds: trackerLb.thresholds || riotLb.thresholds,
      entries: mergedEntries
    };
  }

  const { unitByLower } = buildMetaLookup(db);
  const entries = (rawLb.entries || []).map((e) => {
    const topUnits = (e.mostPlayedUnits || []).slice(0, 4).map((api) => resolveUnitInfo(api, unitByLower));
    const patchTopUnits = (e.patchMostPlayedUnits || e.mostPlayedUnits || []).slice(0, 4).map((api) => resolveUnitInfo(api, unitByLower));
    const gamesNum = Number(e.games || 0);
    const top4Num = Number(e.top4 || 0);
    return {
      ...e,
      riotId: `${e.gameName}#${e.tagLine}`,
      rankEmblemUrl: e.rankEmblemUrl || rankEmblemUrl(e.tier),
      rankMiniCrestUrl: e.rankMiniCrestUrl || rankMiniCrestUrl(e.tier),
      rankShortBadge: formatRankBadge(e.tier, e.rankDiv, e.lp).shortBadge,
      bot4: Math.max(0, gamesNum - top4Num),
      heroSplashUrl: topUnits[0] ? championSplashUrl(topUnits[0].apiName, 640) : null,
      topUnits,
      patchTopUnits
    };
  });

  const tierCounts = entries.reduce((acc, e) => {
    if (e.tier === 'CHALLENGER') acc.challenger += 1;
    else if (e.tier === 'GRANDMASTER') acc.grandmaster += 1;
    else if (e.tier === 'MASTER') acc.master += 1;
    acc.total += 1;
    return acc;
  }, { challenger: 0, grandmaster: 0, master: 0, total: 0 });

  const payload = {
    schemaVer: PROFILE_SCHEMA_VER,
    region: regionCfg.region,
    regionLabelVI: regionCfg.labelVI,
    source: rawLb.source,
    date: rawLb.date,
    thresholds: rawLb.thresholds,
    tierCounts,
    fetchedAt: new Date().toISOString(),
    entries
  };

  db.prepare('INSERT OR REPLACE INTO leaderboards_cache (region, source, payload_json, fetched_at) VALUES (?, ?, ?, ?)').run(
    regionCfg.region,
    payload.source,
    JSON.stringify(payload),
    payload.fetchedAt
  );

  return {
    ...payload,
    cached: false,
    entries: entries.slice(0, clampedLimit)
  };
}

export function getFeaturedRegionalPlayers(db, region = 'VN2', limit = 6) {
  const regionCfg = resolveRegionConfig(region);
  const capped = Math.max(1, Math.min(12, Number(limit) || 6));
  const row = db.prepare('SELECT payload_json FROM leaderboards_cache WHERE region = ?').get(regionCfg.region);
  if (row?.payload_json) {
    try {
      const parsed = JSON.parse(row.payload_json);
      if (Array.isArray(parsed.entries) && parsed.entries.length > 0) {
        return parsed.entries.slice(0, capped).map((e) => ({
          region: e.region || regionCfg.region,
          gameName: e.gameName,
          tagLine: e.tagLine,
          riotId: e.riotId || `${e.gameName}#${e.tagLine}`,
          tier: e.tier,
          lp: e.lp,
          rankLabel: e.rankLabel,
          rankShortBadge: e.rankShortBadge || formatRankBadge(e.tier, e.rankDiv, e.lp).shortBadge,
          games: e.games,
          top4Rate: e.top4Rate,
          winRate: e.winRate,
          topUnits: (e.topUnits || []).slice(0, 3)
        }));
      }
    } catch { /* ignore */ }
  }
  return FEATURED_SET19_PLAYERS.slice(0, capped);
}

function findTagHintInLocalData(db, regionCfg, gameName) {
  const targetNorm = normStr(gameName);
  const rows = db.prepare('SELECT game_name, tag_line FROM player_profiles_cache WHERE region = ?').all(regionCfg.region);
  for (const r of rows) {
    if (normStr(r.game_name) === targetNorm && r.tag_line) return r.tag_line;
  }
  const lb = db.prepare('SELECT payload_json FROM leaderboards_cache WHERE region = ?').get(regionCfg.region);
  if (lb?.payload_json) {
    try {
      const parsed = JSON.parse(lb.payload_json);
      for (const e of parsed.entries || []) {
        if (normStr(e.gameName) === targetNorm && e.tagLine) return e.tagLine;
      }
    } catch { /* ignore */ }
  }
  return null;
}

function computePeakRank(tier, rankDiv, lp, rankHistory) {
  const divBonus = { I: 300, II: 200, III: 100, IV: 0 };
  const rankScore = (t, div, curLp) => {
    const base = (RANK_TIER_ORDER[t] || 0) * 10000;
    const isApex = t === 'CHALLENGER' || t === 'GRANDMASTER' || t === 'MASTER';
    return base + (isApex ? 0 : (divBonus[div] || 0)) + Number(curLp || 0);
  };
  let best = {
    tier: tier || 'UNRANKED',
    rankDiv: rankDiv || '',
    lp: Number(lp || 0),
    ts: Date.now()
  };
  let bestVal = rankScore(best.tier, best.rankDiv, best.lp);
  for (const row of rankHistory || []) {
    const { tier: hTier, rankDiv: hDiv } = splitRankedTier(row.rankStr);
    const hLp = Number(row.lp || 0);
    const v = rankScore(hTier, hDiv, hLp);
    if (v > bestVal) {
      bestVal = v;
      best = { tier: hTier, rankDiv: hDiv, lp: hLp, ts: Number(row.ts || 0) };
    }
  }
  const fmt = formatRankBadge(best.tier, best.rankDiv, best.lp);
  return {
    ...best,
    label: fmt.label,
    shortBadge: fmt.shortBadge,
    emblemUrl: rankEmblemUrl(best.tier),
    miniCrestUrl: rankMiniCrestUrl(best.tier)
  };
}

function findLeaderboardRankForPlayer(db, region, gameName, tagLine) {
  try {
    const row = db.prepare('SELECT payload_json FROM leaderboards_cache WHERE region = ?').get(region);
    if (!row?.payload_json) return null;
    const parsed = JSON.parse(row.payload_json);
    const targetName = normStr(gameName);
    const targetTag = normStr(tagLine);
    const entries = parsed.entries || [];
    const exactHit = entries.find((e) => normStr(e.gameName) === targetName && (!targetTag || normStr(e.tagLine) === targetTag));
    const hit = exactHit || entries.find((e) => normStr(e.gameName) === targetName);
    if (hit && Number(hit.rankNum) > 0) {
      return { rank: Number(hit.rankNum), topPct: Number(hit.topPct || 0) };
    }
  } catch { /* ignore */ }
  return null;
}

export async function lookupPlayerProfile(
  db,
  { region = 'VN2', riotId = '', gameName = '', tagLine = '', forceRefresh = false, fetchImpl = globalThis.fetch } = {}
) {
  const regionCfg = resolveRegionConfig(region);
  const parsed = riotId
    ? parseRiotIdInput(riotId, regionCfg.defaultTag)
    : { gameName: String(gameName || '').trim(), tagLine: String(tagLine || regionCfg.defaultTag).trim(), explicitTag: Boolean(tagLine) };

  if (!parsed.gameName) {
    const err = new Error('Vui lòng nhập Tên Riot ID (VD: SSC MeoM3o#3636).');
    err.status = 400;
    throw err;
  }

  let resolvedTag = parsed.tagLine;
  if (!parsed.explicitTag) {
    const hinted = findTagHintInLocalData(db, regionCfg, parsed.gameName);
    if (hinted) resolvedTag = hinted;
  }

  const cacheKey = buildCacheKey(regionCfg.region, parsed.gameName, resolvedTag);
  if (!forceRefresh) {
    const cached = db.prepare('SELECT payload_json, fetched_at FROM player_profiles_cache WHERE cache_key = ?').get(cacheKey);
    if (cached && (Date.now() - Date.parse(cached.fetched_at)) < PLAYER_CACHE_TTL_MS) {
      const parsedCached = JSON.parse(cached.payload_json);
      if (parsedCached.schemaVer === PROFILE_SCHEMA_VER) {
        return { ...parsedCached, cached: true };
      }
    }
  }

  const riotKey = readStoredRiotConfig(db).apiKey;
  let rawProfile = null;
  let trackerErr = null;

  if (riotKey) {
    const [riotRes, trackerRes] = await Promise.allSettled([
      fetchPlayerViaRiot(regionCfg, parsed.gameName, resolvedTag, riotKey, fetchImpl),
      fetchPlayerViaPublicTracker(regionCfg, parsed.gameName, resolvedTag, fetchImpl)
    ]);
    const rOk = riotRes.status === 'fulfilled' ? riotRes.value : null;
    const tOkRaw = trackerRes.status === 'fulfilled' ? trackerRes.value : null;
    const tOkMatchesRiot = tOkRaw && rOk && (
      tOkRaw.puuid === rOk.puuid
      || (normStr(tOkRaw.gameName) === normStr(rOk.gameName) && normStr(tOkRaw.tagLine) === normStr(rOk.tagLine))
    );
    const tOk = rOk ? (tOkMatchesRiot ? tOkRaw : null) : tOkRaw;

    if (rOk && tOk) {
      const seenIds = new Set((tOk.rawMatches || []).map((m) => String(m.id)));
      const extraRiotMatches = (rOk.rawMatches || []).filter((m) => !seenIds.has(String(m.id)));
      rawProfile = {
        ...tOk,
        source: 'Riot Official API',
        puuid: rOk.puuid || tOk.puuid,
        gameName: rOk.gameName || tOk.gameName,
        tagLine: rOk.tagLine || tOk.tagLine,
        tier: rOk.tier && rOk.tier !== 'UNRANKED' ? rOk.tier : tOk.tier,
        rankDiv: rOk.tier && rOk.tier !== 'UNRANKED' ? rOk.rankDiv : tOk.rankDiv,
        lp: rOk.tier && rOk.tier !== 'UNRANKED' ? rOk.lp : tOk.lp,
        profileIconId: rOk.profileIconId || tOk.profileIconId,
        rawMatches: [...extraRiotMatches, ...(tOk.rawMatches || [])]
      };
    } else if (rOk) {
      rawProfile = rOk;
    } else if (tOk) {
      rawProfile = tOk;
    } else {
      trackerErr = trackerRes.reason || riotRes.reason;
    }
  } else {
    try {
      rawProfile = await fetchPlayerViaPublicTracker(regionCfg, parsed.gameName, resolvedTag, fetchImpl);
    } catch (err) {
      trackerErr = err;
    }
  }

  if (!rawProfile) {
    const stale = db.prepare('SELECT payload_json FROM player_profiles_cache WHERE cache_key = ?').get(cacheKey);
    if (stale) {
      return { ...JSON.parse(stale.payload_json), cached: true, stale: true };
    }
    if (trackerErr?.status === 404 || trackerErr?.message === 'PLAYER_NOT_FOUND') {
      const notFound = new Error(`Không tìm thấy người chơi "${parsed.gameName}#${resolvedTag}" trên máy chủ ${regionCfg.region}. Kiểm tra lại đúng Tag # sau tên.`);
      notFound.status = 404;
      throw notFound;
    }
    throw trackerErr || new Error('Không tải được hồ sơ người chơi.');
  }

  const rankFmt = formatRankBadge(rawProfile.tier, rawProfile.rankDiv, rawProfile.lp);
  const analysis = enrichMatchesAndComputeGPI(rawProfile.rawMatches, db, {
    seasonAvgPlace: rawProfile.seasonStats?.avgPlace,
    seasonTop4Rate: rawProfile.seasonStats?.top4Rate,
    seasonWinRate: rawProfile.seasonStats?.winRate
  });

  const seasonWin = analysis.analyticsWindows.season;
  const rawSeason = rawProfile.seasonStats || {};
  const seasonGames = Number(rawSeason.games || 0) > 0 ? Number(rawSeason.games) : seasonWin.games;
  const seasonTop4 = Number(rawSeason.games || 0) > 0 ? Number(rawSeason.top4 ?? Math.round((rawSeason.top4Rate / 100) * seasonGames)) : seasonWin.top4;
  const seasonWins = Number(rawSeason.games || 0) > 0 && rawSeason.isExactWinRate !== false
    ? Number(rawSeason.wins ?? Math.round((rawSeason.winRate / 100) * seasonGames))
    : seasonWin.wins;
  const seasonAvgPlace = Number(rawSeason.avgPlace || 0) > 0
    ? Math.round(Number(rawSeason.avgPlace) * 100) / 100
    : seasonWin.avgPlace;
  const seasonTop4Rate = Number(rawSeason.games || 0) > 0
    ? Number(rawSeason.top4Rate ?? seasonWin.top4Rate)
    : seasonWin.top4Rate;
  const seasonWinRate = Number(rawSeason.games || 0) > 0 && rawSeason.isExactWinRate !== false
    ? Number(rawSeason.winRate ?? seasonWin.winRate)
    : seasonWin.winRate;

  const resolvedLocalRank = (rawProfile.localRank && Number(rawProfile.localRank.rank) > 0)
    ? rawProfile.localRank
    : findLeaderboardRankForPlayer(db, regionCfg.region, rawProfile.gameName, rawProfile.tagLine);

  const heroUnitApi = analysis.analyticsWindows.season.carryUnits?.[0]?.apiName
    || analysis.topUnits?.[0]?.apiName
    || (typeof rawSeason.topCarryApi === 'string' && rawSeason.topCarryApi ? rawSeason.topCarryApi : null)
    || 'DA_19_Ahri';

  const peakRank = computePeakRank(rawProfile.tier, rawProfile.rankDiv, rawProfile.lp, rawProfile.rankHistory);

  const payload = {
    schemaVer: PROFILE_SCHEMA_VER,
    region: regionCfg.region,
    regionLabelVI: regionCfg.labelVI,
    source: rawProfile.source,
    fetchedAt: new Date().toISOString(),
    gameName: rawProfile.gameName,
    tagLine: rawProfile.tagLine,
    riotId: `${rawProfile.gameName}#${rawProfile.tagLine}`,
    puuid: rawProfile.puuid,
    profileIconId: rawProfile.profileIconId,
    summonerIconUrl: summonerProfileIconUrl(rawProfile.profileIconId),
    heroSplashUrl: championSplashUrl(heroUnitApi, 960),
    tier: rawProfile.tier,
    rankDiv: rawProfile.rankDiv,
    lp: rawProfile.lp,
    rankLabel: rankFmt.label,
    rankShortBadge: rankFmt.shortBadge,
    tierEmblemUrl: rankEmblemUrl(rawProfile.tier),
    tierMiniCrestUrl: rankMiniCrestUrl(rawProfile.tier),
    peakRank,
    localRank: resolvedLocalRank,
    globalRank: rawProfile.globalRank,
    pastSetRanks: rawProfile.pastSetRanks || [],
    queueBreakdown: rawProfile.queueBreakdown || [],
    seasonStats: {
      games: seasonGames,
      wins: seasonWins,
      top4: seasonTop4,
      bot4: Math.max(0, seasonGames - seasonTop4),
      avgPlace: seasonAvgPlace,
      top4Rate: seasonTop4Rate,
      winRate: seasonWinRate
    },
    seasonMatchSampleSize: analysis.enrichedMatches.length,
    recentStats: analysis.recentStats,
    analyticsWindows: analysis.analyticsWindows,
    archivedMatchCount: analysis.archivedMatchCount,
    hasSet19Matches: analysis.enrichedMatches.length > 0,
    placementDist: analysis.placementDist,
    rankHistory: rawProfile.rankHistory || [],
    topUnits: analysis.topUnits,
    carryUnits: analysis.carryUnits,
    topComps: analysis.topComps,
    otpComp: analysis.otpComp,
    gpi: analysis.gpi,
    insightsVI: analysis.insightsVI,
    matches: analysis.enrichedMatches
  };

  const finalKey = buildCacheKey(regionCfg.region, payload.gameName, payload.tagLine);
  db.prepare(`
    INSERT OR REPLACE INTO player_profiles_cache
    (cache_key, region, game_name, tag_line, puuid, tier, rank_div, lp, avg_place, top4_rate, win_rate, games, source, payload_json, fetched_at)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
  `).run(
    finalKey,
    payload.region,
    payload.gameName,
    payload.tagLine,
    payload.puuid || '',
    payload.tier || 'UNRANKED',
    payload.rankDiv || '',
    payload.lp || 0,
    payload.recentStats.avgPlace || 4.5,
    payload.recentStats.top4Rate || 50,
    payload.recentStats.winRate || 12.5,
    payload.seasonStats.games || 0,
    payload.source,
    JSON.stringify(payload),
    payload.fetchedAt
  );

  return { ...payload, cached: false };
}

export async function getMatchDetail(db, { region = 'VN2', matchId = '', selfRiotId = '', fetchImpl = globalThis.fetch } = {}) {
  const cleanMatchId = String(matchId || '').trim();
  if (!cleanMatchId || cleanMatchId.length > 64 || !/^[A-Za-z0-9_.-]+$/.test(cleanMatchId)) {
    const err = new Error('Thiếu hoặc sai mã trận đấu (matchId).');
    err.status = 400;
    throw err;
  }

  const inferredRegion = cleanMatchId.includes('_') ? cleanMatchId.split('_')[0] : region;
  const regionCfg = resolveRegionConfig(region || inferredRegion);
  let rawRecord = null;
  let fromCache = false;

  const cachedRow = db.prepare('SELECT payload_json FROM match_details_cache WHERE match_id = ?').get(cleanMatchId);
  if (cachedRow?.payload_json) {
    try {
      const parsed = JSON.parse(cachedRow.payload_json);
      if (Array.isArray(parsed?.participants) && parsed.participants.length > 0) {
        rawRecord = parsed;
        fromCache = true;
      }
    } catch { /* ignore corrupted cache */ }
  }

  if (!rawRecord) {
    let sourceName = 'Live Match Engine';
    try {
      const res = await fetchImpl(`https://api.tft.tools/match/${encodeURIComponent(cleanMatchId)}`, {
        headers: {
          'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
          Accept: 'application/json'
        },
        signal: AbortSignal.timeout(10_000)
      });
      if (res.ok) {
        const data = await res.json().catch(() => null);
        const rawParts = data?.info?.participants || data?.participants || [];
        if (Array.isArray(rawParts) && rawParts.length > 0) {
          const ranksMap = data?.ranks || {};
          rawRecord = {
            id: cleanMatchId,
            source: sourceName,
            dateTime: data.info?.dateTime || null,
            durationSec: Math.round(Number(data.info?.duration || 0)),
            queueId: Number(data.info?.queueId || 1100),
            patch: Number(data.info?.patch || 0),
            participants: rawParts.map((p) => {
              const pNameKey = p.name || p.riotIdGameName || '';
              const rEntry = ranksMap[pNameKey];
              let pTier = null, pLp = null, pRankLabel = null, pShort = null;
              if (Array.isArray(rEntry) && rEntry[0]) {
                const { tier: t, rankDiv: d } = splitRankedTier(rEntry[0]);
                const lpNum = Number(rEntry[1] || 0);
                const fmt = formatRankBadge(t, d, lpNum);
                pTier = t;
                pLp = Math.round(lpNum);
                pRankLabel = fmt.label;
                pShort = fmt.shortBadge;
              }
              return {
                riotIdGameName: p.riotIdGameName || p.name || '',
                riotIdTagline: p.riotIdTagline || p.tag || '',
                level: Number(p.level || 8),
                lastRound: Number(p.lastRound || 30),
                placement: Number(p.placement || 4),
                playersEliminated: Number(p.playersEliminated || 0),
                totalDamage: Number(p.totalDamageToPlayers || p.totalDamage || 0),
                tier: pTier,
                lp: pLp,
                rankLabel: pRankLabel,
                rankShortBadge: pShort,
                units: Array.isArray(p.units) ? p.units : []
              };
            })
          };
        }
      }
    } catch { /* fallback to Official Riot Match v1 if configured */ }

    if (!rawRecord) {
      const riotKey = readStoredRiotConfig(db).apiKey;
      if (riotKey) {
        try {
          const m = await riotFetchJSON(
            `https://${regionCfg.matchHost}.api.riotgames.com/tft/match/v1/matches/${encodeURIComponent(cleanMatchId)}`,
            riotKey,
            fetchImpl
          );
          const riotParts = m?.info?.participants || [];
          if (Array.isArray(riotParts) && riotParts.length > 0) {
            sourceName = 'Riot Official API';
            rawRecord = {
              id: cleanMatchId,
              source: sourceName,
              dateTime: m.info?.game_datetime || null,
              durationSec: Math.round(Number(m.info?.game_length || 0)),
              queueId: Number(m.info?.queue_id || 1100),
              patch: 16240,
              participants: riotParts.map((p) => ({
                riotIdGameName: p.riotIdGameName || '',
                riotIdTagline: p.riotIdTagline || '',
                level: Number(p.level || 8),
                lastRound: Number(p.last_round || 30),
                placement: Number(p.placement || 4),
                playersEliminated: Number(p.players_eliminated || 0),
                totalDamage: Number(p.total_damage_to_players || 0),
                tier: null,
                lp: null,
                rankLabel: null,
                rankShortBadge: null,
                units: (p.units || []).map((u) => ({
                  id: u.character_id,
                  items2: u.itemNames || [],
                  rarity: u.rarity || 1,
                  tier: u.tier || 1
                }))
              }))
            };
          }
        } catch { /* ignore */ }
      }
    }

    if (!rawRecord) {
      const err = new Error(`Không tìm thấy dữ liệu 8 nhà cho trận "${cleanMatchId}".`);
      err.status = 404;
      throw err;
    }

    db.prepare('INSERT OR REPLACE INTO match_details_cache (match_id, region, payload_json, fetched_at) VALUES (?, ?, ?, ?)').run(
      cleanMatchId,
      regionCfg.region,
      JSON.stringify(rawRecord),
      new Date().toISOString()
    );
  }

  const { meta, unitByLower, itemByLower, traitByNameVI } = buildMetaLookup(db);
  const participants = enrichParticipantsList(
    rawRecord.participants,
    unitByLower,
    itemByLower,
    traitByNameVI,
    meta.comps,
    { selfRiotId }
  );
  const maxRound = participants.reduce((acc, p) => Math.max(acc, p.lastRound || 0), 30);

  return {
    matchId: cleanMatchId,
    region: regionCfg.region,
    source: rawRecord.source || 'Live Match Engine',
    cached: fromCache,
    dateTime: rawRecord.dateTime || null,
    durationSec: rawRecord.durationSec || 0,
    queueId: rawRecord.queueId || 1100,
    queueLabelVI: QUEUE_LABELS_VI[rawRecord.queueId || 1100] || 'ĐTCL',
    stageLabel: roundToStageLabel(maxRound),
    participants
  };
}

function cleanLobbyPlayerLine(rawLine) {
  return String(rawLine || '')
    .replace(/^\[?\d{1,2}:\d{2}(?::\d{2})?\]?\s*/u, '')
    .replace(/^[•\-*>]+\s*/u, '')
    .replace(/\s+(?:đã tham gia phòng|đã vào phòng|đã rời phòng|vào phòng|joined the lobby|joined the room|left the lobby|left the room).*$/iu, '')
    .trim();
}

export async function scoutLiveLobby(
  db,
  { region = 'VN2', players = [], fetchImpl = globalThis.fetch } = {}
) {
  const regionCfg = resolveRegionConfig(region);
  const normalizedList = (Array.isArray(players) ? players : [])
    .slice(0, 8)
    .map((item) => {
      if (typeof item === 'string') return parseRiotIdInput(cleanLobbyPlayerLine(item), regionCfg.defaultTag);
      return {
        gameName: cleanLobbyPlayerLine(item?.gameName || ''),
        tagLine: String(item?.tagLine || regionCfg.defaultTag).trim()
      };
    })
    .filter((p) => p.gameName);

  const results = await mapConcurrent(normalizedList, 4, async (p) => {
    try {
      const prof = await lookupPlayerProfile(db, {
        region: regionCfg.region,
        gameName: p.gameName,
        tagLine: p.tagLine,
        fetchImpl
      });
      const avgP = prof.recentStats?.avgPlace ?? 4.5;
      const top4 = prof.recentStats?.top4Rate ?? 50;
      const winR = prof.recentStats?.winRate ?? 0;
      const threatLevel = prof.otpComp || (prof.recentStats?.sampleSize > 0 && (avgP <= 3.75 || top4 >= 62))
        ? 'high'
        : (avgP <= 4.3 ? 'medium' : 'normal');
      return {
        found: true,
        riotId: prof.riotId,
        gameName: prof.gameName,
        tagLine: prof.tagLine,
        tier: prof.tier,
        rankLabel: prof.rankLabel,
        rankShortBadge: prof.rankShortBadge,
        summonerIconUrl: prof.summonerIconUrl || null,
        games: prof.seasonStats.games,
        recentGames: prof.recentStats?.sampleSize || 0,
        avgPlace: avgP,
        top4Rate: top4,
        winRate: winR,
        otpCompId: prof.otpComp?.id || null,
        otpCompTitle: prof.otpComp?.title || null,
        topUnits: (prof.topUnits || []).filter((u) => u.isCurrentSet).slice(0, 3),
        threatLevel,
        source: prof.source
      };
    } catch {
      return {
        found: false,
        riotId: `${p.gameName}#${p.tagLine}`,
        gameName: p.gameName,
        tagLine: p.tagLine,
        tier: 'UNRANKED',
        rankLabel: 'Chưa có dữ liệu',
        rankShortBadge: '—',
        summonerIconUrl: null,
        games: 0,
        recentGames: 0,
        avgPlace: null,
        top4Rate: null,
        winRate: null,
        otpCompId: null,
        otpCompTitle: null,
        topUnits: [],
        threatLevel: 'normal',
        source: 'none'
      };
    }
  });

  const cleanPlayers = results.filter(Boolean);
  const compCounts = new Map();
  const unitCounts = new Map();
  for (const p of cleanPlayers) {
    if (p.otpCompTitle) {
      const arr = compCounts.get(p.otpCompTitle) || [];
      arr.push(p.riotId);
      compCounts.set(p.otpCompTitle, arr);
    }
    const seenU = new Set();
    for (const u of (p.topUnits || []).slice(0, 3)) {
      if (!u.nameVI || seenU.has(u.nameVI)) continue;
      seenU.add(u.nameVI);
      const arr = unitCounts.get(u.nameVI) || [];
      arr.push(p.riotId);
      unitCounts.set(u.nameVI, arr);
    }
  }

  const lobbyConflicts = [];
  for (const [label, ps] of compCounts.entries()) {
    if (ps.length >= 2) lobbyConflicts.push({ label, type: 'comp', players: ps });
  }
  for (const [label, ps] of unitCounts.entries()) {
    if (ps.length >= 2) lobbyConflicts.push({ label, type: 'unit', players: ps });
  }
  lobbyConflicts.sort((a, b) => b.players.length - a.players.length || (a.type === 'comp' ? -1 : 1));

  return {
    region: regionCfg.region,
    scoutedAt: new Date().toISOString(),
    lobbyConflicts: lobbyConflicts.slice(0, 6),
    players: cleanPlayers
  };
}

export function getRecentLookups(db, limit = 8) {
  const rows = db.prepare(`
    SELECT region, game_name, tag_line, tier, rank_div, lp, avg_place, top4_rate, win_rate, games, fetched_at
    FROM player_profiles_cache
    ORDER BY fetched_at DESC
    LIMIT ?
  `).all(Math.min(20, Math.max(1, Number(limit) || 8)));

  return rows.map((r) => ({
    region: r.region,
    gameName: r.game_name,
    tagLine: r.tag_line,
    riotId: `${r.game_name}#${r.tag_line}`,
    tier: r.tier,
    rankLabel: formatRankBadge(r.tier, r.rank_div, r.lp).label,
    rankShortBadge: formatRankBadge(r.tier, r.rank_div, r.lp).shortBadge,
    lp: r.lp,
    avgPlace: r.avg_place,
    top4Rate: r.top4_rate,
    winRate: r.win_rate,
    games: r.games,
    fetchedAt: r.fetched_at
  }));
}
