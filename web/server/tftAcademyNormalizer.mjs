const ROLE_VI_MAP = {
  'Magic Caster': 'Phép Chủ Lực',
  'Magic Tank': 'Đỡ Đòn Phép',
  'Magic Fighter': 'Đấu Sĩ Phép',
  'Magic Marksman': 'Xạ Thủ Phép',
  'Magic Assassin': 'Sát Thủ Phép',
  'Magic Specialist': 'Hỗ Trợ / Đa Dụng Phép',
  'Attack Carry': 'Xạ Thủ SMCK',
  'Attack Marksman': 'Xạ Thủ SMCK',
  'Attack Fighter': 'Đấu Sĩ SMCK',
  'Attack Tank': 'Đỡ Đòn Vật Lý',
  'Attack Caster': 'Kỹ Năng SMCK',
  'Attack Assassin': 'Sát Thủ SMCK',
  'Attack Specialist': 'Đa Dụng SMCK'
};

const STICKER_TO_TREND = {
  0: 'stable',
  1: 'new',
  2: 'rising',
  3: 'falling',
  9: 'situational_prismatic',
  10: 'situational_gold',
  11: 'situational_silver'
};

const AUG_CAT_VI = {
  ECON: 'Kinh tế',
  ITEMS: 'Trang bị',
  COMBAT: 'Giao tranh',
  EMBLEM: 'Ấn Tộc/Hệ',
  HERO: 'Lõi Anh Hùng'
};

function stripHotkeys(text) {
  return String(text || '')
    .replace(/\bBấm\s+[FD]\s+(để\s+)?/gi, 'Lên cấp ')
    .replace(/\[[FD]\]\s*/g, '')
    .replace(/\s{2,}/g, ' ')
    .trim();
}

function classifyItemBucket(apiName, itemObj) {
  const low = String(apiName || '').toLowerCase();
  const cat = String(itemObj?.category || '').toLowerCase();
  if (low.includes('component_')) return 'component';
  if (low.includes('radiant') || cat.includes('ánh sáng')) return 'radiant';
  if (low.includes('emblem') || cat.includes('ấn')) return 'emblem';
  if (low.includes('artifact') || cat.includes('tạo tác') || cat.includes('đặc biệt')) return 'artifact';
  return 'craftable';
}

function latestNonEmptyRowsBy(rows, keyFn) {
  const grouped = new Map();
  for (const row of rows || []) {
    const key = keyFn(row);
    const tierObj = row?.tier || {};
    const totalCount = Object.values(tierObj).reduce((acc, arr) => acc + (Array.isArray(arr) ? arr.length : 0), 0);
    if (totalCount === 0) continue;
    const prev = grouped.get(key);
    if (!prev || String(row.updated || '') > String(prev.updated || '')) {
      grouped.set(key, row);
    }
  }
  return grouped;
}

