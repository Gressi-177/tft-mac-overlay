import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { REPO_ROOT } from './db.mjs';
import { CASHOUT_TABLES, loadSet19ExtrasFile, buildEarlyOpeners } from './set19Extras.mjs';

const COMPONENT_DEFS = [
  { apiName: 'DA_Component_BFSword', nameVI: 'Kiếm B.F.', shortLabel: 'Kiếm' },
  { apiName: 'DA_Component_RecurveBow', nameVI: 'Cung Gỗ', shortLabel: 'Cung' },
  { apiName: 'DA_Component_NeedlesslyLargeRod', nameVI: 'Gậy Quá Khổ', shortLabel: 'Gậy' },
  { apiName: 'DA_Component_TearOfTheGoddess', nameVI: 'Nước Mắt Nữ Thần', shortLabel: 'Nước Mắt' },
  { apiName: 'DA_Component_ChainVest', nameVI: 'Giáp Lưới', shortLabel: 'Giáp' },
  { apiName: 'DA_Component_NegatronCloak', nameVI: 'Áo Choàng Bạc', shortLabel: 'Áo Choàng' },
  { apiName: 'DA_Component_GiantsBelt', nameVI: 'Đai Khổng Lồ', shortLabel: 'Đai' },
  { apiName: 'DA_Component_SparringGloves', nameVI: 'Găng Đấu Tập', shortLabel: 'Găng' },
  { apiName: 'DA_Component_Spatula', nameVI: 'Xẻng Vàng', shortLabel: 'Xẻng' },
  { apiName: 'DA_Component_FryingPan', nameVI: 'Chảo Vàng', shortLabel: 'Chảo' }
];

const COMP_DEF_BY_NAME = new Map(COMPONENT_DEFS.map((c) => [c.nameVI, c]));

let cachedBundleHash = null;
let cachedBundlePayload = null;
const seededDbHashes = new WeakMap();

export function invalidateMetaBundleCache() {
  cachedBundleHash = null;
  cachedBundlePayload = null;
}

function unitIconUrl(apiName) {
  return `https://cdn.metatft.com/file/metatft/champions/${String(apiName).toLowerCase()}.png`;
}

function unitSplashUrl(apiName, width = 560) {
  return `https://cdn.metatft.com/cdn-cgi/image/width=${width},format=webp,quality=82/https://cdn.metatft.com/file/metatft/championsplashes/${String(apiName).toLowerCase()}.png`;
}

function traitIconUrl(apiName) {
  return `https://cdn.metatft.com/file/metatft/traits/${String(apiName).toLowerCase()}.png`;
}

function itemIconUrl(apiName) {
  return `https://cdn.metatft.com/file/metatft/items/${String(apiName).toLowerCase()}.png`;
}

function augmentIconUrl(apiName) {
  return `https://cdn.metatft.com/file/metatft/augments/${String(apiName).toLowerCase()}.png`;
}

/**
 * Strips unfilled Riot DataDragon template placeholders and orphaned season tags
 * so tooltips never display raw tokens like `{Augment.Variant...}`.
 */
function sanitizeGameDescVI(raw) {
  return String(raw || '')
    .replace(/\{[A-Za-z0-9_.]+\}/g, '')
    .replace(/\s*Tactician's Crown Bước Vào Arcane,?\s*2025/gi, '')
    .replace(/\s*Khi còn hơn Máu,/g, ' Khi còn >50% Máu,')
    .replace(/\s*Khi còn dưới Máu,/g, ' Khi còn <50% Máu,')
    .replace(/\s+\./g, '.')
    .replace(/\s{2,}/g, ' ')
    .trim();
}

const TREND_LABEL_VI = {
  stable: null,
  new: 'MỚI',
  rising: 'TĂNG ↑',
  falling: 'GIẢM ↓',
  situational_prismatic: 'ĐK ĐẶC BIỆT',
  situational_gold: 'LÕI VÀNG',
  situational_silver: 'LÕI BẠC'
};

const AUG_PRIORITY_VI = {
  ECON: 'Kinh tế',
  ITEMS: 'Trang bị',
  COMBAT: 'Giao tranh',
  EMBLEM: 'Ấn Tộc/Hệ',
  HERO: 'Lõi Anh Hùng'
};

function loadTFTAcademySeedStr(db = null) {
  try {
    if (db?.liveSnapshotPath) {
      const liveTA = path.join(path.dirname(db.liveSnapshotPath), 'tftacademy_live.json');
      if (fs.existsSync(liveTA)) {
        const txt = fs.readFileSync(liveTA, 'utf8');
        if (txt.length > 500) return txt;
      }
    }
  } catch { /* fallback */ }
  const seedTA = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'tftacademy_seed.json');
  if (fs.existsSync(seedTA)) return fs.readFileSync(seedTA, 'utf8');
  return '{}';
}

function matchAcademyGuide(title, unitApis, carryApis, guides) {
  const cu = new Set(unitApis || []);
  const cc = new Set(carryApis || []);
  if (!cu.size || !Array.isArray(guides) || !guides.length) return null;
  const compIsHero = String(title || '').toLowerCase().includes('lõi anh hùng');

  let bestScore = 0;
  let bestGuide = null;
  for (const g of guides) {
    const gu = new Set(g.finalUnitApis || []);
    const gc = new Set(g.carryApis || []);
    if (!gu.size) continue;
    const guideIsHero = (g.augmentPriority || []).includes('HERO');
    if (guideIsHero !== compIsHero) continue;

    let inter = 0;
    for (const a of cu) if (gu.has(a)) inter++;
    const union = cu.size + gu.size - inter;
    const jacc = union > 0 ? inter / union : 0;
    if (jacc < 0.35) continue;

    let carryInter = 0;
    for (const a of cc) if (gc.has(a)) carryInter++;
    const sharedCarry = carryInter > 0 || (g.mainChampionApi && cu.has(g.mainChampionApi));
    if (!sharedCarry) continue;

    const cOv = (cc.size && gc.size) ? carryInter / Math.max(1, Math.min(cc.size, gc.size)) : 0;
    const mainBonus = (g.mainChampionApi && cc.has(g.mainChampionApi)) ? 0.08 : 0;
    const score = jacc * 0.52 + cOv * 0.40 + mainBonus;
    if (score > bestScore) {
      bestScore = score;
      bestGuide = g;
    }
  }
  return bestScore >= 0.56 ? bestGuide : null;
}

function loadRawSnapshot(db = null) {
  const livePath = db?.liveSnapshotPath;
  if (livePath && fs.existsSync(livePath)) {
    try {
      const liveText = fs.readFileSync(livePath, 'utf8');
      if (liveText.length > 1000) return liveText;
    } catch { /* fallback to seed snapshot */ }
  }
  const snapPath = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'seed_snapshot.json');
  if (!fs.existsSync(snapPath)) return null;
  return fs.readFileSync(snapPath, 'utf8');
}

