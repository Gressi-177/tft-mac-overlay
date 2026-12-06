import fs from 'node:fs';
import path from 'node:path';
import { REPO_ROOT } from './db.mjs';

export const CASHOUT_TABLES = [
  {
    id: 'truedamage_bling',
    title: 'True Damage · Đổi Bling',
    subtitle: 'Chọn Mặt A (tích khi thắng) hoặc Mặt B (tích khi thua). Cứ 4 vòng mở hũ hoặc giữ tiếp để nâng bậc.',
    tiers: [
      { label: 'Bậc 0 (0+ Bling)', approxGold: '≈ 1v', rewards: ['50% Nam Châm Ma Thuật', '50% Búa Rèn'] },
      { label: 'Bậc 1 (30+ Bling)', approxGold: '≈ 2v', rewards: ['33% ×2 Vàng', '33% Tướng 2 vàng', '33% Qiyana / Sen'] },
      { label: 'Bậc 2 (60+ Bling)', approxGold: '≈ 5v', rewards: ['33% Tướng 3 vàng + 2 vàng', '33% ×5 Vàng', '33% Máy Sao Chép Cỡ Nhỏ'] },
      { label: 'Bậc 3 (100+ Bling)', approxGold: '≈ 8v', rewards: ['25% Mảnh Trang Bị', '25% ×9 Vàng', '25% ×3 Tướng 3 vàng', '25% ×2 Tướng 3 vàng + 3v'] },
      { label: 'Bậc 4 (150+ Bling)', approxGold: '≈ 12v', rewards: ['25% ×2 Tướng 3v + 6v', '25% Mảnh Đồ + 6v', '25% Qiyana / Ekko + Vàng', '25% Gói Mảnh + 4v'] },
      { label: 'Bậc 5 (220+ Bling)', approxGold: '≈ 22v', rewards: ['40% Đồ Hoàn Chỉnh + 8v', '30% Gói Tạo Tác Ornn', '30% Máy Sao Chép Tướng + 10v'] },
      { label: 'Bậc 6 (320+ Bling)', approxGold: '≈ 45v+', rewards: ['40% Trang Bị Ánh Sáng + 18v', '30% Vương Miện Chiến Thuật + 12v', '30% Ấn Độc Nhất + 2 Tướng 5v'] }
    ]
  },
  {
    id: '8bit_highscore',
    title: '8-Bit · Phá Kỷ Lục',
    subtitle: 'Tích tổng sát thương gây ra của cả đội qua các giao tranh để mở khóa mốc máy thùng.',
    tiers: [
      { label: 'Mốc 1–3 (Khởi động)', approxGold: '≈ 4v', rewards: ['Sát thương cộng thêm cho tướng 8-Bit', 'Hộp vàng nhỏ + Mảnh đồ'] },
      { label: 'Mốc 4–6 (Tăng tốc)', approxGold: '≈ 14v', rewards: ['1–2 Trang Bị Thành Phần', 'Tướng 4v (Caitlyn /Corki / Ezreal)'] },
      { label: 'Mốc 7–9 (Nổ thưởng)', approxGold: '≈ 32v', rewards: ['Gói Tạo Tác + Máy Sao Chép Tướng', '16–24 Vàng trực tiếp'] },
      { label: 'Grand Jackpot (345.678)', approxGold: '≈ 120v+', rewards: ['Máy Quay Vô Tận: Rớt liên tục Vàng, Đồ Ánh Sáng & Xẻng mỗi vòng!'] }
    ]
  },
  {
    id: 'hyperpop_hype',
    title: 'Hyperpop · Cấp Phấn Khích',
    subtitle: 'Tăng Tốc Độ Đánh và Năng Lượng khi đồng minh hạ gục hoặc thi triển, mở hũ khi đạt mốc Phấn Khích.',
    tiers: [
      { label: 'Bậc 10–25 Hype', approxGold: '≈ 3v', rewards: ['+8% Tốc đánh & 6 Mana cho Hyperpop', 'Vàng rớt sau giao tranh'] },
      { label: 'Bậc 50 Hype', approxGold: '≈ 11v', rewards: ['Mảnh Trang Bị tự chọn', 'Tướng Hyperpop ngẫu nhiên'] },
      { label: 'Bậc 80–100 Hype', approxGold: '≈ 28v', rewards: ['Đồ Hoàn Chỉnh + Ấn Hyperpop', 'Máy Sao Chép Tướng'] }
    ]
  },
  {
    id: 'tf_draw',
    title: 'Twisted Fate · Rút Bài Định Mệnh',
    subtitle: 'Khi kích hoạt Twisted Fate, rút ngẫu nhiên Bài Xanh / Bài Đỏ / Bài Vàng hoặc Bộ Bài Hoàng Kim cuối trận.',
    tiers: [
      { label: 'Bài Xanh (Blue Card)', approxGold: 'Mana & Econ', rewards: ['Hồi năng lượng cho toàn đội + Tặng Vàng đầu vòng'] },
      { label: 'Bài Đỏ (Red Card)', approxGold: 'Sát thương lan', rewards: ['Đòn đánh nổ lan + Có tỷ lệ rớt Hộp Trang Bị Thành Phần'] },
      { label: 'Bài Vàng (Gold Card)', approxGold: 'Choáng & Vàng', rewards: ['Làm choáng mục tiêu + Tỉ lệ cao rớt 4–6 Vàng / Sao Chép'] },
      { label: 'Bộ Đặc Biệt: BỐN! / Lucky 7s', approxGold: 'Hiếm · Kim Cương', rewards: ['44 Vàng / 4 Trang Bị Thành Phần / Hoặc nâng 1 tướng 3★ tức thì'] }
    ]
  },
  {
    id: 'heartsteel_cashout',
    title: 'Heartsteel · Rút Tim Đặt Cược',
    subtitle: 'Tích Trái Tim khi hạ gục tướng địch hoặc khi thua. Mỗi 4 vòng tự nổ hoặc bấm Nâng Cược để nhân đôi rủi ro.',
    tiers: [
      { label: '20–59 Tim', approxGold: '≈ 5v', rewards: ['2–5 Vàng', 'Hoặc 1 Mảnh Trang Bị ngẫu nhiên'] },
      { label: '60–129 Tim', approxGold: '≈ 14v', rewards: ['2 Mảnh Trang Bị + 4 Vàng', 'Hoặc Tướng Heartsteel 4v + Vàng'] },
      { label: '130–249 Tim', approxGold: '≈ 28v', rewards: ['1 Đồ Hoàn Chỉnh + 10 Vàng + Ấn Heartsteel', 'Hoặc Gói Tạo Tác Ornn + 8 Vàng'] },
      { label: '250–499 Tim', approxGold: '≈ 52v', rewards: ['Trang Bị Ánh Sáng + Máy Sao Chép + 20 Vàng', 'Vương Miện Chiến Thuật + 15 Vàng'] },
      { label: '500+ Tim (Nổ Hũ Cực Đại)', approxGold: '≈ 110v+', rewards: ['×2 Trang Bị Ánh Sáng + Vương Miện + Tướng 5v 2★ + 35 Vàng!'] }
    ]
  },
  {
    id: 'scuttle_treasure',
    title: 'Kho Báu Khai Quật & Tiệc Cua',
    subtitle: 'Cơ chế Kỳ Ngộ vòng quái đặc biệt Set 19 cho lượng vàng và trang bị vượt trội.',
    tiers: [
      { label: 'Kho Báu Vòng Quái (3-7 / 4-7)', approxGold: '≈ 18v', rewards: ['2 Gói Trang Bị Thành Phần + Búa Rèn + Nam Châm Ma Thuật', 'Tỷ lệ xuất hiện Ấn Tộc Hệ hiếm'] },
      { label: 'Tiệc Cua Kỳ Ngộ (Crab Rave)', approxGold: '≈ 35v+', rewards: ['Cua Nhảy bổ sung ở Vòng 5-7/6-7 rất mạnh nhưng rớt Đồ Ánh Sáng + 15+ Vàng'] }
    ]
  }
];

