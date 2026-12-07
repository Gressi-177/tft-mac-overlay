import fs from 'node:fs';
import path from 'node:path';
import { REPO_ROOT } from './db.mjs';
import { getFullMetaDatabase, invalidateMetaBundleCache } from './metaService.mjs';
import { buildTFTAcademySeedPayload } from './tftAcademyNormalizer.mjs';

function cleanHTML(raw) {
  return String(raw || '').replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim();
}

function calcPlaces(places) {
  if (!Array.isArray(places) || places.length < 8) {
    return { avg: 4.5, win: 12.5, top4: 50.0, count: 0 };
  }
  const p8 = places.slice(0, 8).map((x) => Number(x || 0));
  const tot = p8.reduce((a, b) => a + b, 0);
  if (tot <= 0) return { avg: 4.5, win: 12.5, top4: 50.0, count: 0 };
  let weighted = 0;
  for (let i = 0; i < 8; i++) weighted += (i + 1) * p8[i];
  return {
    avg: Math.round((weighted / tot) * 100) / 100,
    win: Math.round((p8[0] / tot) * 1000) / 10,
    top4: Math.round((p8.slice(0, 4).reduce((a, b) => a + b, 0) / tot) * 1000) / 10,
    count: tot
  };
}

function tierFromAvg(avg) {
  if (avg <= 4.08) return 'S';
  if (avg <= 4.32) return 'A';
  if (avg <= 4.55) return 'B';
  if (avg <= 4.80) return 'C';
  return 'D';
}

function loadSeedFallback() {
  try {
    const seedPath = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'seed_snapshot.json');
    if (fs.existsSync(seedPath)) {
      return JSON.parse(fs.readFileSync(seedPath, 'utf8'));
    }
  } catch { /* ignore */ }
  return null;
}