function loadCuratedPlaybooksFile() {
  const pbPath = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'curated_playbooks.json');
  if (!fs.existsSync(pbPath)) return null;
  return fs.readFileSync(pbPath, 'utf8');
}

function encodeTeamCodeFromUnitApis(unitApis, unitByApi, tftSet = 'TFTSet19') {
  const valid = (unitApis || [])
    .map((a) => unitByApi.get(a))
    .filter((u) => u && u.code)
    .slice(0, 10)
    .sort((a, b) => (a.cost || 1) - (b.cost || 1) || String(a.nameVI).localeCompare(String(b.nameVI)));
  let code = '02';
  for (let i = 0; i < 10; i++) {
    code += i < valid.length ? String(valid[i].code).toLowerCase().padStart(3, '0') : '000';
  }
  return code + tftSet;
}

function normalizeBaseTier(rawTier) {
  const t = String(rawTier || 'S').toUpperCase();
  if (t.startsWith('S')) return 'S';
  if (t.startsWith('A')) return 'A';
  if (t.startsWith('B')) return 'B';
  return 'C';
}

function mapCuratedPlaybookRecord(pb, lookups, extras, allAugments, linkedComp, tftSet = 'TFTSet19') {
  const { unitByApi, itemByNameVI } = lookups;
  const finalStep = (pb.stages || [])[Math.max(0, (pb.stages || []).length - 1)] || {};
  const finalUnitApis = (finalStep.unitApis && finalStep.unitApis.length)
    ? finalStep.unitApis
    : (linkedComp?.unitApis || []);

  const carriesByApi = new Map();
  for (const c of pb.carries || []) carriesByApi.set(c.unitApi, c);
  const isRerollComp = String(pb.playstyle || '').toLowerCase().includes('reroll');
  const threeStarSet = new Set(
    isRerollComp
      ? finalUnitApis.filter((api) => {
          const u = unitByApi.get(api);
          return u && u.cost <= 3 && (carriesByApi.has(api) || u.cost <= 2);
        }).slice(0, 4)
      : []
  );

  const synthComp = {
    id: pb.linkedCompId || pb.id,
    title: pb.title,
    tier: normalizeBaseTier(pb.tier),
    style: pb.playstyle || linkedComp?.style || 'Fast 8 Chuẩn',
    avgPlacement: linkedComp?.avgPlacement ?? (pb.id === 'lilbear-jazz-set19' ? 2.95 : 4.05),
    winRate: linkedComp?.winRate ?? (pb.id === 'lilbear-jazz-set19' ? 38.5 : 18.0),
    top4Rate: linkedComp?.top4Rate ?? (pb.id === 'lilbear-jazz-set19' ? 78.0 : 60.0),
    pickRate: linkedComp?.pickRate ?? 2.4,
    gamesCount: linkedComp?.gamesCount ?? 15000,
    teamCode: linkedComp?.teamCode || encodeTeamCodeFromUnitApis(finalUnitApis, unitByApi, tftSet),
    unitApis: finalUnitApis,
    carries: pb.carries || [],
    steps: pb.stages || []
  };

  const mapped = mapCompRecord(synthComp, lookups, extras, allAugments, {
    includeSteps: true,
    academyGuides: lookups.academyGuides || []
  });
  return {
    ...mapped,
    id: pb.id,
    linkedCompId: pb.linkedCompId || null,
    isCurated: true,
    curatedPlaybookId: pb.id,
    curatedGuide: {
      authorTag: pb.authorTag || 'Cao thủ Mùa 19',
      tierLabel: pb.tier || 'S',
      patch: pb.patch || '19.1',
      sources: pb.sources || [],
      commitWhen: pb.commitWhen || [],
      avoidWhen: pb.avoidWhen || [],
      unlockSecrets: pb.unlockSecrets || [],
      positioningTips: pb.positioningTips || [],
      pivotRoutes: pb.pivotRoutes || [],
      generalNote: pb.generalNote || ''
    }
  };
}

function buildLookups(raw, academy = {}) {
  const unitByApi = new Map();
  const unitByNameVI = new Map();
  for (const u of raw.units || []) {
    unitByApi.set(u.apiName, u);
    if (!unitByNameVI.has(u.nameVI)) {
      unitByNameVI.set(u.nameVI, u);
    }
  }

  const itemByApi = new Map();
  const itemByNameVI = new Map();
  const radiantByNameVI = new Map();
  for (const c of COMPONENT_DEFS) {
    const cObj = { apiName: c.apiName, nameVI: c.nameVI, shortLabel: c.shortLabel, compositionVI: [], descVI: '' };
    itemByApi.set(c.apiName, cObj);
    itemByNameVI.set(c.nameVI, cObj);
  }
  for (const rawIt of raw.items || []) {
    const it = rawIt.descVI ? { ...rawIt, descVI: sanitizeGameDescVI(rawIt.descVI) } : rawIt;
    itemByApi.set(it.apiName, it);
    const isRad = String(it.apiName).toLowerCase().includes('radiant');
    if (isRad) {
      radiantByNameVI.set(it.nameVI, it);
    }
    if (!itemByNameVI.has(it.nameVI) || !isRad) {
      itemByNameVI.set(it.nameVI, it);
    }
  }

  const traitByNameVI = new Map();
  for (const t of raw.traits || []) {
    traitByNameVI.set(t.nameVI, t);
  }

  return {
    unitByApi,
    unitByNameVI,
    itemByApi,
    itemByNameVI,
    radiantByNameVI,
    traitByNameVI,
    allUnits: raw.units || [],
    academyGuides: academy?.compGuides || []
  };
}

function stripHotkeyClutter(text) {
  return String(text || '')
    .replace(/\bBấm\s+[FD]\s+(để\s+)?/gi, 'Đẩy cấp ')
    .replace(/\[[FD]\]\s*/g, '')
    .replace(/\s{2,}/g, ' ')
    .trim();
}

function sortCompUnitsCarriesFirst(units) {
  return units.slice().sort((a, b) => {
    const aHasItems = (a.items?.length || 0) > 0 ? 1 : 0;
    const bHasItems = (b.items?.length || 0) > 0 ? 1 : 0;
    if (bHasItems !== aHasItems) return bHasItems - aHasItems;
    const aCarry = a.isCarry ? 1 : 0;
    const bCarry = b.isCarry ? 1 : 0;
    if (bCarry !== aCarry) return bCarry - aCarry;
    if ((b.items?.length || 0) !== (a.items?.length || 0)) {
      return (b.items?.length || 0) - (a.items?.length || 0);
    }
    if ((b.cost || 1) !== (a.cost || 1)) return (b.cost || 1) - (a.cost || 1);
    return String(a.nameVI || '').localeCompare(String(b.nameVI || ''), 'vi');
  });
}