function extractSpecialHintsVI(guide, unitByApi) {
  const rawAll = `${guide.augmentsTip || ''} ${(guide.tips || []).map((t) => t.tip || '').join(' ')}`.toLowerCase();
  const hints = [];

  if (rawAll.includes('roll 4 times') || rawAll.includes('unlock seraphine')) {
    hints.push('Đổi cửa hàng 4 lần trước Đi Chợ 2-4 (không mua XP) để mở Seraphine Indie sớm');
  }
  if (rawAll.includes('unlock evelynn') || rawAll.includes('evelynn in stage 1')) {
    hints.push('Có thể mở khóa Evelynn ngay ở vòng quái Stage 1');
  }
  if (rawAll.includes('amumu') && rawAll.includes('adjacent')) {
    hints.push('Đặt Amumu đứng tách ô không kề đồng minh để kích nội tại Emo');
  }
  if (rawAll.includes('smeech') && rawAll.includes('9 traits')) {
    hints.push('Nhớ kích đủ 9 Tộc/Hệ không độc nhất trước khi xả vàng Cấp 9 để mở Smeech');
  } else if (rawAll.includes('unlock smeech')) {
    hints.push('Ưu tiên kẹp Heartsteel/Jazz hoặc bộ 9 hệ mở Smeech trước khi chốt bàn cuối');
  }
  if (rawAll.includes('unlock alune')) {
    hints.push('Giữ Neeko sớm và hoàn thành mở khóa Alune trước vòng xả vàng Cấp 8');
  }
  if (rawAll.includes('unlock thresh')) {
    hints.push('Mở bài bằng Renata + Nasus hoặc tank cầm đồ để mở khóa Thresh sớm');
  }
  if (rawAll.includes('b-side') || rawAll.includes('true damage')) {
    hints.push('Linh hoạt đổi True Damage Mặt A (giữ chuỗi thắng) ↔ Mặt B (lỗ nhẹ tích Bling)');
  }
  if (rawAll.includes('gwen') && rawAll.includes('clump')) {
    hints.push('Tụ đội hình quanh Gwen để tối đa giá trị màn sương khi không gặp bài nổ lan mạnh');
  }
  if (rawAll.includes('decibel')) {
    hints.push('Chia đều cấp Decibel giữa SMCK và Máu để tránh giảm hiệu suất cộng dồn');
  }
  if (rawAll.includes('illbeats') && (rawAll.includes('ap') || rawAll.includes('hp'))) {
    hints.push('Chia cân bằng nốt ILLBEATS giữa SMPT và Máu');
  }
  if (rawAll.includes('bard') && rawAll.includes('horn')) {
    hints.push('Tuyệt đối không lắp Còi Bard khi dùng Bard gây sát thương');
  }
  if (rawAll.includes('annie loses her anti-heal')) {
    hints.push('Lưu ý Annie Lõi Anh Hùng sẽ mất hiệu ứng giảm hồi máu — cần tự ghép Quỷ Thư / Giáp Lửa');
  }
  if (rawAll.includes('pyke') && (rawAll.includes('85') || rawAll.includes('econ'))) {
    hints.push('Giữ mốc vàng cao hoặc lấy thêm Lõi Kinh tế cuối trận để mở khóa Pyke');
  }
  if (rawAll.includes('yone is often fake')) {
    hints.push('Yone khá yếu về cuối trận — sẵn sàng thay bằng các tướng 5 vàng 2★ khi lên Cấp 9');
  }
  if (rawAll.includes('transfer neeko items onto evelynn')) {
    hints.push('Cuối trận chuyển trang bị từ Neeko sang Evelynn 3★ nếu lên được');
  }
  if (rawAll.includes('prodigy emblem')) {
    hints.push('Có Ấn Phi Thường giúp đội hình nhảy vọt +1 bậc sức mạnh');
  }
  if (rawAll.includes('pentakill emblem')) {
    hints.push('Ấn Pentakill giúp đẩy nhanh số cấp sao mở khóa Mordekaiser');
  }
  if (rawAll.includes('heartsteel emblem') || rawAll.includes('hearthsteel emblem')) {
    hints.push('Chỉ nên chốt cứng khi có Ấn Heartsteel sớm; ưu tiên Bias cho Alune và Yone/Aphelios');
  }

  // Also include unlock hints for high-cost unlock units present in finalComp
  for (const fc of guide.finalComp || []) {
    const u = unitByApi.get(fc.apiName);
    if (u?.unlockVI && u.cost >= 4 && hints.length < 3) {
      const shortUnlock = `${u.nameVI} (${u.cost}v): ${u.unlockVI}`;
      if (!hints.some((h) => h.includes(u.nameVI))) {
        hints.push(shortUnlock);
      }
    }
  }
  return hints.slice(0, 3);
}

