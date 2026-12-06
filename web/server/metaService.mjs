import fs from 'node:fs';
import path from 'node:path';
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

let cachedSummary = null;
let cachedDatabase = null;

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

function loadRawSnapshot() {
  const snapPath = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'seed_snapshot.json');
  if (!fs.existsSync(snapPath)) return null;
  return JSON.parse(fs.readFileSync(snapPath, 'utf8'));
}

function buildLookups(raw) {
  const unitByApi = new Map();
  const unitByNameVI = new Map();
  for (const u of raw.units || []) {
    unitByApi.set(u.apiName, u);
    if (!unitByNameVI.has(u.nameVI)) {
      unitByNameVI.set(u.nameVI, u);
    }
  }

  const itemByNameVI = new Map();
  for (const c of COMPONENT_DEFS) {
    itemByNameVI.set(c.nameVI, { apiName: c.apiName, nameVI: c.nameVI, compositionVI: [] });
  }
  for (const it of raw.items || []) {
    if (!itemByNameVI.has(it.nameVI) || !String(it.apiName).toLowerCase().includes('radiant')) {
      itemByNameVI.set(it.nameVI, it);
    }
  }

  const traitByNameVI = new Map();
  for (const t of raw.traits || []) {
    traitByNameVI.set(t.nameVI, t);
  }

  return { unitByApi, unitByNameVI, itemByNameVI, traitByNameVI };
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

function mapCompRecord(comp, lookups, extras, allAugments = [], { includeSteps = false } = {}) {
  const { unitByApi, itemByNameVI } = lookups;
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
  const units = (comp.unitApis || []).slice(0, 10).map((api) => {
    const u = unitByApi.get(api);
    const carry = carriesByApi.get(api);
    for (const tr of u?.traitsVI || []) {
      traitCounts.set(tr, (traitCounts.get(tr) || 0) + 1);
    }
    const items = (carry?.itemsVI || []).slice(0, 3).map((itemName) => {
      const it = itemByNameVI.get(itemName);
      return {
        nameVI: itemName,
        iconUrl: it ? itemIconUrl(it.apiName) : null,
        recipe: resolveRecipe(it, itemByNameVI)
      };
    });
    return {
      apiName: api,
      nameVI: u?.nameVI || api.replace(/^DA_/, '').replace(/19$/, ''),
      cost: u?.cost || 1,
      code: u?.code || '',
      traitsVI: u?.traitsVI || [],
      isCarry: Boolean(carry),
      isThreeStar: threeStarSet.has(api),
      isUnlockable: Boolean(u?.unlockVI),
      unlockVI: u?.unlockVI || null,
      iconUrl: unitIconUrl(api),
      items
    };
  });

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

  const base = {
    id: comp.id,
    title: comp.title,
    tier: comp.tier || 'S',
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
    units
  };

  if (!includeSteps) {
    return base;
  }

  const altMapForComp = extras?.unitAltItemsByComp?.[comp.id] || {};
  const carries = (comp.carries || []).map((c) => {
    const u = unitByApi.get(c.unitApi);
    const primaryNames = new Set(c.itemsVI || []);
    const liveAlts = (altMapForComp[c.unitApi] || []).map((a) => a.nameVI);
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
          iconUrl: it ? itemIconUrl(it.apiName) : null,
          recipe: resolveRecipe(it, itemByNameVI)
        };
      }),
      altItems: mergedAltNames.map((itemName) => {
        const it = itemByNameVI.get(itemName);
        return {
          nameVI: itemName,
          iconUrl: it ? itemIconUrl(it.apiName) : null
        };
      })
    };
  });

  // Match top 4 S/A augments for this comp based on comp traits & style
  const traitKeys = Array.from(traitCounts.keys()).filter((k) => k.length >= 3).map(normStr);
  const scoredAugs = [];
  for (const aug of allAugments) {
    if (aug.tier !== 'S' && aug.tier !== 'A') continue;
    const hay = normStr(`${aug.nameVI} ${aug.descVI}`);
    let score = aug.tier === 'S' ? 4 : 2;
    if (traitKeys.some((t) => hay.includes(t))) score += 8;
    if (String(comp.style).toLowerCase().includes('fast 9') && (aug.tags || []).includes('econ')) score += 4;
    if (isRerollComp && (hay.includes('doi lai') || hay.includes('cua hang') || hay.includes('3 sao'))) score += 5;
    if ((aug.tags || []).includes('combat') || (aug.tags || []).includes('items')) score += 2;
    scoredAugs.push({ aug, score });
  }
  const recommendedAugments = scoredAugs
    .sort((a, b) => b.score - a.score)
    .slice(0, 4)
    .map(({ aug }) => ({
      apiName: aug.apiName,
      nameVI: aug.nameVI,
      tier: aug.tier,
      rarity: aug.rarity,
      rounds: aug.rounds || ['2-1'],
      descVI: aug.descVI || '',
      iconUrl: augmentIconUrl(aug.apiName)
    }));

  const steps = (comp.steps || []).map((stp) => ({
    targetLevel: stp.targetLevel || 8,
    title: stp.title || `Cấp ${stp.targetLevel || 8}`,
    stageHint: stp.stageHint || '',
    rollTone: stp.rollTone || 'hold',
    rollAction: stp.rollAction || '',
    unitApis: stp.unitApis || [],
    positions: stp.positions || [],
    itemHolders: (stp.itemHolders || []).map((h) => {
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
            iconUrl: it ? itemIconUrl(it.apiName) : null,
            recipe: resolveRecipe(it, itemByNameVI)
          };
        })
      };
    })
  }));

  return {
    ...base,
    levelingSteps: buildLevelingSteps(comp.style),
    recommendedAugments,
    carries,
    steps
  };
}