export function loadSet19ExtrasFile() {
  const filePath = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'set19_extras.json');
  if (!fs.existsSync(filePath)) {
    return { encounters: [], unitAltItemsByComp: {} };
  }
  try {
    return JSON.parse(fs.readFileSync(filePath, 'utf8'));
  } catch {
    return { encounters: [], unitAltItemsByComp: {} };
  }
}

const COMPONENT_META_BY_NAME = {
  'Kiếm B.F.': { apiName: 'DA_Component_BFSword', shortLabel: 'Kiếm' },
  'Cung Gỗ': { apiName: 'DA_Component_RecurveBow', shortLabel: 'Cung' },
  'Gậy Quá Khổ': { apiName: 'DA_Component_NeedlesslyLargeRod', shortLabel: 'Gậy' },
  'Nước Mắt Nữ Thần': { apiName: 'DA_Component_TearOfTheGoddess', shortLabel: 'Nước Mắt' },
  'Giáp Lưới': { apiName: 'DA_Component_ChainVest', shortLabel: 'Giáp' },
  'Áo Choàng Bạc': { apiName: 'DA_Component_NegatronCloak', shortLabel: 'Áo Choàng' },
  'Đai Khổng Lồ': { apiName: 'DA_Component_GiantsBelt', shortLabel: 'Đai' },
  'Găng Đấu Tập': { apiName: 'DA_Component_SparringGloves', shortLabel: 'Găng' }
};

