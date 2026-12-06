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
const PROFILE_SCHEMA_VER = 2;
const RIOT_CONFIG_KEY = 'riot_api_config';
const RIOT_TXT_KEY = 'riot_txt_token';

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
  for (const it of [...(meta.items || []), ...(meta.artifacts || [])]) {
    if (it.apiName && !itemByLower.has(String(it.apiName).toLowerCase())) {
      itemByLower.set(String(it.apiName).toLowerCase(), it);
    }
  }
  const traitByNameVI = new Map();
  for (const t of meta.traits || []) {
    if (t.nameVI) traitByNameVI.set(t.nameVI, t);
  }
  return { meta, unitByLower, itemByLower, traitByNameVI };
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

function enrichMatchesAndComputeGPI(rawMatches, db, playerMeta) {
  const { meta, unitByLower, itemByLower, traitByNameVI } = buildMetaLookup(db);
  const recent = (rawMatches || []).slice(0, 20);
  const placementDist = [0, 0, 0, 0, 0, 0, 0, 0];

  const unitCounts = new Map();
  const carryCounts = new Map();
  const compCounts = new Map();

  let totalLevel = 0;
  let lv8PlusCount = 0;
  let totalLastRound = 0;
  let twoThreeStarSum = 0;
  let carryFullItemsCount = 0;
  let totalPlacementSum = 0;
  let top4Count = 0;
  let winCount = 0;

  const enrichedMatches = recent.map((m) => {
    const info = m.info || {};
    const placement = Math.min(8, Math.max(1, Number(info.placement || m.placement || 4)));
    placementDist[placement - 1] += 1;
    totalPlacementSum += placement;
    if (placement <= 4) top4Count += 1;
    if (placement === 1) winCount += 1;

    const level = Number(info.level || 8);
    totalLevel += level;
    if (level >= 8) lv8PlusCount += 1;
    const lastRound = Number(info.lastRound || 30);
    totalLastRound += lastRound;

    const units = mapRawUnits(info.units, unitByLower, itemByLower);
    let matchTwoThreeStars = 0;
    let maxUnitItems = 0;
    const myCarryNames = new Set();

    for (const u of units) {
      if (u.tier >= 2) matchTwoThreeStars += 1;
      if (u.items.length > maxUnitItems) maxUnitItems = u.items.length;

      const uKey = String(u.apiName).toLowerCase();
      const prev = unitCounts.get(uKey) || { ...u, games: 0, top4: 0, wins: 0, placeSum: 0 };
      prev.games += 1;
      prev.placeSum += placement;
      if (placement <= 4) prev.top4 += 1;
      if (placement === 1) prev.wins += 1;
      unitCounts.set(uKey, prev);

      if (u.items.length >= 2 || (u.cost >= 4 && u.items.length >= 1)) {
        if (u.cost >= 3 || u.items.length >= 2) myCarryNames.add(u.nameVI);
        const cPrev = carryCounts.get(uKey) || { ...u, games: 0, top4: 0, wins: 0, placeSum: 0 };
        cPrev.games += 1;
        cPrev.placeSum += placement;
        if (placement <= 4) cPrev.top4 += 1;
        if (placement === 1) cPrev.wins += 1;
        carryCounts.set(uKey, cPrev);
      }
    }

    twoThreeStarSum += matchTwoThreeStars;
    if (maxUnitItems >= 3) carryFullItemsCount += 1;

    const activeTraits = computeMatchActiveTraits(units, traitByNameVI);
    const { matchedComp, teamCode, builderPayload, deepLink } = encodeBoardSlotsAndComp(units, meta.comps);
    if (matchedComp) {
      const prevC = compCounts.get(matchedComp.id) || { ...matchedComp, games: 0, top4: 0, wins: 0, placeSum: 0 };
      prevC.games += 1;
      prevC.placeSum += placement;
      if (placement <= 4) prevC.top4 += 1;
      if (placement === 1) prevC.wins += 1;
      compCounts.set(matchedComp.id, prevC);
    }

    const participants = (Array.isArray(m.participants) ? m.participants : []).map((p) => {
      const pUnits = mapRawUnits(p.units, unitByLower, itemByLower);
      const pTraits = computeMatchActiveTraits(pUnits, traitByNameVI).slice(0, 4);
      const pEncoded = encodeBoardSlotsAndComp(pUnits, meta.comps);
      const pName = p.riotIdGameName
        ? (p.riotIdTagline ? `${p.riotIdGameName}#${p.riotIdTagline}` : p.riotIdGameName)
        : (p.riotId || `Nhà #${p.placement || '?'}`);
      const contestedUnitsVI = p.isMe
        ? []
        : Array.from(new Set(pUnits.filter((pu) => myCarryNames.has(pu.nameVI) && pu.tier >= 2).map((pu) => pu.nameVI)));
      return {
        placement: Number(p.placement || 4),
        riotId: pName,
        isMe: Boolean(p.isMe),
        level: Number(p.level || 8),
        lastRound: Number(p.lastRound || 30),
        playersEliminated: Number(p.playersEliminated || 0),
        totalDamage: Number(p.totalDamage || 0),
        compTitle: pEncoded.matchedComp?.title || (pUnits[0] ? `Bài ${pUnits[0].nameVI}` : 'Đội hình'),
        activeTraits: pTraits,
        contestedUnitsVI,
        units: pUnits
      };
    }).sort((a, b) => a.placement - b.placement);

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
      playersEliminated: Number(info.playersEliminated || 0),
      totalDamage: Number(info.totalDamageToPlayers || 0),
      compTitle: matchedComp?.title || (units[0] ? `Bài ${units[0].nameVI}` : 'Đội hình linh hoạt'),
      compId: matchedComp?.id || null,
      activeTraits,
      teamCode,
      builderPayload,
      deepLink,
      units,
      participants
    };
  });

  const sampleGames = enrichedMatches.length || 1;
  const recentAvgPlace = enrichedMatches.length ? Math.round((totalPlacementSum / sampleGames) * 100) / 100 : (playerMeta.seasonAvgPlace || 4.5);
  const recentTop4Rate = enrichedMatches.length ? Math.round((top4Count / sampleGames) * 1000) / 10 : (playerMeta.seasonTop4Rate || 50);
  const recentWinRate = enrichedMatches.length ? Math.round((winCount / sampleGames) * 1000) / 10 : (playerMeta.seasonWinRate || 12.5);

  const mapUnitStats = (arr) => Array.from(arr.values())
    .sort((a, b) => b.games - a.games || (a.placeSum / a.games) - (b.placeSum / b.games))
    .slice(0, 6)
    .map((u) => ({
      apiName: u.apiName,
      nameVI: u.nameVI,
      cost: u.cost,
      iconUrl: u.iconUrl,
      games: u.games,
      avgPlace: Math.round((u.placeSum / u.games) * 100) / 100,
      top4Rate: Math.round((u.top4 / u.games) * 1000) / 10,
      winRate: Math.round((u.wins / u.games) * 1000) / 10,
      isCurrentSet: u.isCurrentSet
    }));

  const topUnits = mapUnitStats(unitCounts);
  const carryUnits = mapUnitStats(carryCounts);

  const topComps = Array.from(compCounts.values())
    .sort((a, b) => b.games - a.games || (a.placeSum / a.games) - (b.placeSum / b.games))
    .slice(0, 4)
    .map((c) => ({
      id: c.id,
      title: c.title,
      tier: c.tier,
      games: c.games,
      pctOfRecent: Math.round((c.games / sampleGames) * 100),
      avgPlace: Math.round((c.placeSum / c.games) * 100) / 100,
      top4Rate: Math.round((c.top4 / c.games) * 1000) / 10
    }));

  const otpComp = topComps[0] && (topComps[0].games >= 3 || topComps[0].pctOfRecent >= 30) ? topComps[0] : null;

  // Real 5-Axis GPI computed directly from player's recent matches
  const clamp = (v) => Math.max(20, Math.min(99, Math.round(v)));
  const avgLv = enrichedMatches.length ? totalLevel / sampleGames : 8.0;
  const lv8Ratio = enrichedMatches.length ? lv8PlusCount / sampleGames : 0.6;
  const avgStars = enrichedMatches.length ? twoThreeStarSum / sampleGames : 5.0;
  const itemRatio = enrichedMatches.length ? carryFullItemsCount / sampleGames : 0.7;
  const avgRound = enrichedMatches.length ? totalLastRound / sampleGames : 30;

  const gpi = {
    economy: clamp(45 + lv8Ratio * 42 + Math.max(0, avgLv - 7.5) * 10),
    tempo: clamp(40 + (recentTop4Rate / 100) * 48 + (recentWinRate / 100) * 12),
    itemization: clamp(42 + itemRatio * 45 + (5.2 - Math.min(5.2, recentAvgPlace)) * 8),
    upgrade: clamp(38 + Math.min(8, avgStars) * 6.5 + (recentWinRate / 100) * 14),
    survivability: clamp(35 + Math.min(38, avgRound) * 1.15 + (recentTop4Rate / 100) * 20)
  };

  const insightsVI = [];
  if (otpComp) {
    insightsVI.push(`🎯 Có xu hướng đánh tủ bài "${otpComp.title}" (${otpComp.games}/${enrichedMatches.length} trận gần nhất · TB #${otpComp.avgPlace}).`);
  } else if (topComps.length >= 2) {
    insightsVI.push(`🧭 Lối chơi linh hoạt đa bài (${topComps.slice(0, 3).map((c) => c.title).join(' · ')}).`);
  }
  if (enrichedMatches.length) {
    insightsVI.push(`📊 Phong độ ${enrichedMatches.length} trận gần nhất: Hạng TB #${recentAvgPlace} • Top 4 ${recentTop4Rate}% • Vô địch ${recentWinRate}%.`);
    if (gpi.economy >= 80) {
      insightsVI.push(`💰 Giữ kinh tế rất chắc (${Math.round(lv8Ratio * 100)}% trận chạm Cấp 8–9, trung bình Lv.${avgLv.toFixed(1)}).`);
    } else if (gpi.economy < 65) {
      insightsVI.push(`⚠️ Nhịp lên cấp hơi chậm (TB Lv.${avgLv.toFixed(1)}) — chú ý mốc lãi kép Stage 3 và tránh xả cạn vàng quá sớm.`);
    }
    if (gpi.itemization < 68) {
      insightsVI.push(`⚔️ Chủ lực đôi khi chưa đủ 3 món chuẩn hoàn chỉnh — tận dụng nút Soi Δ trang bị trước khi ghép.`);
    }
  }

  return {
    enrichedMatches,
    placementDist,
    recentStats: {
      sampleSize: enrichedMatches.length,
      avgPlace: recentAvgPlace,
      top4Rate: recentTop4Rate,
      winRate: recentWinRate
    },
    topUnits,
    carryUnits,
    topComps,
    otpComp,
    gpi,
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
      avgPlace: 4.2,
      top4Rate: totalGames ? Math.round((wins / totalGames) * 1000) / 10 : 50,
      winRate: totalGames ? Math.round((wins / Math.max(1, totalGames * 3)) * 1000) / 10 : 12.5
    },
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