function synthesizeStageNotesVI(guide, { earlyHolders, maxCapSwaps, altBuilds, unitByApi, itemByApi }) {
  const style = String(guide.style || '4-Cost Fast 8');
  const styleLow = style.toLowerCase();
  const augPriorityVI = (guide.augmentTypes || []).map((t) => AUG_CAT_VI[t] || t).join(' › ');

  const itemHolder = earlyHolders.find((h) => h.itemsVI.length > 0) || earlyHolders[0];
  const holderNames = [...new Set(earlyHolders.map((h) => unitByApi.get(h.holderApi)?.nameVI).filter(Boolean))];
  const finalCarries = [...new Set(
    (guide.finalComp || [])
      .filter((u) => (u.items || []).length >= 2 || u.apiName === guide.mainChampion?.apiName)
      .map((u) => unitByApi.get(u.apiName)?.nameVI)
      .filter(Boolean)
  )];
  const mainCarryName = unitByApi.get(guide.mainChampion?.apiName)?.nameVI || finalCarries[0] || 'chủ lực chính';
  const holderLine = itemHolder
    ? `${unitByApi.get(itemHolder.holderApi)?.nameVI || itemHolder.holderApi}${itemHolder.itemsVI.length ? ` cầm ${itemHolder.itemsVI.slice(0, 2).join(' + ')}` : ''}`
    : 'tướng rẻ 2★ giữ máu';

  const specialHints = extractSpecialHintsVI(guide, unitByApi);
  const tierPrefix = guide.tier === 'X'
    ? 'Bài tình huống (cần đúng Lõi / Ấn mở đầu) · '
    : '';

  const generalParts = [
    `${tierPrefix}Lối đánh ${style}${augPriorityVI ? ` · Ưu tiên Lõi: ${augPriorityVI}` : ''}.`
  ];
  if (specialHints.length) generalParts.push(specialHints.join('. ') + '.');

  let stage2VI = '';
  let stage3VI = '';
  let stage4VI = '';

  if (styleLow.includes('1-cost reroll')) {
    stage2VI = `Không mua kinh nghiệm ở Stage 2, giữ khung ${holderNames.slice(0, 4).join(', ') || '1 vàng'} và để ${holderLine} đè máu đầu trận.`;
    stage3VI = `Slow-roll phần vàng dư trên 50v ở Cấp 4–5 để chốt chủ lực 1 vàng 3★ (${mainCarryName}) trước khi đẩy Cấp 6.`;
    stage4VI = `Hoàn tất các quân 3★ còn lại ở Cấp 6 rồi đẩy cấp bổ sung tuyến trước và Tộc/Hệ cuối trận.`;
  } else if (styleLow.includes('2-cost reroll')) {
    stage2VI = `Mở bài giữ chuỗi với ${holderNames.slice(0, 4).join(', ') || 'tướng 1-2 vàng'}, ghép đồ sớm lên ${holderLine}.`;
    stage3VI = `Lên Cấp 6 ở 3-2, giữ đáy 50v để slow-roll ${mainCarryName} 3★ cùng dàn chống chịu 2 vàng.`;
    stage4VI = `Sau khi chốt ${mainCarryName} 3★ (hoặc máu xuống dưới 35), đẩy Cấp 7–8 kẹp nốt khung hoàn chỉnh.`;
  } else if (styleLow.includes('3-cost reroll')) {
    stage2VI = `Chơi giữ máu ở Stage 2 với ${holderNames.slice(0, 4).join(', ') || 'khung 2★'} và ${holderLine}. Hạn chế đổi cửa hàng sớm.`;
    stage3VI = `Lên Cấp 6 ở 3-2 giữ 50 vàng; đẩy Cấp 7 ở 3-5/4-1 để bắt đầu slow-roll tìm ${mainCarryName} 3★.`;
    stage4VI = `Chốt 2★ ổn định ở 4-1 rồi slow-roll trên 50v nâng ${mainCarryName} lên 3★; dư đồ đẩy Cấp 8 kẹp thêm hỗ trợ.`;
  } else if (styleLow.includes('fast 9')) {
    stage2VI = `Chơi chuỗi thắng hoặc ghép đồ đa dụng sớm trên ${holderLine} (${holderNames.slice(0, 4).join(', ') || 'khung giữ máu'}).`;
    stage3VI = `Lên Cấp 6 ở 3-2, giữ cứng 50v và lấy Lõi Kinh Tế/Trang bị để bảo toàn >65 máu qua Stage 3.`;
    stage4VI = `Nếu máu khỏe, nhịn roll ở Cấp 8 để đẩy thẳng Cấp 9 vào 4-7/5-1 xả vàng chốt dàn 5-7 vàng (${finalCarries.slice(0, 3).join(', ')}).`;
  } else {
    // 4-Cost Fast 8
    stage2VI = `Mở bài bằng khung ${holderNames.slice(0, 4).join(', ') || '2★ giữ máu'} và cho ${holderLine} cầm hộ đồ cho ${mainCarryName}.`;
    stage3VI = `Lên Cấp 6 ở 3-2, tích chặt lợi tức 50 vàng (không xả tiền ở Cấp 6–7) và gom sẵn các quân cầu nối.`;
    stage4VI = `Lên Cấp 8 ở 4-2 xả vàng chốt ${finalCarries.slice(0, 2).join(' & ') || mainCarryName} 2★ + chống chịu 4 vàng 2★; ổn định rồi mới đẩy Cấp 9.`;
  }

  if (maxCapSwaps.length > 0) {
    const capText = maxCapSwaps.slice(0, 2).map((sw) => {
      const toNm = unitByApi.get(sw.toUnitApi)?.nameVI || sw.toUnitApi;
      const fromNames = [...new Set(
        sw.fromUnitApis
          .filter((a) => a !== sw.toUnitApi)
          .map((a) => unitByApi.get(a)?.nameVI || a)
          .filter((nm) => nm && nm !== toNm)
      )];
      if (fromNames.length > 0) {
        return `bỏ ${fromNames.join('/')} ➔ thay ${toNm}`;
      }
      return `lên Cấp 9 kẹp ${toNm}`;
    }).join(', ');
    stage4VI += ` Mở trần cuối trận: ${capText}.`;
  }
  if (altBuilds.length > 0) {
    const firstAlt = altBuilds[0];
    const uNm = unitByApi.get(firstAlt.unitApi)?.nameVI || firstAlt.unitNameVI;
    if (uNm && firstAlt.itemsVI.length) {
      generalParts.push(`Biến thể Tạo Tác/Ấn: ${uNm} (${firstAlt.itemsVI.slice(0, 3).join(' + ')}).`);
    }
  }

  return {
    generalVI: stripHotkeys(generalParts.join(' ')),
    stage2VI: stripHotkeys(stage2VI),
    stage3VI: stripHotkeys(stage3VI),
    stage4VI: stripHotkeys(stage4VI)
  };
}