function computeActiveTraits(unitObjects, traitByNameVI) {
  const seenApis = new Set();
  const counts = new Map();
  for (const u of unitObjects || []) {
    if (!u || !u.apiName || seenApis.has(u.apiName)) continue;
    seenApis.add(u.apiName);
    for (const trName of u.traitsVI || []) {
      counts.set(trName, (counts.get(trName) || 0) + 1);
    }
  }

  const out = [];
  for (const [nameVI, count] of counts.entries()) {
    const tr = traitByNameVI.get(nameVI);
    if (!tr) continue;
    const bps = Array.isArray(tr.breakpoints) && tr.breakpoints.length ? tr.breakpoints : [2];
    if (count < bps[0]) continue;

    let tierStyle = 'bronze';
    let tierOrder = 4;
    let activeBp = bps[0];

    if (tr.isUnique) {
      tierStyle = 'unique';
      tierOrder = 1;
      activeBp = 1;
    } else {
      let bpIdx = 0;
      for (let i = 0; i < bps.length; i++) {
        if (count >= bps[i]) bpIdx = i;
      }
      activeBp = bps[bpIdx];
      if (bps.length === 1) {
        tierStyle = 'gold';
        tierOrder = 2;
      } else if (bpIdx === bps.length - 1) {
        tierStyle = bps[bpIdx] >= 7 ? 'prismatic' : 'gold';
        tierOrder = tierStyle === 'prismatic' ? 0 : 2;
      } else if (bpIdx === 0) {
        tierStyle = 'bronze';
        tierOrder = 4;
      } else if (bpIdx === 1 && bps.length >= 3) {
        tierStyle = 'silver';
        tierOrder = 3;
      } else {
        tierStyle = 'gold';
        tierOrder = 2;
      }
    }

    out.push({
      apiName: tr.apiName,
      nameVI: tr.nameVI,
      descVI: tr.descVI || '',
      isUnique: Boolean(tr.isUnique),
      count,
      activeBp,
      breakpoints: bps,
      tierStyle,
      tierOrder,
      iconUrl: traitIconUrl(tr.apiName)
    });
  }

  return out.sort((a, b) => a.tierOrder - b.tierOrder || b.count - a.count);
}

function resolveRecipe(itemRec, itemByNameVI) {
  const parts = Array.isArray(itemRec?.compositionVI) ? itemRec.compositionVI : [];
  return parts.map((compName) => {
    const c = itemByNameVI.get(compName);
    return {
      nameVI: compName,
      iconUrl: c ? itemIconUrl(c.apiName) : null
    };
  });
}

function inferDamageType(carries, itemByNameVI) {
  let adScore = 0;
  let apScore = 0;
  for (const cr of carries || []) {
    for (const itemName of cr.itemsVI || []) {
      const it = itemByNameVI.get(itemName);
      const parts = it?.compositionVI || [];
      if (parts.includes('Kiếm B.F.') || parts.includes('Cung Gỗ')) adScore += 1;
      if (parts.includes('Gậy Quá Khổ') || parts.includes('Nước Mắt Nữ Thần')) apScore += 1;
    }
  }
  if (adScore > 0 && apScore > 0 && Math.abs(adScore - apScore) <= 2) return 'AD / AP';
  if (adScore >= apScore + 2) return 'AD';
  if (apScore >= adScore + 2) return 'AP';
  return adScore > apScore ? 'AD' : (apScore > adScore ? 'AP' : 'AD / AP');
}

function inferDifficulty(comp, unitByApi) {
  const style = String(comp.style || '').toLowerCase();
  const unlockHigh = (comp.unitApis || []).filter((a) => {
    const u = unitByApi.get(a);
    return u?.unlockVI && (u?.cost || 1) >= 5;
  }).length;
  if (style.includes('fast 9') || unlockHigh >= 2) return 'Khó';
  if (comp.title?.includes('Lõi Anh Hùng') || unlockHigh === 1) return 'Vừa';
  if (style.includes('reroll')) return 'Dễ';
  return 'Vừa';
}

function buildLevelingSteps(style) {
  const st = String(style || '').toLowerCase();
  if (st.includes('reroll') && (st.includes('5') || st.includes('1'))) {
    return [
      { stage: '2-1', level: 4, action: 'Không lên cấp — Giữ vàng tích 50v sớm' },
      { stage: '3-1', level: 4, action: 'Roll nhẹ / Slow-roll Lv.4–5 tìm chủ lực 1★→3★' },
      { stage: '3-5', level: 5, action: 'Chốt 3★ ở Lv.5 phần vàng trên 50v' },
      { stage: '4-2', level: 6, action: 'Bắt đầu đẩy cấp 6 → 8 kẹp thêm hệ' }
    ];
  }
  if (st.includes('reroll')) {
    return [
      { stage: '2-1', level: 4, action: 'Lên Lv.4 giữ máu hoặc tích chuỗi' },
      { stage: '2-5', level: 5, action: 'Lên Lv.5, ghép sớm 1 đồ chuẩn cầm máu' },
      { stage: '3-2', level: 6, action: 'Lên Lv.6 — Slow-roll phần vàng trên 50v kiếm 3★' },
      { stage: '4-5', level: 7, action: 'Sau khi chốt 3★ đẩy cấp 7–8 kẹp nốt khung' }
    ];
  }
  if (st.includes('fast 9')) {
    return [
      { stage: '2-1', level: 4, action: 'Lên Lv.4 · Ưu tiên chuỗi thắng & tích 50v' },
      { stage: '3-2', level: 6, action: 'Lên Lv.6 · Không roll, dùng tướng 2★ giữ máu' },
      { stage: '4-2', level: 8, action: 'Lên Lv.8 · Ghép đồ giữ máu, nhịn roll lên 9' },
      { stage: '4-7', level: 9, action: 'Đẩy Lv.9 · Xả toàn bộ vàng khóa dàn 5 vàng' }
    ];
  }
  return [
    { stage: '2-1', level: 4, action: 'Lên Lv.4 · Ghép đồ đa dụng đè ván' },
    { stage: '2-5', level: 5, action: 'Lên Lv.5 · Giữ khung 2★ cầm hộ đồ' },
    { stage: '3-2', level: 6, action: 'Lên Lv.6 · Tích chặt mốc 50 vàng lợi tức' },
    { stage: '4-2', level: 8, action: 'Lên Lv.8 · Roll mạnh chốt chủ lực & tank 4v 2★' },
    { stage: '5-2', level: 9, action: 'Lên Lv.9 · Bổ sung 5 vàng khóa Top 1–2' }
  ];
}

function normStr(s) {
  return String(s || '')
    .replaceAll('đ', 'd')
    .replaceAll('Đ', 'd')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase();
}