async function fetchPlayerViaPublicTracker(regionCfg, gameName, tagLine, fetchImpl) {
  const url = `https://tactics.tools/player/${encodeURIComponent(regionCfg.trackerSlug)}/${encodeURIComponent(gameName)}/${encodeURIComponent(tagLine)}`;
  const nd = await fetchNextDataJSON(url, fetchImpl);
  const pp = nd?.props?.pageProps || {};
  const init = pp.initialData || {};
  const pInfo = init.playerInfo;
  if (!pInfo || !pInfo.puuid) {
    const err = new Error('PLAYER_NOT_FOUND');
    err.status = 404;
    throw err;
  }

  const rankedLeague = Array.isArray(pInfo.rankedLeague) ? pInfo.rankedLeague : [];
  const { tier, rankDiv } = splitRankedTier(rankedLeague[0]);
  const lp = Number(rankedLeague[1] || 0);
  const sStat = init.queueSeasonStats?.['1100'] || init.seasonStats || {};
  const games = Number(sStat.games || 0);

  return {
    source: 'Live Tracker Engine',
    puuid: pInfo.puuid,
    gameName: pInfo.name || gameName,
    tagLine: pInfo.tag || tagLine,
    profileIconId: Number(pInfo.profileIconId || 29),
    tier,
    rankDiv,
    lp,
    localRank: Array.isArray(pInfo.localRank) ? { rank: pInfo.localRank[0], topPct: Math.round(pInfo.localRank[1] * 1000) / 10 } : null,
    globalRank: Array.isArray(pInfo.globalRank) ? { rank: pInfo.globalRank[0], topPct: Math.round(pInfo.globalRank[1] * 1000) / 10 } : null,
    seasonStats: {
      games,
      avgPlace: Number(sStat.avgPlace || 4.5),
      top4Rate: games ? Math.round((Number(sStat.top4 || 0) / games) * 1000) / 10 : 50,
      winRate: games ? Math.round((Number(sStat.win || 0) / games) * 1000) / 10 : 12.5
    },
    rankHistory: (init.rankHistory || []).slice(0, 20).map((row) => ({
      ts: Number(row[0] || 0),
      rankStr: String(row[1] || ''),
      lp: Number(row[2] || 0),
      games: Number(row[3] || 0)
    })),
    rawMatches: Array.isArray(init.matches) ? init.matches : []
  };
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
      return {
        rankNum: Number(e.num ?? i) + 1,
        region: regionCfg.region,
        gameName: e.playerName || '',
        tagLine: e.tag || regionCfg.defaultTag,
        tier,
        rankDiv,
        lp,
        rankLabel: formatRankBadge(tier, rankDiv, lp).label,
        games,
        top4,
        won,
        top4Rate: games ? Math.round((top4 / games) * 1000) / 10 : 0,
        winRate: games ? Math.round((won / games) * 1000) / 10 : 0,
        mostPlayedUnits: e.patchMostPlayedUnits || e.mostPlayedUnits || []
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
      games,
      top4: wins,
      won: 0,
      top4Rate: games ? Math.round((wins / games) * 1000) / 10 : 50,
      winRate: games ? Math.round((wins / Math.max(1, games * 3)) * 1000) / 10 : 12.5,
      mostPlayedUnits: []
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

export async function getRegionalLeaderboard(db, { region = 'VN2', limit = 60, forceRefresh = false, fetchImpl = globalThis.fetch } = {}) {
  const regionCfg = resolveRegionConfig(region);
  const clampedLimit = Math.max(10, Math.min(100, Number(limit) || 60));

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
      fetchLeaderboardViaPublicTracker(regionCfg, Math.max(60, clampedLimit), fetchImpl)
    ]);
    if (riotRes.status === 'fulfilled' && riotRes.value?.entries?.length) riotLb = riotRes.value;
    if (trackerRes.status === 'fulfilled' && trackerRes.value?.entries?.length) trackerLb = trackerRes.value;
  } else {
    trackerLb = await fetchLeaderboardViaPublicTracker(regionCfg, Math.max(60, clampedLimit), fetchImpl);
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
        mostPlayedUnits: (re.mostPlayedUnits?.length ? re.mostPlayedUnits : matchTe?.mostPlayedUnits) || []
      };
    });
    for (const te of trackerLb.entries || []) {
      if (mergedEntries.length >= Math.max(60, clampedLimit)) break;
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
  const entries = (rawLb.entries || []).map((e) => ({
    ...e,
    riotId: `${e.gameName}#${e.tagLine}`,
    topUnits: (e.mostPlayedUnits || []).slice(0, 4).map((api) => resolveUnitInfo(api, unitByLower))
  }));

  const payload = {
    schemaVer: PROFILE_SCHEMA_VER,
    region: regionCfg.region,
    regionLabelVI: regionCfg.labelVI,
    source: rawLb.source,
    date: rawLb.date,
    thresholds: rawLb.thresholds,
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
  if (riotKey) {
    try {
      rawProfile = await fetchPlayerViaRiot(regionCfg, parsed.gameName, resolvedTag, riotKey, fetchImpl);
    } catch { /* fallback smoothly to public tracker */ }
  }

  if (!rawProfile) {
    try {
      rawProfile = await fetchPlayerViaPublicTracker(regionCfg, parsed.gameName, resolvedTag, fetchImpl);
    } catch (err) {
      // Fall back to stale SQLite cache if live source fails temporarily
      const stale = db.prepare('SELECT payload_json FROM player_profiles_cache WHERE cache_key = ?').get(cacheKey);
      if (stale) {
        return { ...JSON.parse(stale.payload_json), cached: true, stale: true };
      }
      if (err.status === 404 || err.message === 'PLAYER_NOT_FOUND') {
        const notFound = new Error(`Không tìm thấy người chơi "${parsed.gameName}#${resolvedTag}" trên máy chủ ${regionCfg.region}. Kiểm tra lại đúng Tag # sau tên.`);
        notFound.status = 404;
        throw notFound;
      }
      throw err;
    }
  }

  const rankFmt = formatRankBadge(rawProfile.tier, rawProfile.rankDiv, rawProfile.lp);
  const analysis = enrichMatchesAndComputeGPI(rawProfile.rawMatches, db, {
    seasonAvgPlace: rawProfile.seasonStats?.avgPlace,
    seasonTop4Rate: rawProfile.seasonStats?.top4Rate,
    seasonWinRate: rawProfile.seasonStats?.winRate
  });

  const heroUnitApi = analysis.carryUnits?.[0]?.apiName || analysis.topUnits?.[0]?.apiName || 'DA_19_Ahri';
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
    localRank: rawProfile.localRank,
    globalRank: rawProfile.globalRank,
    seasonStats: {
      games: rawProfile.seasonStats?.games || analysis.enrichedMatches.length,
      avgPlace: Math.round((rawProfile.seasonStats?.avgPlace || analysis.recentStats.avgPlace) * 100) / 100,
      top4Rate: rawProfile.seasonStats?.top4Rate ?? analysis.recentStats.top4Rate,
      winRate: analysis.enrichedMatches.length ? analysis.recentStats.winRate : (rawProfile.seasonStats?.winRate ?? 12.5)
    },
    recentStats: analysis.recentStats,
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

export async function scoutLiveLobby(
  db,
  { region = 'VN2', players = [], fetchImpl = globalThis.fetch } = {}
) {
  const regionCfg = resolveRegionConfig(region);
  const normalizedList = (Array.isArray(players) ? players : [])
    .slice(0, 8)
    .map((item) => {
      if (typeof item === 'string') return parseRiotIdInput(item, regionCfg.defaultTag);
      return {
        gameName: String(item?.gameName || '').trim(),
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
      const threatLevel = prof.otpComp || avgP <= 3.75 || top4 >= 62 ? 'high' : (avgP <= 4.3 ? 'medium' : 'normal');
      return {
        found: true,
        riotId: prof.riotId,
        gameName: prof.gameName,
        tagLine: prof.tagLine,
        tier: prof.tier,
        rankLabel: prof.rankLabel,
        rankShortBadge: prof.rankShortBadge,
        games: prof.seasonStats.games,
        avgPlace: avgP,
        top4Rate: top4,
        otpCompId: prof.otpComp?.id || null,
        otpCompTitle: prof.otpComp?.title || null,
        topUnits: (prof.topUnits || []).slice(0, 3),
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
        games: 0,
        avgPlace: null,
        top4Rate: null,
        otpCompId: null,
        otpCompTitle: null,
        topUnits: [],
        threatLevel: 'normal',
        source: 'none'
      };
    }
  });

  return {
    region: regionCfg.region,
    scoutedAt: new Date().toISOString(),
    players: results.filter(Boolean)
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