function openerConditionMeta(comp, compCounts) {
  const dmg = String(comp.damageType || '');
  const style = String(comp.style || '').toLowerCase();
  const topCompNames = (compCounts || []).slice(0, 3).map((x) => x.nameVI);

  if (style.includes('reroll') || comp.title.toLowerCase().includes('kobuko') || comp.title.toLowerCase().includes('malzahar')) {
    return {
      category: 'econ',
      label: 'Chuỗi / Reroll Tích Vốn',
      fallbackComponents: ['Đai Khổng Lồ', 'Nước Mắt Nữ Thần', 'Găng Đấu Tập']
    };
  }
  if (dmg === 'AD') {
    return {
      category: 'ad',
      label: 'Kiếm / Cung (STVL)',
      fallbackComponents: ['Kiếm B.F.', 'Cung Gỗ', 'Găng Đấu Tập']
    };
  }
  if (dmg === 'AP') {
    return {
      category: 'ap',
      label: 'Nước Mắt / Gậy (Phép)',
      fallbackComponents: ['Nước Mắt Nữ Thần', 'Gậy Quá Khổ', 'Đai Khổng Lồ']
    };
  }
  const hasTankHeavy = topCompNames.includes('Giáp Lưới') && topCompNames.includes('Đai Khổng Lồ');
  if (hasTankHeavy) {
    return {
      category: 'tank',
      label: 'Đai / Giáp (Đấu Sĩ · Dễ Flex)',
      fallbackComponents: ['Đai Khổng Lồ', 'Giáp Lưới', 'Áo Choàng Bạc']
    };
  }
  return {
    category: 'flex',
    label: 'Linh Hoạt (AD / AP)',
    fallbackComponents: ['Đai Khổng Lồ', 'Kiếm B.F.', 'Gậy Quá Khổ']
  };
}