export function getMetaSummary() {
  if (cachedSummary) return cachedSummary;

  const raw = loadRawSnapshot();
  if (!raw) {
    return {
      tftSet: 'TFTSet19',
      totalMatchesAnalyzed: 0,
      compsCount: 0,
      unitsCount: 0,
      itemsCount: 0,
      augmentsCount: 0,
      comps: []
    };
  }

  const lookups = buildLookups(raw);
  const topComps = (raw.comps || []).slice(0, 12).map((comp) => mapCompRecord(comp, lookups, null, [], { includeSteps: false }));

  cachedSummary = {
    tftSet: raw.tftSet || 'TFTSet19',
    syncedAtISO: raw.syncedAtISO || new Date().toISOString(),
    totalMatchesAnalyzed: raw.totalMatchesAnalyzed || 0,
    compsCount: (raw.comps || []).length,
    unitsCount: (raw.units || []).length,
    itemsCount: (raw.items || []).length,
    augmentsCount: (raw.augments || []).length,
    comps: topComps
  };
  return cachedSummary;
}

export function getFullMetaDatabase() {
  if (cachedDatabase) return cachedDatabase;

  const raw = loadRawSnapshot();
  const extras = loadSet19ExtrasFile();
  if (!raw) {
    return {
      tftSet: 'TFTSet19',
      syncedAtISO: new Date().toISOString(),
      totalMatchesAnalyzed: 0,
      counts: { comps: 0, units: 0, items: 0, augments: 0, traits: 0, artifacts: 0, encounters: 0 },
      components: [],
      comps: [],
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

  const lookups = buildLookups(raw);
  const tierRank = { S: 0, A: 1, B: 2, C: 3, D: 4 };

  const comps = (raw.comps || []).map((comp) =>
    mapCompRecord(comp, lookups, extras, raw.augments || [], { includeSteps: true })
  );

  const units = (raw.units || [])
    .slice()
    .sort((a, b) => (a.avgPlacement || 9) - (b.avgPlacement || 9))
    .map((u) => ({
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
      })
    }));

  const items = (raw.items || [])
    .filter((it) => !String(it.apiName || '').toLowerCase().includes('radiant'))
    .slice()
    .sort((a, b) => (a.avgPlacement || 9) - (b.avgPlacement || 9))
    .map((it) => {
      const lowApi = String(it.apiName || '').toLowerCase();
      const cat = lowApi.includes('artifact')
        ? 'Tạo Tác Ornn'
        : (lowApi.includes('emblem') ? 'Ấn Tộc Hệ' : (it.category || 'Đồ Hoàn Chỉnh'));
      return {
        apiName: it.apiName,
        nameVI: it.nameVI,
        category: cat,
        tier: it.tier || 'B',
        avgPlacement: it.avgPlacement || 4.3,
        winRate: it.winRate || 12.5,
        top4Rate: it.top4Rate || 52.0,
        descVI: it.descVI || '',
        compositionVI: it.compositionVI || [],
        recipe: resolveRecipe(it, lookups.itemByNameVI),
        topHolders: (it.topHoldersVI || []).slice(0, 5).map((holderName) => {
          const hu = lookups.unitByNameVI.get(holderName);
          return {
            apiName: hu?.apiName || '',
            nameVI: holderName,
            cost: hu?.cost || 4,
            iconUrl: hu ? unitIconUrl(hu.apiName) : null
          };
        }),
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
      rounds: a.rounds || ['2-1', '3-2', '4-2'],
      descVI: a.descVI || '',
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

  cachedDatabase = {
    tftSet: raw.tftSet || 'TFTSet19',
    syncedAtISO: raw.syncedAtISO || new Date().toISOString(),
    totalMatchesAnalyzed: raw.totalMatchesAnalyzed || 0,
    counts: {
      comps: comps.length,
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
    units,
    items,
    artifacts,
    augments,
    traits,
    encounters: extras.encounters || [],
    cashoutTables: CASHOUT_TABLES,
    earlyOpeners
  };
  return cachedDatabase;
}