function mapCompRecord(comp, lookups, extras, allAugments = [], { includeSteps = false, academyGuides = null } = {}) {
  const { unitByApi, itemByApi, itemByNameVI } = lookups;
  const guidesPool = academyGuides || lookups.academyGuides || [];
  const guide = matchAcademyGuide(
    comp.title,
    comp.unitApis,
    (comp.carries || []).map((c) => c.unitApi),
    guidesPool
  );
  const carriesByApi = new Map();
  for (const c of comp.carries || []) {
    carriesByApi.set(c.unitApi, c);
  }

  const isRerollComp = String(comp.style || '').toLowerCase().includes('reroll');
  const threeStarApis = isRerollComp
    ? (comp.unitApis || []).filter((api) => {
        const u = unitByApi.get(api);
        return u && u.cost <= 3 && (carriesByApi.has(api) || u.cost <= 2);
      }).slice(0, 4)
    : [];
  const threeStarSet = new Set(threeStarApis);

  const traitCounts = new Map();
  const rawUnits = (comp.unitApis || []).slice(0, 10).map((api) => {
    const u = unitByApi.get(api);
    const carry = carriesByApi.get(api);
    for (const tr of u?.traitsVI || []) {
      traitCounts.set(tr, (traitCounts.get(tr) || 0) + 1);
    }
    const items = (carry?.itemsVI || []).slice(0, 3).map((itemName) => {
      const it = itemByNameVI.get(itemName);
      return {
        nameVI: itemName,
        descVI: it?.descVI || '',
        iconUrl: it ? itemIconUrl(it.apiName) : null,
        recipe: resolveRecipe(it, itemByNameVI)
      };
    });
    return {
      apiName: api,
      nameVI: u?.nameVI || api.replace(/^DA_/, '').replace(/19$/, ''),
      cost: u?.cost || 1,
      code: u?.code || '',
      role: u?.role || 'caster',
      traitsVI: u?.traitsVI || [],
      isCarry: Boolean(carry),
      isThreeStar: threeStarSet.has(api),
      isUnlockable: Boolean(u?.unlockVI),
      unlockVI: u?.unlockVI || null,
      iconUrl: unitIconUrl(api),
      items
    };
  });
  const units = sortCompUnitsCarriesFirst(rawUnits);

  const topTraits = Array.from(traitCounts.entries())
    .sort((a, b) => b[1] - a[1])
    .slice(0, 4)
    .map(([name, count]) => `${count} ${name}`);

  // Component shopping counts + Carousel priority
  const compCountsMap = new Map();
  for (const c of comp.carries || []) {
    for (const itemName of c.itemsVI || []) {
      const it = itemByNameVI.get(itemName);
      for (const compName of it?.compositionVI || []) {
        compCountsMap.set(compName, (compCountsMap.get(compName) || 0) + 1);
      }
    }
  }
  const componentCounts = Array.from(compCountsMap.entries())
    .sort((a, b) => b[1] - a[1])
    .map(([nameVI, count]) => {
      const def = COMP_DEF_BY_NAME.get(nameVI);
      const it = itemByNameVI.get(nameVI);
      const api = def?.apiName || it?.apiName || '';
      return {
        apiName: api,
        nameVI,
        shortLabel: def?.shortLabel || nameVI,
        iconUrl: api ? itemIconUrl(api) : null,
        count
      };
    });

  const damageType = inferDamageType(comp.carries, itemByNameVI);
  const difficulty = inferDifficulty(comp, unitByApi);
  const primaryCarryApi = comp.carries?.[0]?.unitApi || comp.unitApis?.[comp.unitApis.length - 1] || 'DA_19_Ahri';
  const activeTraits = computeActiveTraits(units, lookups.traitByNameVI).slice(0, 7);

  const proCarouselChain = [];
  for (const api of guide?.carouselApis || []) {
    const it = itemByApi?.get(api);
    if (!it) continue;
    const def = COMP_DEF_BY_NAME.get(it.nameVI);
    proCarouselChain.push({
      apiName: api,
      nameVI: it.nameVI,
      shortLabel: def?.shortLabel || it.nameVI,
      iconUrl: itemIconUrl(api),
      count: 1
    });
  }

  const augmentPriority = (guide?.augmentPriority || []).map((code) => ({
    code,
    labelVI: AUG_PRIORITY_VI[code] || code
  }));
  const patchTrend = guide?.patchTrend || 'stable';
  const proTier = guide?.proTier || null;

  const base = {
    id: comp.id,
    title: comp.title,
    tier: comp.tier || 'S',
    proTier,
    patchTrend,
    patchTrendLabelVI: TREND_LABEL_VI[patchTrend] || null,
    isSituational: proTier === 'X',
    augmentPriority,
    style: comp.style || 'Fast 8',
    damageType,
    difficulty,
    splashUrl: unitSplashUrl(primaryCarryApi, 640),
    activeTraits,
    threeStarApis,
    avgPlacement: comp.avgPlacement || 4.1,
    winRate: comp.winRate || 14.0,
    top4Rate: comp.top4Rate || 58.0,
    pickRate: comp.pickRate || 1.2,
    gamesCount: comp.gamesCount || 0,
    teamCode: comp.teamCode || '',
    topTraits,
    componentCounts,
    carouselPriority: componentCounts.slice(0, 4),
    proCarouselChain: proCarouselChain.length ? proCarouselChain : componentCounts.slice(0, 4),
    units
  };

  if (!includeSteps) {
    return base;
  }

  const altMapForComp = extras?.unitAltItemsByComp?.[comp.id] || {};
  const carries = (comp.carries || []).map((c) => {
    const u = unitByApi.get(c.unitApi);
    const primaryNames = new Set(c.itemsVI || []);
    const liveDeltaEntries = altMapForComp[c.unitApi] || [];
    const deltaByName = new Map(liveDeltaEntries.map((a) => [a.nameVI, a.delta]));
    const liveAlts = liveDeltaEntries.map((a) => a.nameVI);
    const fallbackAlts = (u?.bestItemsVI || []).filter((nm) => !primaryNames.has(nm));
    const mergedAltNames = Array.from(new Set([...liveAlts, ...fallbackAlts])).slice(0, 3);

    return {
      unitApi: c.unitApi,
      unitNameVI: c.unitNameVI || u?.nameVI || c.unitApi,
      cost: u?.cost || 4,
      iconUrl: unitIconUrl(c.unitApi),
      splashUrl: unitSplashUrl(c.unitApi, 480),
      items: (c.itemsVI || []).slice(0, 3).map((itemName) => {
        const it = itemByNameVI.get(itemName);
        return {
          nameVI: itemName,
          descVI: it?.descVI || '',
          iconUrl: it ? itemIconUrl(it.apiName) : null,
          recipe: resolveRecipe(it, itemByNameVI),
          delta: deltaByName.get(itemName) ?? null
        };
      }),
      altItems: mergedAltNames.map((itemName) => {
        const it = itemByNameVI.get(itemName);
        return {
          nameVI: itemName,
          descVI: it?.descVI || '',
          iconUrl: it ? itemIconUrl(it.apiName) : null,
          recipe: resolveRecipe(it, itemByNameVI),
          delta: deltaByName.get(itemName) ?? null
        };
      })
    };
  });

  // Match top augments overall + per-rarity (Silver/Gold/Prismatic 3x3 Mobalytics grid)
  const traitKeys = Array.from(traitCounts.keys()).filter((k) => k.length >= 3).map(normStr);
  const recAugSet = new Set(guide?.recommendedAugmentApis || []);
  const firstPrioCode = guide?.augmentPriority?.[0] || '';
  const prioTag = firstPrioCode === 'ECON' ? 'econ' : (firstPrioCode === 'ITEMS' ? 'items' : (firstPrioCode === 'COMBAT' ? 'combat' : (firstPrioCode ? 'trait' : '')));
  const scoredAll = [];
  for (const aug of allAugments) {
    const hay = normStr(`${aug.nameVI} ${aug.descVI}`);
    let score = aug.tier === 'S' ? 6 : (aug.tier === 'A' ? 3 : 0);
    if (recAugSet.has(aug.apiName)) score += 28;
    if (prioTag && (aug.tags || []).includes(prioTag)) score += 4;
    if (traitKeys.some((t) => hay.includes(t))) score += 8;
    if (String(comp.style).toLowerCase().includes('fast 9') && (aug.tags || []).includes('econ')) score += 4;
    if (isRerollComp && (hay.includes('doi lai') || hay.includes('cua hang') || hay.includes('3 sao'))) score += 5;
    if ((aug.tags || []).includes('combat') || (aug.tags || []).includes('items')) score += 2;
    scoredAll.push({ aug, score });
  }
  scoredAll.sort((a, b) => b.score - a.score);

  const mapAugEntry = ({ aug }) => ({
    apiName: aug.apiName,
    nameVI: aug.nameVI,
    tier: aug.tier,
    rarity: aug.rarity,
    rounds: aug.rounds || ['2-1'],
    descVI: sanitizeGameDescVI(aug.descVI),
    iconUrl: augmentIconUrl(aug.apiName)
  });

  const recommendedAugments = scoredAll
    .filter(({ aug }) => aug.tier === 'S' || aug.tier === 'A')
    .slice(0, 4)
    .map(mapAugEntry);

  const augmentsByRarity = {
    Silver: scoredAll.filter(({ aug }) => aug.rarity === 'Silver').slice(0, 3).map(mapAugEntry),
    Gold: scoredAll.filter(({ aug }) => aug.rarity === 'Gold').slice(0, 3).map(mapAugEntry),
    Prismatic: scoredAll.filter(({ aug }) => aug.rarity === 'Prismatic').slice(0, 3).map(mapAugEntry)
  };

  // Compute up to 3 swap pairs for non-carry flex slots
  const compApiSet = new Set((comp.unitApis || []).slice(0, 10));
  const alternativeUnits = [];
  const usedAltTargets = new Set();
  for (const u of units) {
    if (alternativeUnits.length >= 3) break;
    if (u.isCarry && alternativeUnits.length === 0 && units.length > 4) continue;
    const rawFrom = unitByApi.get(u.apiName);
    const nonUniqueTraits = (rawFrom?.traitsVI || []).filter((tn) => {
      const tr = lookups.traitByNameVI.get(tn);
      return tr && !tr.isUnique;
    });
    if (!nonUniqueTraits.length) continue;

    let bestSub = null;
    let bestShared = '';
    for (const cand of lookups.allUnits || []) {
      if (compApiSet.has(cand.apiName) || usedAltTargets.has(cand.apiName)) continue;
      if (Math.abs((cand.cost || 1) - (u.cost || 1)) > 1) continue;
      const shared = (cand.traitsVI || []).find((tn) => nonUniqueTraits.includes(tn));
      if (!shared) continue;
      if (!bestSub || (cand.avgPlacement || 5) < (bestSub.avgPlacement || 5)) {
        bestSub = cand;
        bestShared = shared;
      }
    }
    if (bestSub) {
      usedAltTargets.add(bestSub.apiName);
      alternativeUnits.push({
        fromApi: u.apiName,
        fromNameVI: u.nameVI,
        fromCost: u.cost,
        fromIconUrl: unitIconUrl(u.apiName),
        toApi: bestSub.apiName,
        toNameVI: bestSub.nameVI,
        toCost: bestSub.cost || 1,
        toIconUrl: unitIconUrl(bestSub.apiName),
        sharedTrait: bestShared
      });
    }
  }

  const steps = (comp.steps || []).map((stp, stpIdx) => {
    const stepApis = stp.unitApis || [];
    const stepUnitObjs = stepApis.map((a) => unitByApi.get(a)).filter(Boolean);
    const positions = (stp.positions && stp.positions.length)
      ? stp.positions
      : stepApis.map((api, idx) => {
          const u = unitByApi.get(api);
          const front = u && (u.role === 'tank' || u.role === 'fighter' || u.cost <= 2);
          return { unitApi: api, row: front ? 0 : 3, col: idx % 7 };
        });

    let rawHolders = stp.itemHolders || [];
    if (stpIdx === 0 && !rawHolders.length && guide?.earlyHolders?.length) {
      const carryName = unitByApi.get(guide.mainChampionApi)?.nameVI || null;
      rawHolders = guide.earlyHolders
        .filter((eh) => (eh.itemsVI || []).length > 0)
        .map((eh) => ({ holderApi: eh.holderApi, forCarryNameVI: carryName, itemsVI: eh.itemsVI }));
    }

    return {
      targetLevel: stp.targetLevel || 8,
      title: stp.title || `Cấp ${stp.targetLevel || 8}`,
      stageHint: stp.stageHint || '',
      levelAction: stripHotkeyClutter(stp.levelAction),
      rollTone: stp.rollTone || 'hold',
      rollAction: stripHotkeyClutter(stp.rollAction),
      checklist: Array.isArray(stp.checklist) ? stp.checklist.map(stripHotkeyClutter) : [],
      benchHoldApis: Array.isArray(stp.benchHoldApis) ? stp.benchHoldApis : [],
      altOpeners: Array.isArray(stp.altOpeners) ? stp.altOpeners : [],
      activeTraits: computeActiveTraits(stepUnitObjs, lookups.traitByNameVI).slice(0, 6),
      unitApis: stepApis,
      positions,
      itemHolders: rawHolders.map((h) => {
        const hu = unitByApi.get(h.holderApi);
        return {
          holderApi: h.holderApi,
          holderNameVI: hu?.nameVI || h.holderApi,
          cost: hu?.cost || 1,
          iconUrl: unitIconUrl(h.holderApi),
          forCarryNameVI: h.forCarryNameVI || null,
          items: (h.itemsVI || []).slice(0, 3).map((itemName) => {
            const it = itemByNameVI.get(itemName);
            return {
              nameVI: itemName,
              descVI: it?.descVI || '',
              iconUrl: it ? itemIconUrl(it.apiName) : null,
              recipe: resolveRecipe(it, itemByNameVI)
            };
          })
        };
      })
    };
  });

  const maxCapSwaps = (guide?.maxCapSwaps || []).map((sw) => {
    const toU = unitByApi.get(sw.toUnitApi);
    return {
      fromUnits: (sw.fromUnitApis || []).map((a) => {
        const fu = unitByApi.get(a);
        return { apiName: a, nameVI: fu?.nameVI || a, cost: fu?.cost || 1, iconUrl: unitIconUrl(a) };
      }),
      toUnit: { apiName: sw.toUnitApi, nameVI: toU?.nameVI || sw.toUnitApi, cost: toU?.cost || 5, iconUrl: unitIconUrl(sw.toUnitApi) },
      items: (sw.itemsVI || []).map((itemName) => {
        const it = itemByNameVI.get(itemName);
        return { nameVI: itemName, descVI: it?.descVI || '', iconUrl: it ? itemIconUrl(it.apiName) : null };
      })
    };
  });

  const altBuilds = (guide?.altBuilds || []).map((ab) => {
    const au = unitByApi.get(ab.unitApi);
    return {
      unitApi: ab.unitApi,
      unitNameVI: ab.unitNameVI || au?.nameVI || ab.unitApi,
      cost: au?.cost || 4,
      iconUrl: unitIconUrl(ab.unitApi),
      items: (ab.itemsVI || []).map((itemName) => {
        const it = itemByNameVI.get(itemName);
        return { nameVI: itemName, descVI: it?.descVI || '', iconUrl: it ? itemIconUrl(it.apiName) : null };
      })
    };
  });

  return {
    ...base,
    levelingSteps: buildLevelingSteps(comp.style),
    recommendedAugments,
    augmentsByRarity,
    alternativeUnits,
    carries,
    maxCapSwaps,
    altBuilds,
    stageNotes: guide?.stageNotes || null,
    steps
  };
}