export function buildEarlyOpeners(comps, unitByApi, itemByNameVI) {
  const seenKeys = new Set();
  const openers = [];
  const slammableFallbacks = {
    ad: ['Vô Cực Kiếm', 'Cung Xanh', 'Ngọn Giáo Shojin'],
    ap: ['Bùa Xanh', 'Găng Bảo Thạch', 'Ngọn Giáo Shojin'],
    tank: ['Giáp Máu Warmog', 'Thú Tượng Thạch Giáp', 'Áo Choàng Lửa'],
    econ: ['Thú Tượng Thạch Giáp', 'Nỏ Sét', 'Áo Choàng Lửa'],
    flex: ['Áo Choàng Lửa', 'Giáp Máu Warmog', 'Ngọn Giáo Shojin']
  };

  for (const comp of comps) {
    if (!Array.isArray(comp.steps) || comp.steps.length === 0) continue;
    const step0 = comp.steps[0];
    const step1 = comp.steps[1] || step0;
    const chosenStep = (step1.unitApis && step1.unitApis.length >= 4 && step1.unitApis.length <= 6) ? step1 : step0;
    if (!chosenStep || !chosenStep.unitApis || chosenStep.unitApis.length < 3) continue;

    const unitApis = chosenStep.unitApis.slice(0, 5);
    const sig = [...unitApis].sort().join(',');
    if (seenKeys.has(sig)) continue;
    seenKeys.add(sig);

    const holder = (chosenStep.itemHolders && chosenStep.itemHolders[0]) || null;
    const units = unitApis.map((api) => {
      const u = unitByApi.get(api);
      const holderItems = holder && holder.holderApi === api ? (holder.itemsVI || (holder.items || []).map((x) => x.nameVI || x)) : [];
      return {
        apiName: api,
        nameVI: u?.nameVI || api.replace(/^DA_/, '').replace(/19$/, ''),
        cost: u?.cost || 1,
        traitsVI: u?.traitsVI || [],
        iconUrl: `https://cdn.metatft.com/file/metatft/champions/${String(api).toLowerCase()}.png`,
        items: (holderItems || []).slice(0, 3).map((nm) => {
          const it = itemByNameVI.get(nm);
          return {
            nameVI: nm,
            iconUrl: it ? `https://cdn.metatft.com/file/metatft/items/${String(it.apiName).toLowerCase()}.png` : null
          };
        })
      };
    });

    const tMap = new Map();
    for (const u of units) {
      for (const t of u.traitsVI || []) {
        tMap.set(t, (tMap.get(t) || 0) + 1);
      }
    }
    const activeTraits = Array.from(tMap.entries())
      .filter(([, cnt]) => cnt >= 2)
      .sort((a, b) => b[1] - a[1])
      .slice(0, 3)
      .map(([n, c]) => `${c} ${n}`);

    const cond = openerConditionMeta(comp, comp.componentCounts);
    const openerCompNames = Array.from(new Set([
      ...(comp.componentCounts || []).slice(0, 3).map((x) => x.nameVI),
      ...cond.fallbackComponents
    ])).filter((nm) => COMPONENT_META_BY_NAME[nm]).slice(0, 3);

    const recommendedComponents = openerCompNames.map((nm) => ({
      nameVI: nm,
      shortLabel: COMPONENT_META_BY_NAME[nm].shortLabel,
      apiName: COMPONENT_META_BY_NAME[nm].apiName,
      iconUrl: `https://cdn.metatft.com/file/metatft/items/${COMPONENT_META_BY_NAME[nm].apiName.toLowerCase()}.png`
    }));

    const slamNames = Array.from(new Set([
      ...((holder?.items || []).map((x) => x.nameVI || x)),
      ...((holder?.itemsVI) || []),
      ...(slammableFallbacks[cond.category] || [])
    ])).filter(Boolean).slice(0, 2);

    const slammableItems = slamNames.map((nm) => {
      const it = itemByNameVI.get(nm);
      return {
        nameVI: nm,
        iconUrl: it ? `https://cdn.metatft.com/file/metatft/items/${String(it.apiName).toLowerCase()}.png` : null
      };
    });

    // TFTFlow Multi-Branch Pivot Matching: find 2-3 late-game comps sharing early units OR slammed component lines
    const openerUnitSet = new Set(unitApis);
    const openerCompSet = new Set(openerCompNames);
    const pivotCandidates = comps
      .filter((cand) => cand.id === comp.id || (cand.tier === 'S' || cand.tier === 'A'))
      .map((cand) => {
        const candUnits = new Set((cand.units || []).map((u) => u.apiName));
        let unitOverlap = 0;
        for (const a of openerUnitSet) if (candUnits.has(a)) unitOverlap++;
        const candComps = new Set((cand.componentCounts || []).slice(0, 4).map((x) => x.nameVI));
        let compOverlap = 0;
        for (const cn of openerCompSet) if (candComps.has(cn)) compOverlap++;
        const sameDmg = cand.damageType === comp.damageType ? 1 : 0;
        const score = (cand.id === comp.id ? 50 : 0) + unitOverlap * 8 + compOverlap * 7 + sameDmg * 5 + (cand.tier === 'S' ? 4 : 0);
        return { cand, unitOverlap, compOverlap, score };
      })
      .filter((x) => x.cand.id === comp.id || x.unitOverlap >= 1 || x.compOverlap >= 2)
      .sort((a, b) => b.score - a.score || a.cand.avgPlacement - b.cand.avgPlacement)
      .slice(0, 3)
      .map(({ cand, compOverlap }) => ({
        id: cand.id,
        title: cand.title,
        tier: cand.tier,
        avgPlacement: cand.avgPlacement,
        style: cand.style,
        damageType: cand.damageType,
        sharedReason: cand.id === comp.id ? 'Nhánh chính' : (compOverlap >= 2 ? 'Chung đồ chuẩn' : 'Chung khung sớm')
      }));

    const damageTag = comp.damageType || 'AD / AP';
    const positions = (chosenStep.positions && chosenStep.positions.length)
      ? chosenStep.positions
      : unitApis.map((api, idx) => ({
          unitApi: api,
          row: idx < Math.ceil(unitApis.length / 2) ? 0 : 3,
          col: (idx % 3) * 2 + 1
        }));

    openers.push({
      id: `opener_${openers.length + 1}`,
      title: activeTraits.length ? `Khung ${activeTraits.slice(0, 2).join(' · ')}` : `Mở bài ${comp.title}`,
      conditionCategory: cond.category,
      conditionLabel: cond.label,
      recommendedComponents,
      slammableItems,
      level: chosenStep.targetLevel || 4,
      stageHint: chosenStep.stageHint || '2-1 → 2-5',
      streakStyle: damageTag.includes('AP') && !damageTag.includes('AD') ? 'Phép giữ máu' : (damageTag === 'AD' ? 'STVL Đè Vòng' : 'Linh Hoạt'),
      holderNote: holder
        ? `${unitByApi.get(holder.holderApi)?.nameVI || holder.holderApi} cầm đồ tạm${holder.forCarryNameVI ? ` cho ${holder.forCarryNameVI}` : ''}`
        : `Dùng tướng 2★ sớm cầm đồ đa dụng giữ máu`,
      units,
      positions,
      pivotComps: pivotCandidates
    });

    if (openers.length >= 12) break;
  }

  return openers;
}