export function buildTFTAcademySeedPayload({
  seedSnapshot,
  compsData,
  augmentsData,
  itemsData,
  championsData
}) {
  const units = seedSnapshot?.units || [];
  const items = seedSnapshot?.items || [];
  const augments = seedSnapshot?.augments || [];

  const unitByApi = new Map(units.map((u) => [u.apiName, u]));
  const itemByApi = new Map(items.map((it) => [it.apiName, it]));
  const augByApi = new Map(augments.map((a) => [a.apiName, a]));

  // Add 10 base components into item lookup for carousel/recipe resolution
  const componentMap = {
    DA_Component_BFSword: 'Kiếm B.F.',
    DA_Component_RecurveBow: 'Cung Gỗ',
    DA_Component_NeedlesslyLargeRod: 'Gậy Quá Khổ',
    DA_Component_TearOfTheGoddess: 'Nước Mắt Nữ Thần',
    DA_Component_ChainVest: 'Giáp Lưới',
    DA_Component_NegatronCloak: 'Áo Choàng Bạc',
    DA_Component_GiantsBelt: 'Đai Khổng Lồ',
    DA_Component_SparringGloves: 'Găng Đấu Tập',
    DA_Component_Spatula: 'Xẻng Vàng',
    DA_Component_FryingPan: 'Chảo Vàng'
  };

  // 1. Augment stage tiers (2-1 / 3-2 / 4-2 / All)
  const augmentStageTiers = {};
  const augGrouped = latestNonEmptyRowsBy(
    augmentsData?.augments_tierlists || [],
    (r) => `${r.augmenttier || 2}::${r.stage || 'All'}`
  );
  for (const row of augGrouped.values()) {
    const stageKey = String(row.stage || 'All');
    const tierObj = row.tier || {};
    for (const rankKey of ['S', 'A', 'B', 'C']) {
      for (const augApi of tierObj[rankKey] || []) {
        if (!augApi) continue;
        if (!augmentStageTiers[augApi]) augmentStageTiers[augApi] = {};
        augmentStageTiers[augApi][stageKey] = rankKey;
      }
    }
  }

  // 2. Item pro tiers (craftables / radiants / ornns / emblems)
  const itemProTiers = {};
  const itemGrouped = latestNonEmptyRowsBy(
    itemsData?.items_tierlists || [],
    (r) => String(r.type || '')
  );
  for (const [bucket, row] of itemGrouped.entries()) {
    const tierObj = row.tier || {};
    for (const rankKey of ['S', 'A', 'B', 'C']) {
      for (const itemApi of tierObj[rankKey] || []) {
        if (!itemApi) continue;
        itemProTiers[itemApi] = { tier: rankKey, bucket };
      }
    }
  }

  // 3. 4-layer Curated Unit BIS
  const unitCuratedBIS = {};
  for (const ch of championsData?.champions || []) {
    if (!unitByApi.has(ch.apiName)) continue;
    const recList = Array.isArray(ch.recommendedItems) ? ch.recommendedItems : [];
    const craftables = [];
    const radiants = [];
    const artifacts = [];
    const emblems = [];

    for (const itApi of recList) {
      const itObj = itemByApi.get(itApi);
      if (!itObj) continue;
      const bucket = classifyItemBucket(itApi, itObj);
      if (bucket === 'craftable') {
        if (!craftables.includes(itObj.nameVI)) craftables.push(itObj.nameVI);
      } else if (bucket === 'radiant') {
        if (!radiants.includes(itObj.nameVI)) radiants.push(itObj.nameVI);
      } else if (bucket === 'artifact') {
        if (!artifacts.includes(itObj.nameVI)) artifacts.push(itObj.nameVI);
      } else if (bucket === 'emblem') {
        if (!emblems.includes(itObj.nameVI)) emblems.push(itObj.nameVI);
      }
    }

    unitCuratedBIS[ch.apiName] = {
      roleVI: ROLE_VI_MAP[ch.role] || (ch.role || 'Đa dụng'),
      coreCraftablesVI: craftables.slice(0, 3),
      flexCraftablesVI: craftables.slice(3, 6),
      radiantsVI: radiants.slice(0, 4),
      artifactsVI: artifacts.slice(0, 4),
      emblemsVI: emblems.slice(0, 2)
    };
  }

  // 4. Comp Guides
  const compGuides = [];
  for (const g of compsData?.guides || []) {
    if (g.isPublic === false) continue;

    const finalUnitApis = [];
    const carryApiSet = new Set();
    for (const fc of g.finalComp || []) {
      if (!fc?.apiName || !unitByApi.has(fc.apiName)) continue;
      if (!finalUnitApis.includes(fc.apiName)) finalUnitApis.push(fc.apiName);
      if ((fc.items || []).length >= 2) carryApiSet.add(fc.apiName);
    }
    if (g.mainChampion?.apiName && unitByApi.has(g.mainChampion.apiName)) {
      carryApiSet.add(g.mainChampion.apiName);
    }

    const recommendedAugmentApis = [];
    for (const entry of [...(g.overlayAugments || []), ...(g.augments || [])]) {
      if (!entry?.apiName || entry.disabled) continue;
      if (!augByApi.has(entry.apiName) && !augmentStageTiers[entry.apiName]) continue;
      if (!recommendedAugmentApis.includes(entry.apiName)) {
        recommendedAugmentApis.push(entry.apiName);
      }
    }

    const carouselApis = [];
    for (const cItem of g.carousel || []) {
      if (!cItem?.apiName) continue;
      if (itemByApi.has(cItem.apiName) || componentMap[cItem.apiName]) {
        if (!carouselApis.includes(cItem.apiName)) carouselApis.push(cItem.apiName);
      }
    }

    const earlyHolders = [];
    for (const ec of g.earlyComp || []) {
      if (!ec?.apiName || !unitByApi.has(ec.apiName)) continue;
      const itemsVI = (ec.items || [])
        .map((itApi) => itemByApi.get(itApi)?.nameVI)
        .filter(Boolean)
        .slice(0, 3);
      earlyHolders.push({
        holderApi: ec.apiName,
        stars: Number(ec.stars || 1),
        itemsVI
      });
    }

    const maxCapSwaps = [];
    const seenCapTo = new Set();
    for (const cap of [...(g.maxCap || []), ...(g.levelUpUnits || [])]) {
      if (!cap?.apiName || !unitByApi.has(cap.apiName)) continue;
      const fromUnitApis = [...new Set(
        (cap.predecessors || []).filter(
          (p) => p && p !== cap.apiName && !String(p).startsWith('TFT_Flex') && unitByApi.has(p)
        )
      )];
      const swapKey = `${cap.apiName}:${fromUnitApis.join(',')}`;
      if (seenCapTo.has(swapKey)) continue;
      seenCapTo.add(swapKey);
      const itemsVI = (cap.items || [])
        .map((itApi) => itemByApi.get(itApi)?.nameVI)
        .filter(Boolean)
        .slice(0, 3);
      maxCapSwaps.push({
        fromUnitApis,
        toUnitApi: cap.apiName,
        itemsVI
      });
    }

    const altBuilds = [];
    for (const ab of g.altBuilds || []) {
      const u = unitByApi.get(ab?.apiName);
      if (!u) continue;
      const itemsVI = (ab.items || [])
        .map((itApi) => itemByApi.get(itApi)?.nameVI)
        .filter(Boolean)
        .slice(0, 3);
      if (!itemsVI.length) continue;
      altBuilds.push({
        unitApi: u.apiName,
        unitNameVI: u.nameVI,
        itemsVI
      });
    }

    const stageNotes = synthesizeStageNotesVI(g, {
      earlyHolders,
      maxCapSwaps,
      altBuilds,
      unitByApi,
      itemByApi
    });

    compGuides.push({
      compSlug: g.compSlug || g.id,
      titleEN: g.metaTitle || g.title || g.compSlug,
      proTier: String(g.tier || 'B').toUpperCase(),
      patchTrend: STICKER_TO_TREND[Number(g.sticker ?? 0)] || 'stable',
      style: g.style || '4-Cost Fast 8',
      difficulty: g.difficulty || 'MEDIUM',
      mainChampionApi: g.mainChampion?.apiName || '',
      finalUnitApis,
      carryApis: Array.from(carryApiSet),
      augmentPriority: Array.isArray(g.augmentTypes) ? g.augmentTypes : [],
      recommendedAugmentApis,
      carouselApis,
      earlyHolders,
      maxCapSwaps,
      altBuilds,
      stageNotes
    });
  }

  return {
    source: 'TFTAcademy',
    tftSet: seedSnapshot?.tftSet || 'TFTSet19',
    syncedAtISO: new Date().toISOString(),
    augmentStageTiers,
    itemProTiers,
    unitCuratedBIS,
    compGuides
  };
}