export function getCuratedPlaybooks(db = null) {
  const full = buildOrLoadBundle(db);
  if (db) {
    try {
      const rows = db.prepare('SELECT payload_json FROM curated_playbooks ORDER BY sort_order ASC').all();
      if (rows && rows.length > 0) {
        return rows.map((r) => JSON.parse(r.payload_json));
      }
    } catch { /* fallback to built bundle */ }
  }
  return full.curatedPlaybooks || [];
}

export function getMetaSummary(db = null) {
  const full = buildOrLoadBundle(db);
  return {
    tftSet: full.tftSet || 'TFTSet19',
    syncedAtISO: full.syncedAtISO || new Date().toISOString(),
    totalMatchesAnalyzed: full.totalMatchesAnalyzed || 0,
    compsCount: full.counts?.comps || 0,
    unitsCount: full.counts?.units || 0,
    itemsCount: full.counts?.items || 0,
    augmentsCount: full.counts?.augments || 0,
    curatedPlaybooksCount: (full.curatedPlaybooks || []).length,
    comps: (full.comps || []).slice(0, 12)
  };
}

export function getFullMetaDatabase(db = null) {
  return buildOrLoadBundle(db);
}

function buildOrLoadBundle(db = null) {
  const rawStr = loadRawSnapshot(db);
  if (!rawStr) {
    return {
      tftSet: 'TFTSet19',
      syncedAtISO: new Date().toISOString(),
      totalMatchesAnalyzed: 0,
      counts: { comps: 0, units: 0, items: 0, augments: 0, traits: 0, artifacts: 0, encounters: 0, curatedPlaybooks: 0 },
      components: [],
      comps: [],
      curatedPlaybooks: [],
      units: [],
      items: [],
      artifacts: [],
      augments: [],
      traits: [],
      encounters: [],
      cashoutTables: CASHOUT_TABLES,
      earlyOpeners: []
    };
  }

  const curatedStr = loadCuratedPlaybooksFile() || '[]';
  const extrasPath = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'set19_extras.json');
  const extrasStr = fs.existsSync(extrasPath) ? fs.readFileSync(extrasPath, 'utf8') : '{}';
  const academyStr = loadTFTAcademySeedStr(db);

  const bundleHash = crypto
    .createHash('sha256')
    .update('moba-ui-v5.4')
    .update(rawStr)
    .update(extrasStr)
    .update(curatedStr)
    .update(academyStr)
    .digest('hex')
    .slice(0, 24);

  if (!cachedBundlePayload || cachedBundleHash !== bundleHash) {
    const raw = JSON.parse(rawStr);
    const extras = loadSet19ExtrasFile();
    const academy = JSON.parse(academyStr || '{}');
    const rawCurated = JSON.parse(curatedStr);
    const lookups = buildLookups(raw, academy);
    const tierRank = { S: 0, A: 1, B: 2, C: 3, D: 4 };

    const rawCompById = new Map((raw.comps || []).map((c) => [c.id, c]));
    const curatedPlaybooks = (rawCurated || []).map((pb) =>
      mapCuratedPlaybookRecord(pb, lookups, extras, raw.augments || [], rawCompById.get(pb.linkedCompId), raw.tftSet || 'TFTSet19')
    );
    const curatedByCompId = new Map();
    for (const cp of curatedPlaybooks) {
      if (cp.linkedCompId) curatedByCompId.set(cp.linkedCompId, cp);
    }

    const comps = (raw.comps || []).map((comp) => {
      const mapped = mapCompRecord(comp, lookups, extras, raw.augments || [], {
        includeSteps: true,
        academyGuides: academy.compGuides || []
      });
      const curated = curatedByCompId.get(comp.id);
      if (!curated) return mapped;
      return {
        ...mapped,
        isCurated: true,
        curatedPlaybookId: curated.id,
        curatedGuide: curated.curatedGuide,
        carries: curated.carries,
        componentCounts: curated.componentCounts,
        carouselPriority: curated.carouselPriority,
        proCarouselChain: curated.proCarouselChain?.length ? curated.proCarouselChain : mapped.proCarouselChain,
        augmentsByRarity: curated.augmentsByRarity || mapped.augmentsByRarity,
        steps: curated.steps,
        units: sortCompUnitsCarriesFirst(mapped.units.map((u) => {
          const overrideCarry = (curated.carries || []).find((cr) => cr.unitApi === u.apiName);
          return overrideCarry ? { ...u, items: overrideCarry.items, isCarry: true } : u;
        }))
      };
    });

    // Aggregate per-unit Conditional Item Deltas (Tactics.tools style) & 3-item Trios across all comps
    const earlySlamNorms = new Set([
      'giap mau warmog', 'thu tuong thach giap', 'ao choang lua', 'ngon giao shojin',
      'bua do', 'vo cuc kiem', 'mong vuot sterak', 'quyen nang khong lo', 'no set',
      'giap tam linh', 'loi the ho ve', 'dao dien statikk', 'bua xanh', 'gang bao thach',
      'kiem sung hextech', 'cung xanh', 'cuong dao guinsoo', 'vuong mien hoang gia'
    ]);
    const unitDeltaAccum = new Map();
    for (const compMap of Object.values(extras.unitAltItemsByComp || {})) {
      for (const [uApi, rows] of Object.entries(compMap || {})) {
        if (!unitDeltaAccum.has(uApi)) unitDeltaAccum.set(uApi, new Map());
        const itemMap = unitDeltaAccum.get(uApi);
        for (const r of rows || []) {
          const prev = itemMap.get(r.nameVI) || { sumAvg: 0, sumDelta: 0, count: 0 };
          prev.sumAvg += Number(r.avg || 4.2);
          prev.sumDelta += Number(r.delta || 0);
          prev.count += 1;
          itemMap.set(r.nameVI, prev);
        }
      }
    }
    const unitTriosMap = new Map();
    for (const c of comps) {
      for (const cr of c.carries || []) {
        const trioNames = (cr.items || []).map((x) => x.nameVI).filter(Boolean).slice(0, 3);
        if (trioNames.length < 2) continue;
        if (!unitTriosMap.has(cr.unitApi)) unitTriosMap.set(cr.unitApi, []);
        const list = unitTriosMap.get(cr.unitApi);
        const key = trioNames.join('|');
        if (!list.some((x) => x.key === key)) {
          list.push({
            key,
            compId: c.id,
            compTitle: c.title,
            items: cr.items.slice(0, 3)
          });
        }
      }
    }

    const units = (raw.units || [])
      .slice()
      .sort((a, b) => (a.avgPlacement || 9) - (b.avgPlacement || 9))
      .map((u) => {
        const dMap = unitDeltaAccum.get(u.apiName);
        const aggregatedDeltas = dMap
          ? Array.from(dMap.entries()).map(([nm, agg]) => {
              const avgP = Number((agg.sumAvg / agg.count).toFixed(2));
              const dVal = Number((agg.sumDelta / agg.count).toFixed(2));
              const it = lookups.itemByNameVI.get(nm);
              return {
                nameVI: nm,
                iconUrl: it ? itemIconUrl(it.apiName) : null,
                avgPlacement: avgP,
                delta: dVal,
                isTrap: dVal > 0.15,
                isSlammableEarly: earlySlamNorms.has(normStr(nm))
              };
            }).sort((a, b) => a.delta - b.delta).slice(0, 8)
          : [];

        const rawUnitDeltas = Array.isArray(u.itemDeltas) && u.itemDeltas.length
          ? u.itemDeltas.map((d) => {
              const it = lookups.itemByNameVI.get(d.nameVI);
              return {
                nameVI: d.nameVI,
                iconUrl: it ? itemIconUrl(it.apiName) : null,
                avgPlacement: Number(d.avgPlacement || u.avgPlacement || 4.2),
                delta: Number(d.delta || 0),
                isTrap: Number(d.delta || 0) > 0.15,
                isSlammableEarly: Boolean(d.isSlammableEarly) || earlySlamNorms.has(normStr(d.nameVI))
              };
            })
          : aggregatedDeltas;

        const rawBIS = academy?.unitCuratedBIS?.[u.apiName] || null;
        const mapBISItems = (names, preferRadiant = false) => (names || []).map((nm) => {
          const it = preferRadiant
            ? (lookups.radiantByNameVI.get(nm) || lookups.itemByNameVI.get(nm))
            : lookups.itemByNameVI.get(nm);
          return {
            apiName: it?.apiName || '',
            nameVI: nm,
            descVI: it?.descVI || '',
            iconUrl: it ? itemIconUrl(it.apiName) : null
          };
        });
        const curatedBIS = rawBIS ? {
          roleVI: rawBIS.roleVI || '',
          coreCraftables: mapBISItems(rawBIS.coreCraftablesVI),
          flexCraftables: mapBISItems(rawBIS.flexCraftablesVI),
          radiants: mapBISItems(rawBIS.radiantsVI, true),
          artifacts: mapBISItems(rawBIS.artifactsVI),
          emblems: mapBISItems(rawBIS.emblemsVI)
        } : null;

        return {
          apiName: u.apiName,
          nameVI: u.nameVI,
          nameEN: u.nameEN || u.nameVI,
          cost: u.cost || 1,
          code: u.code || '',
          role: u.role || 'caster',
          tier: u.tier || 'B',
          traitsVI: u.traitsVI || [],
          unlockVI: u.unlockVI || null,
          avgPlacement: u.avgPlacement || 4.5,
          winRate: u.winRate || 12.0,
          top4Rate: u.top4Rate || 50.0,
          pickRate: u.pickRate || 1.0,
          gamesCount: u.gamesCount || 0,
          iconUrl: unitIconUrl(u.apiName),
          splashUrl: unitSplashUrl(u.apiName, 520),
          traitObjs: (u.traitsVI || []).map((nm) => {
            const t = lookups.traitByNameVI.get(nm);
            return {
              nameVI: nm,
              apiName: t?.apiName || '',
              iconUrl: t ? traitIconUrl(t.apiName) : null
            };
          }),
          bestItems: (u.bestItemsVI || []).slice(0, 4).map((name) => {
            const it = lookups.itemByNameVI.get(name);
            return {
              nameVI: name,
              iconUrl: it ? itemIconUrl(it.apiName) : null
            };
          }),
          curatedBIS,
          itemDeltas: rawUnitDeltas,
          itemTrios: (unitTriosMap.get(u.apiName) || []).slice(0, 3)
        };
      });

    const bisHoldersByItemNameVI = new Map();
    const sortedUnitsForHolders = units
      .slice()
      .sort((a, b) => (b.cost - a.cost) || (a.avgPlacement - b.avgPlacement));
    for (const u of sortedUnitsForHolders) {
      if (!u.curatedBIS) continue;
      const itemGroups = [
        ...(u.curatedBIS.coreCraftables || []),
        ...(u.curatedBIS.flexCraftables || []),
        ...(u.curatedBIS.radiants || []),
        ...(u.curatedBIS.artifacts || []),
        ...(u.curatedBIS.emblems || [])
      ];
      for (const bi of itemGroups) {
        if (!bi?.nameVI) continue;
        if (!bisHoldersByItemNameVI.has(bi.nameVI)) bisHoldersByItemNameVI.set(bi.nameVI, []);
        const list = bisHoldersByItemNameVI.get(bi.nameVI);
        if (list.length < 5 && !list.some((x) => x.apiName === u.apiName)) {
          list.push({
            apiName: u.apiName,
            nameVI: u.nameVI,
            cost: u.cost || 4,
            iconUrl: u.iconUrl
          });
        }
      }
    }

    const items = (raw.items || [])
      .slice()
      .sort((a, b) => (a.avgPlacement || 9) - (b.avgPlacement || 9))
      .map((it) => {
        const lowApi = String(it.apiName || '').toLowerCase();
        const cat = lowApi.includes('artifact')
          ? 'Tạo Tác Ornn'
          : (lowApi.includes('emblem')
              ? 'Ấn Tộc Hệ'
              : (lowApi.includes('radiant') ? 'Ánh Sáng' : (it.category || 'Đồ Hoàn Chỉnh')));
        const proEntry = academy?.itemProTiers?.[it.apiName] || null;
        const explicitHolders = (it.topHoldersVI || []).slice(0, 5).map((holderName) => {
          const hu = lookups.unitByNameVI.get(holderName);
          return {
            apiName: hu?.apiName || '',
            nameVI: holderName,
            cost: hu?.cost || 4,
            iconUrl: hu ? unitIconUrl(hu.apiName) : null
          };
        });
        const topHolders = explicitHolders.length
          ? explicitHolders
          : (bisHoldersByItemNameVI.get(it.nameVI) || []).slice(0, 5);
        return {
          apiName: it.apiName,
          nameVI: it.nameVI,
          category: cat,
          tier: it.tier || 'B',
          proTier: proEntry?.tier || null,
          avgPlacement: it.avgPlacement || 4.3,
          winRate: it.winRate || 12.5,
          top4Rate: it.top4Rate || 52.0,
          descVI: sanitizeGameDescVI(it.descVI),
          compositionVI: it.compositionVI || [],
          recipe: resolveRecipe(it, lookups.itemByNameVI),
          topHolders,
          iconUrl: itemIconUrl(it.apiName)
        };
      });

    const artifacts = items
      .filter((it) => it.category === 'Tạo Tác Ornn')
      .map((art) => {
        const holderNames = new Set((art.topHolders || []).map((h) => h.nameVI));
        const matchedComps = comps
          .filter((c) => (c.units || []).some((u) => holderNames.has(u.nameVI)))
          .slice(0, 4)
          .map((c) => ({ id: c.id, title: c.title, tier: c.tier, avgPlacement: c.avgPlacement, style: c.style }));
        return { ...art, matchedComps };
      });

    const augments = (raw.augments || [])
      .slice()
      .sort((a, b) => {
        const ta = tierRank[a.tier] ?? 9;
        const tb = tierRank[b.tier] ?? 9;
        if (ta !== tb) return ta - tb;
        return String(a.nameVI).localeCompare(String(b.nameVI), 'vi');
      })
      .map((a) => ({
        apiName: a.apiName,
        nameVI: a.nameVI,
        nameEN: a.nameEN || a.nameVI,
        rarity: a.rarity || 'Gold',
        tier: a.tier || 'B',
        stageTiers: academy?.augmentStageTiers?.[a.apiName] || {},
        rounds: a.rounds || ['2-1', '3-2', '4-2'],
        descVI: sanitizeGameDescVI(a.descVI),
        tags: a.tags || [],
        iconUrl: augmentIconUrl(a.apiName)
      }));

    const rawEarlyOpeners = buildEarlyOpeners(comps, lookups.unitByApi, lookups.itemByNameVI);
    const earlyOpeners = rawEarlyOpeners.map((op) => {
      const heroUnit = (op.units || []).find((u) => (u.items || []).length > 0) || op.units?.[0];
      return {
        ...op,
        splashUrl: heroUnit ? unitSplashUrl(heroUnit.apiName, 520) : null,
        activeTraits: computeActiveTraits(op.units, lookups.traitByNameVI)
      };
    });

    const traits = (raw.traits || []).map((t) => ({
      ...t,
      iconUrl: traitIconUrl(t.apiName)
    }));

    cachedBundlePayload = {
      tftSet: raw.tftSet || 'TFTSet19',
      syncedAtISO: raw.syncedAtISO || new Date().toISOString(),
      totalMatchesAnalyzed: raw.totalMatchesAnalyzed || 0,
      counts: {
        comps: comps.length,
        curatedPlaybooks: curatedPlaybooks.length,
        units: units.length,
        items: items.length,
        augments: augments.length,
        traits: traits.length,
        artifacts: artifacts.length,
        encounters: (extras.encounters || []).length
      },
      components: COMPONENT_DEFS.map((c) => ({
        ...c,
        iconUrl: itemIconUrl(c.apiName)
      })),
      comps,
      curatedPlaybooks,
      units,
      items,
      artifacts,
      augments,
      traits,
      encounters: extras.encounters || [],
      cashoutTables: CASHOUT_TABLES,
      earlyOpeners
    };
    cachedBundleHash = bundleHash;
  }

  if (db && seededDbHashes.get(db) !== bundleHash) {
    syncBundleToSqlite(db, cachedBundlePayload, bundleHash);
    seededDbHashes.set(db, bundleHash);
  }

  return cachedBundlePayload;
}

