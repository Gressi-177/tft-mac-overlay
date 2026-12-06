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

export function buildEarlyOpeners(comps, unitByApi, itemByNameVI) {
  const seenKeys = new Set();
  const openers = [];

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
      const holderItems = holder && holder.holderApi === api ? holder.itemsVI : [];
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

    // Find top traits active on this opener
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
      level: chosenStep.targetLevel || 4,
      stageHint: chosenStep.stageHint || '2-1 → 2-5',
      streakStyle: damageTag.includes('AP') && !damageTag.includes('AD') ? 'Phép giữ máu' : (damageTag === 'AD' ? 'STVL Đè Vòng' : 'Linh Hoạt'),
      holderNote: holder
        ? `${unitByApi.get(holder.holderApi)?.nameVI || holder.holderApi} cầm đồ tạm${holder.forCarryNameVI ? ` cho ${holder.forCarryNameVI}` : ''}`
        : `Dùng tướng 2★ sớm cầm đồ đa dụng giữ máu`,
      units,
      positions,
      pivotComps: [
        {
          id: comp.id,
          title: comp.title,
          tier: comp.tier,
          avgPlacement: comp.avgPlacement,
          style: comp.style
        }
      ]
    });

    if (openers.length >= 9) break;
  }

  return openers;
}