export async function syncLiveMetaToDisk(db, { fetchImpl = globalThis.fetch, targetFile = null } = {}) {
  const destPath = targetFile || db?.liveSnapshotPath;
  if (!destPath) return { ok: false, reason: 'no_disk_target' };

  const fetchJSON = async (url) => {
    const res = await fetchImpl(url, { signal: AbortSignal.timeout(20_000) });
    if (!res.ok) throw new Error(`HTTP ${res.status} for ${url}`);
    return res.json();
  };

  const clusterRoot = await fetchJSON('https://api-hc.metatft.com/tft-comps-api/latest_cluster_info');
  const seedFallback = loadSeedFallback();
  const detectedSet = clusterRoot?.tft_set || seedFallback?.tftSet || 'TFTSet19';

  const [viJson, enJson, unitStatsJson, itemStatsJson, unitItemsJson, compsStatsJson, augTiersJson, compBuildsJson] = await Promise.all([
    fetchJSON(`https://data.metatft.com/lookups/${detectedSet}_latest_vi_vn.json`),
    fetchJSON(`https://data.metatft.com/lookups/${detectedSet}_latest_en_us.json`),
    fetchJSON('https://api-hc.metatft.com/tft-stat-api/units?queue=1100&patch=current&days=2&rank=CHALLENGER,DIAMOND,EMERALD,GRANDMASTER,MASTER,PLATINUM&permit_filter_adjustment=true'),
    fetchJSON('https://api-hc.metatft.com/tft-stat-api/items?queue=1100&patch=current&days=2&rank=CHALLENGER,DIAMOND,EMERALD,GRANDMASTER,MASTER,PLATINUM&permit_filter_adjustment=true'),
    fetchJSON('https://api-hc.metatft.com/tft-comps-api/unit_items_processed'),
    fetchJSON('https://api-hc.metatft.com/tft-comps-api/comps_stats?queue=1100'),
    fetchJSON('https://api-hc.metatft.com/tft-stat-api/augments_tiers'),
    fetchJSON('https://api-hc.metatft.com/tft-comps-api/comp_builds').catch(() => ({ results: {} }))
  ]);

  const viUnitsMap = new Map((viJson?.units || []).map((u) => [u.apiName, u]));
  const enUnitsMap = new Map((enJson?.units || []).map((u) => [u.apiName, u]));
  const viItemsMap = new Map((viJson?.items || []).map((i) => [i.apiName, i]));
  const enItemsMap = new Map((enJson?.items || []).map((i) => [i.apiName, i]));
  const enAugsMap = new Map((enJson?.augments || []).map((a) => [a.apiName, a]));
  const viTraitsNameMap = new Map((viJson?.traits || []).map((t) => [t.apiName, t.name]));

  const uStatMap = new Map();
  for (const r of unitStatsJson?.results || []) {
    if (r?.unit && Array.isArray(r.places)) uStatMap.set(r.unit, calcPlaces(r.places));
  }
  const iStatMap = new Map();
  for (const r of itemStatsJson?.results || []) {
    if (r?.itemName && Array.isArray(r.places)) iStatMap.set(r.itemName, calcPlaces(r.places));
  }

  const uItemsDict = unitItemsJson?.units || {};
  const itemHoldersRaw = new Map();
  for (const [uApi, uObj] of Object.entries(uItemsDict)) {
    const uInfo = viUnitsMap.get(uApi);
    if (!uInfo?.name) continue;
    const uCnt = Number(uObj?.count || 0);
    for (const [idx, entry] of (uObj?.items || []).slice(0, 6).entries()) {
      if (!entry?.itemName) continue;
      if (!itemHoldersRaw.has(entry.itemName)) itemHoldersRaw.set(entry.itemName, []);
      itemHoldersRaw.get(entry.itemName).push({ rank: idx, count: uCnt, nameVI: uInfo.name });
    }
  }

  const maxUnitMatches = Math.max(1, ...Array.from(uStatMap.values()).map((x) => x.count * 2));
  const units = [];
  for (const [api, u] of viUnitsMap.entries()) {
    if (!u.shopUnit && !u.unlock) continue;
    const eu = enUnitsMap.get(api) || {};
    const st = uStatMap.get(api) || { avg: 4.5, win: 12.5, top4: 50.0, count: 0 };
    const uiObj = uItemsDict[api] || {};
    const pickVal = typeof uiObj.pick === 'number' ? uiObj.pick : st.count / maxUnitMatches;
    const rawItems = uiObj.items || [];
    const bestItemsVI = rawItems.map((e) => viItemsMap.get(e?.itemName)?.name).filter(Boolean).slice(0, 5);

    const itemDeltas = [];
    for (const entry of rawItems.slice(0, 10)) {
      const itApi = entry?.itemName;
      const itNameVI = viItemsMap.get(itApi)?.name;
      if (!itApi || !itNameVI || itApi.toLowerCase().includes('radiant')) continue;
      let itemAvg = null;
      if (Array.isArray(entry.places)) {
        const calc = calcPlaces(entry.places);
        if (calc.count >= 50) itemAvg = calc.avg;
      } else if (typeof entry.avg === 'number') {
        itemAvg = Math.round(entry.avg * 100) / 100;
      }
      if (itemAvg === null) continue;
      itemDeltas.push({
        nameVI: itNameVI,
        avgPlacement: itemAvg,
        delta: Math.round((itemAvg - st.avg) * 100) / 100
      });
    }
    itemDeltas.sort((a, b) => a.delta - b.delta);

    let unlockVI = null;
    if (u.unlock) {
      if (u.unlock.manual_conditions) unlockVI = cleanHTML(u.unlock.manual_conditions);
      else if (Array.isArray(u.unlock.conditions)) {
        const j = u.unlock.conditions.map((c) => c?.text).filter(Boolean).join('; ');
        if (j) unlockVI = cleanHTML(j);
      }
    }

    units.push({
      apiName: api,
      nameVI: u.name || api,
      nameEN: eu.name || u.en_name || '',
      cost: u.cost || 1,
      code: u.code || '',
      role: u.role || 'caster',
      traitsVI: u.traits || [],
      unlockVI,
      unlockLevel: u.unlock?.levelRequired ?? null,
      tier: st.count >= 200 ? tierFromAvg(st.avg) : 'B',
      avgPlacement: st.avg,
      winRate: st.win,
      top4Rate: st.top4,
      pickRate: Math.round(pickVal * 1000) / 10,
      gamesCount: st.count,
      bestItemsVI,
      itemDeltas: itemDeltas.slice(0, 8)
    });
  }
  units.sort((a, b) => a.avgPlacement - b.avgPlacement || b.cost - a.cost);

  const items = [];
  for (const [api, it] of viItemsMap.entries()) {
    if (api.includes('Component') || !it?.name) continue;
    const st = iStatMap.get(api) || { avg: 4.5, win: 12.5, top4: 50.0, count: 0 };
    const compApis = it.composition || [];
    if (st.count < 50 && !compApis.length) continue;
    const compVI = compApis.map((ca) => viItemsMap.get(ca)?.name).filter(Boolean);
    const lowApi = api.toLowerCase();
    const cat = (lowApi.includes('emblem') || it.name.toLowerCase().startsWith('ấn '))
      ? 'Ấn Tộc Hệ'
      : (lowApi.includes('radiant') || it.name.toLowerCase().includes('ánh sáng'))
        ? 'Ánh Sáng'
        : (compVI.length ? 'Trang Bị Ghép' : 'Tạo Tác / Đặc Biệt');

    const holders = [];
    for (const h of (itemHoldersRaw.get(api) || []).sort((a, b) => a.rank - b.rank || b.count - a.count)) {
      if (!holders.includes(h.nameVI)) {
        holders.push(h.nameVI);
        if (holders.length >= 4) break;
      }
    }

    items.push({
      apiName: api,
      nameVI: it.name,
      nameEN: enItemsMap.get(api)?.name || '',
      category: cat,
      compositionVI: compVI,
      descVI: cleanHTML(it.desc || ''),
      tier: st.count >= 100 ? tierFromAvg(st.avg) : 'B',
      avgPlacement: st.avg,
      winRate: st.win,
      top4Rate: st.top4,
      gamesCount: st.count,
      topHoldersVI: holders
    });
  }
  items.sort((a, b) => a.avgPlacement - b.avgPlacement || b.gamesCount - a.gamesCount);

  const augTierMap = new Map();
  for (const grp of augTiersJson?.content?.content?.tierList || []) {
    for (const it of grp?.content || []) {
      if (it?.id) augTierMap.set(it.id, grp.label || 'B');
    }
  }
  const seenAug = new Set();
  const augments = [];
  for (const a of viJson?.augments || []) {
    if (!a?.apiName || seenAug.has(a.apiName)) continue;
    seenAug.add(a.apiName);
    const ea = enAugsMap.get(a.apiName) || {};
    augments.push({
      apiName: a.apiName,
      nameVI: a.name || a.apiName,
      nameEN: ea.name || '',
      rarity: a.rarity || 'Gold',
      tier: augTierMap.get(a.apiName) || 'B',
      rounds: a.rounds || [],
      descVI: cleanHTML(a.desc || ''),
      tags: [...(a.manual_tags || []), ...(a.associatedTraits || [])]
    });
  }

  const traits = (viJson?.traits || [])
    .map((t) => {
      const bps = Array.from(new Set((t.effects || []).map((e) => e?.minUnits).filter((n) => n > 0))).sort((a, b) => a - b);
      if (!bps.length) return null;
      return {
        apiName: t.apiName,
        nameVI: t.name || t.apiName,
        descVI: cleanHTML(t.desc || ''),
        breakpoints: bps,
        isUnique: String(t.apiName).includes('_UniqueTrait')
      };
    })
    .filter(Boolean);

  const cStatMap = new Map();
  let totalLobbyEntries = 1;
  for (const r of compsStatsJson?.results || []) {
    const cid = String(r?.cluster || '');
    const pls = r?.places || [];
    if (!cid && pls.length) totalLobbyEntries = Math.max(1, Number(pls[0] || 1));
    else if (cid) cStatMap.set(cid, calcPlaces(pls));
  }

  const fallbackStepsById = new Map((seedFallback?.comps || []).map((c) => [c.id, c.steps]));
  const fallbackCarriesById = new Map((seedFallback?.comps || []).map((c) => [c.id, c.carries]));
  const compBuildsDict = compBuildsJson?.results || {};
  const comps = [];

  for (const c of clusterRoot?.cluster_info?.cluster_details?.clusters || []) {
    const cid = String(c?.Cluster ?? '');
    if (!cid) continue;
    const uApis = String(c?.units_string || '').split(',').map((s) => s.trim()).filter((a) => viUnitsMap.has(a));
    if (!uApis.length) continue;
    const st = cStatMap.get(cid) || { avg: 4.5, win: 12.5, top4: 50.0, count: 0 };
    if (st.count < 3000) continue;

    const pick = Math.round((st.count / Math.max(1, totalLobbyEntries / 8)) * 10000) / 100;
    const titleParts = (c.name || []).map((p) => {
      if (p.type === 'unit' && viUnitsMap.get(p.name)?.name) return viUnitsMap.get(p.name).name;
      if (viTraitsNameMap.has(p.name)) return viTraitsNameMap.get(p.name);
      return String(p.name || '').replace(/^DA_/, '').replace(/_HeroAugment/, ' (Lõi Anh Hùng)').replace(/19/g, '').replace(/_/g, ' ');
    }).filter(Boolean);

    let carries = [];
    const cbBuilds = compBuildsDict[cid]?.builds || [];
    const seenCarry = new Set();
    for (const b of cbBuilds) {
      if (!b?.unit || !Array.isArray(b.buildName) || b.buildName.length !== 3 || (b.count || 0) < 80) continue;
      if (seenCarry.has(b.unit)) continue;
      const uName = viUnitsMap.get(b.unit)?.name;
      if (!uName) continue;
      seenCarry.add(b.unit);
      carries.push({
        unitApi: b.unit,
        unitNameVI: uName,
        itemsVI: b.buildName.map((ia) => viItemsMap.get(ia)?.name).filter(Boolean)
      });
      if (carries.length >= 3) break;
    }
    if (!carries.length && fallbackCarriesById.has(cid)) carries = fallbackCarriesById.get(cid);

    const orderedApis = uApis.slice(0, 10).sort((a, b) => ((viUnitsMap.get(a)?.cost || 1) - (viUnitsMap.get(b)?.cost || 1)) || String(viUnitsMap.get(a)?.name || '').localeCompare(String(viUnitsMap.get(b)?.name || '')));
    const unitLabels = orderedApis.map((a) => `${viUnitsMap.get(a)?.name || a} (${viUnitsMap.get(a)?.cost || 1}v)`);
    let tpCode = '02';
    for (let i = 0; i < 10; i++) {
      const code = i < orderedApis.length ? viUnitsMap.get(orderedApis[i])?.code : null;
      tpCode += code ? String(code).toLowerCase().padStart(3, '0') : '000';
    }
    tpCode += detectedSet;

    const highCost = orderedApis.filter((a) => (viUnitsMap.get(a)?.cost || 1) >= 5).length;
    const lowCost = orderedApis.filter((a) => (viUnitsMap.get(a)?.cost || 1) <= 2).length;
    const mid3Cost = orderedApis.filter((a) => (viUnitsMap.get(a)?.cost || 1) === 3).length;
    const style = highCost >= 3 ? 'Fast 9' : (lowCost >= 4 ? 'Reroll Cấp 6' : (mid3Cost >= 4 ? 'Reroll Cấp 7' : 'Fast 8'));
    const tier = st.avg <= 4.18 ? 'S' : (st.avg <= 4.36 ? 'A' : (st.avg <= 4.52 ? 'B' : 'C'));

    const steps = fallbackStepsById.get(cid) || [
      { targetLevel: 4, title: 'Cấp 4', stageHint: '2-1 → 2-4', levelAction: '2-1 đẩy lên Cấp 4', rollAction: '🚫 CẤM ROLL • Tích 10v', rollTone: 'hold', unitApis: orderedApis.slice(0, 4), checklist: ['Ghép đồ sớm giữ máu đầu trận.'] },
      { targetLevel: 6, title: 'Cấp 6', stageHint: '3-2 → 3-6', levelAction: '3-2 lên Cấp 6', rollAction: style === 'Reroll Cấp 6' ? '♻️ Slow-roll trên 50v kiếm 3★' : '🚫 CẤM ROLL • Giữ ≥ 50v', rollTone: style === 'Reroll Cấp 6' ? 'slow' : 'hold', unitApis: orderedApis.slice(0, 6), checklist: ['Giữ lợi tức 50 vàng.'] },
      { targetLevel: 8, title: 'Cấp 8', stageHint: '4-2+', levelAction: '4-2 lên Cấp 8', rollAction: '🔥 Xả vàng roll nâng chủ lực 2★', rollTone: 'allin', unitApis: orderedApis, checklist: ['Hoàn thiện khung chủ lực lên 2★.'] }
    ];

    comps.push({
      id: cid,
      title: titleParts.length ? titleParts.join(' ') : unitLabels.slice(-2).join(' / '),
      tier,
      avgPlacement: st.avg,
      winRate: st.win,
      top4Rate: st.top4,
      pickRate: pick,
      gamesCount: st.count,
      style,
      unitsVI: unitLabels,
      unitApis: orderedApis,
      carries,
      teamCode: tpCode,
      steps
    });
  }
  comps.sort((a, b) => a.avgPlacement - b.avgPlacement);

  const snapshot = {
    tftSet: detectedSet,
    syncedAtISO: new Date().toISOString(),
    totalMatchesAnalyzed: Math.floor(totalLobbyEntries / 8),
    units,
    items,
    augments,
    traits,
    comps
  };

  fs.mkdirSync(path.dirname(destPath), { recursive: true });
  const tmpPath = `${destPath}.tmp`;
  fs.writeFileSync(tmpPath, JSON.stringify(snapshot));
  fs.renameSync(tmpPath, destPath);

  // Non-fatal concurrent refresh of TFTAcademy Set intelligence (12s timeout)
  try {
    const setDigits = String(detectedSet || '19').replace(/\D/g, '') || '19';
    const fetchTA = async (url) => {
      const r = await fetchImpl(url, {
        headers: { 'User-Agent': 'TFTOverlay/5.4', Accept: 'application/json' },
        signal: AbortSignal.timeout(12_000)
      });
      return r.ok ? r.json() : null;
    };
    const [compsData, augmentsData, itemsData, championsData] = await Promise.all([
      fetchTA(`https://tftacademy.com/api/tierlist/comps?set=${setDigits}`).catch(() => null),
      fetchTA(`https://tftacademy.com/api/tierlist/augments?set=${setDigits}`).catch(() => null),
      fetchTA(`https://tftacademy.com/api/tierlist/items?set=${setDigits}`).catch(() => null),
      fetchTA(`https://tftacademy.com/api/assets/champions?set=${setDigits}`).catch(() => null)
    ]);
    if (compsData || augmentsData || itemsData || championsData) {
      const taPayload = buildTFTAcademySeedPayload({
        seedSnapshot: snapshot,
        compsData,
        augmentsData,
        itemsData,
        championsData
      });
      const taDest = path.join(path.dirname(destPath), 'tftacademy_live.json');
      const taTmp = `${taDest}.tmp`;
      fs.writeFileSync(taTmp, JSON.stringify(taPayload));
      fs.renameSync(taTmp, taDest);
    }
  } catch { /* fallback seamlessly to bundled tftacademy_seed.json */ }

  invalidateMetaBundleCache();
  getFullMetaDatabase(db);

  return {
    ok: true,
    tftSet: detectedSet,
    syncedAtISO: snapshot.syncedAtISO,
    compsCount: comps.length,
    unitsCount: units.length
  };
}

export function startBackgroundMetaSync(db, intervalMs = 2 * 3600 * 1000) {
  let stopped = false;

  const initialDelay = setTimeout(() => {
    if (stopped) return;
    syncLiveMetaToDisk(db).catch((err) => {
      console.warn('[LiveMetaWorker] Background initial sync skipped:', err?.message || err);
    });
  }, 15_000);
  if (typeof initialDelay.unref === 'function') initialDelay.unref();

  const timer = setInterval(() => {
    if (stopped) return;
    syncLiveMetaToDisk(db).catch((err) => {
      console.warn('[LiveMetaWorker] Background periodic sync skipped:', err?.message || err);
    });
  }, intervalMs);
  if (typeof timer.unref === 'function') timer.unref();

  return {
    stop() {
      if (stopped) return;
      stopped = true;
      clearTimeout(initialDelay);
      clearInterval(timer);
    }
  };
}