function syncBundleToSqlite(db, payload, bundleHash) {
  try {
    const existing = db.prepare('SELECT content_hash FROM meta_seed_state WHERE key = ?').get('active_bundle');
    if (existing?.content_hash === bundleHash) return;

    const nowISO = new Date().toISOString();
    db.exec('BEGIN IMMEDIATE;');
    try {
      db.exec('DELETE FROM curated_playbooks; DELETE FROM meta_comps_cache; DELETE FROM meta_units_cache; DELETE FROM meta_items_cache; DELETE FROM meta_augments_cache;');

      const insCurated = db.prepare('INSERT INTO curated_playbooks (id, linked_comp_id, title, playstyle, tier, sort_order, payload_json, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)');
      payload.curatedPlaybooks.forEach((cp, idx) => {
        insCurated.run(cp.id, cp.linkedCompId, cp.title, cp.style, cp.tier, idx, JSON.stringify(cp), nowISO);
      });

      const insComp = db.prepare('INSERT INTO meta_comps_cache (id, title, tier, style, avg_placement, win_rate, top4_rate, pick_rate, is_curated, sort_order, payload_json) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)');
      payload.comps.forEach((c, idx) => {
        insComp.run(c.id, c.title, c.tier, c.style, c.avgPlacement, c.winRate, c.top4Rate, c.pickRate, c.isCurated ? 1 : 0, idx, JSON.stringify(c));
      });

      const insUnit = db.prepare('INSERT INTO meta_units_cache (api_name, name_vi, cost, avg_placement, payload_json) VALUES (?, ?, ?, ?, ?)');
      for (const u of payload.units) {
        insUnit.run(u.apiName, u.nameVI, u.cost, u.avgPlacement, JSON.stringify(u));
      }

      const insItem = db.prepare('INSERT INTO meta_items_cache (api_name, name_vi, category, avg_placement, payload_json) VALUES (?, ?, ?, ?, ?)');
      for (const it of payload.items) {
        insItem.run(it.apiName, it.nameVI, it.category, it.avgPlacement, JSON.stringify(it));
      }

      const insAug = db.prepare('INSERT INTO meta_augments_cache (api_name, name_vi, tier, rarity, payload_json) VALUES (?, ?, ?, ?, ?)');
      for (const ag of payload.augments) {
        insAug.run(ag.apiName, ag.nameVI, ag.tier, ag.rarity, JSON.stringify(ag));
      }

      db.prepare('INSERT OR REPLACE INTO meta_seed_state (key, content_hash, tft_set, synced_at_iso, total_matches, updated_at) VALUES (?, ?, ?, ?, ?, ?)').run(
        'active_bundle',
        bundleHash,
        payload.tftSet,
        payload.syncedAtISO,
        payload.totalMatchesAnalyzed,
        nowISO
      );
      db.exec('COMMIT;');
    } catch (err) {
      db.exec('ROLLBACK;');
      throw err;
    }
  } catch (err) {
    console.warn('Warning seeding meta tables into SQLite:', err?.message || err);
  }
}
