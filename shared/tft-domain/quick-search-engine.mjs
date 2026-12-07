import { normalizeText, isUnlockableUnit } from './text-normalizer.mjs';
import { encodeTeamCode } from './team-code-codec.mjs';

export const DEFAULT_CASHOUT_TABLES = [
  { id: 'truedamage_bling', title: 'True Damage (Bling)', subtitle: 'Mốc Nổ Hũ Chuỗi Thua & Điểm Phong Cách', tiers: [{ label: '100–130 Điểm', approxGold: '~22v', rewards: ['1 Máy Nhân Bản Nhỏ + 12v', '2 Mảnh Trang Bị + 8v'] }, { label: '175–210 Điểm', approxGold: '~45v', rewards: ['1 Trang Bị Hoàn Chỉnh + 20v', 'Ấn True Damage + Găng Đạo Tặc'] }, { label: '300+ Điểm', approxGold: '~90v', rewards: ['2 Trang Bị Ánh Sáng + 30v', 'Vương Miện Chiến Thuật + 5v'] }] },
  { id: 'eightbit_highscore', title: '8-Bit (Highscore)', subtitle: 'Đạt Ngưỡng Sát Thương Tích Lũy', tiers: [{ label: 'Mốc 50K–120K', approxGold: '~18v', rewards: ['1 Mảnh Đồ + 10v', 'Tướng 4v ngẫu nhiên'] }, { label: 'Mốc 200K–300K', approxGold: '~48v', rewards: ['Tạo Tác Ornn + 25v', 'Máy Nhân Bản + 2 Đồ Ghép'] }, { label: 'Mốc 450K+', approxGold: '~110v', rewards: ['Giáp Máu Ánh Sáng + 45v + 2 Máy Nhân Bản'] }] },
  { id: 'hyperpop_streak', title: 'Hyperpop (Khuấy Động)', subtitle: 'Thưởng Giao Tranh & Bệ Phóng Tốc Độ', tiers: [{ label: 'Chuỗi 4–6', approxGold: '~20v', rewards: ['Tướng Hyperpop + 14v'] }, { label: 'Chuỗi 8+', approxGold: '~50v', rewards: ['Đồ Ánh Sáng + 24v'] }] },
  { id: 'twistedfate_gambit', title: 'Twisted Fate (Tung Bài)', subtitle: 'Phần Thưởng Đỏ/Xanh/Vàng Ngẫu Nhiên', tiers: [{ label: 'Bài Vàng (6–9)', approxGold: '~24v', rewards: ['Vàng trực tiếp + Mảnh Đồ'] }, { label: 'Bài Đỏ (12+)', approxGold: '~58v', rewards: ['2 Đồ Hoàn Chỉnh + 20v'] }] },
  { id: 'heartsteel_cashout', title: 'Heartsteel (Trái Tim)', subtitle: 'Tích Trái Tim Mỗi 4 Giao Tranh (Đổ Máu Rủi Ro)', tiers: [{ label: '60–110 Tim', approxGold: '~18v', rewards: ['1 Đồ Hoàn Chỉnh / 16v'] }, { label: '130–180 Tim', approxGold: '~38v', rewards: ['2 Đồ Ghép + 18v + Tướng 4v 2★'] }, { label: '250–350 Tim', approxGold: '~75v', rewards: ['Đồ Ánh Sáng + Vương Miện + 25v'] }, { label: '500+ Tim', approxGold: '~140v', rewards: ['Toàn Đội Ánh Sáng + 3★ 5 Vàng'] }] },
  { id: 'crab_rave_treasury', title: 'Tiệc Cua / Kho Báu', subtitle: 'Vòng Quái Đặc Biệt Thưởng Lớn', tiers: [{ label: 'Stage 2-7 / 3-7', approxGold: '~20v', rewards: ['2 Mảnh Trang Bị + 10v'] }, { label: 'Stage 5-7 Cua Khổng Lồ', approxGold: '~70v', rewards: ['3 Đồ Hoàn Chỉnh + Tạo Tác Ornn + 20v'] }] }
];

function scoreMatch(q, qTokens, titleNorm, hayNorm, baseBoost) {
  if (!q) return null;
  if (titleNorm === q) return 300 + baseBoost;
  if (titleNorm.startsWith(q)) return 230 + baseBoost;
  if (titleNorm.includes(q)) return 180 + baseBoost;
  if (hayNorm.includes(q)) return 110 + baseBoost;
  if (qTokens.length >= 2 && qTokens.every((t) => hayNorm.includes(t))) return 90 + baseBoost;
  return null;
}

export function createQuickSearchIndex(metaIndex, extras = null) {
  const cashoutTables = DEFAULT_CASHOUT_TABLES;
  const encounters = extras?.encounters || metaIndex.extras?.encounters || [];
  const playbooks = metaIndex.curatedPlaybooks || [];
  const snapshot = metaIndex.snapshot;

  return {
    metaIndex,
    playbooks: playbooks.map((pb) => {
      const baseHay = normalizeText(`${pb.title} ${pb.playstyle} ${(pb.carries || []).map((c) => c.unitNameVI).join(' ')} ${(pb.unlockSecrets || []).join(' ')}`);
      return {
        pb,
        titleNorm: normalizeText(pb.title),
        hayNorm: baseHay.includes('k da') ? `${baseHay} kda` : baseHay,
        teamCode: pb.stages?.length ? encodeTeamCode(pb.stages[pb.stages.length - 1].unitApis, snapshot) : ''
      };
    }),
    comps: (snapshot.comps || []).map((c) => {
      const baseHay = normalizeText(`${c.title} ${c.style} ${(c.unitsVI || []).join(' ')}`);
      return {
        c,
        titleNorm: normalizeText(c.title),
        hayNorm: baseHay.includes('k da') ? `${baseHay} kda` : baseHay
      };
    }),
    cashouts: cashoutTables.map((t) => ({
      t,
      titleNorm: normalizeText(t.title),
      hayNorm: normalizeText(`${t.title} ${t.subtitle} ${t.tiers.map((x) => `${x.label} ${x.rewards.join(' ')}`).join(' ')} no hu cashout`)
    })),
    units: (snapshot.units || []).map((u) => ({
      u,
      titleNorm: metaIndex.unitNameNormByApi.get(u.apiName) || normalizeText(u.nameVI),
      hayNorm: metaIndex.unitSearchHaystackByApi.get(u.apiName) || normalizeText(`${u.nameVI} ${u.nameEN || ''}`)
    })),
    items: (snapshot.items || []).map((it) => ({
      it,
      isArtifact: String(it.apiName).toLowerCase().includes('artifact') || String(it.category).toLowerCase().includes('tạo tác'),
      isRadiant: String(it.apiName).toLowerCase().includes('radiant') || it.category === 'Ánh Sáng',
      titleNorm: normalizeText(it.nameVI),
      hayNorm: normalizeText(`${it.nameVI} ${it.nameEN || ''} ${it.category || ''} ${it.descVI || ''} ${(it.topHoldersVI || []).join(' ')}`)
    })),
    augments: (snapshot.augments || []).map((a) => ({
      a,
      titleNorm: metaIndex.augmentNameNormByApi.get(a.apiName) || normalizeText(a.nameVI),
      hayNorm: metaIndex.augmentSearchHaystackByApi.get(a.apiName) || normalizeText(a.nameVI)
    })),
    encounters: encounters.map((e) => ({
      e,
      titleNorm: normalizeText(e.nameVI),
      hayNorm: normalizeText(`${e.nameVI} ${e.nameEN || ''} ${e.descVI || ''} ky ngo`)
    }))
  };
}

export function searchQuickPalette(idx, query, { category = 'all', limit = 14 } = {}) {
  const trimmed = String(query || '').trim();
  const q = normalizeText(trimmed);
  const hits = [];

  if (trimmed.includes('#') && trimmed.length >= 4 && !trimmed.startsWith('#')) {
    hits.push({
      id: `player_${trimmed}`, category: 'player', title: `Tra hồ sơ kỳ thủ "${trimmed}"`,
      subtitle: 'Soi Rank, LP, Tỉ lệ Top 4, Bài tủ OTP & 20 trận gần nhất', badge: 'RIOT ID',
      detailLines: [`Xem thông số chi tiết của ${trimmed}.`],
      compIdToPin: null, teamCode: null, unitApi: null, itemApi: null, playerLookupQuery: trimmed, score: 350
    });
  }

  if (!q) {
    if (category === 'all' || category === 'comp') {
      for (const { pb, teamCode } of idx.playbooks.slice(0, 4)) {
        hits.push({
          id: `pb_${pb.id}`, category: 'comp', title: pb.title,
          subtitle: `${pb.tier} • ${pb.playstyle} • Giáo án`, badge: 'GHIM',
          detailLines: (pb.unlockSecrets || []).slice(0, 2).map((s) => `🔓 Mở khóa: ${s}`),
          compIdToPin: pb.linkedCompId || pb.id, teamCode, unitApi: pb.carries?.[0]?.unitApi || null, itemApi: null, playerLookupQuery: null, score: 200
        });
      }
    }
    if (category === 'all' || category === 'cashout') {
      for (const { t } of idx.cashouts.slice(0, 4)) {
        hits.push({
          id: `cash_${t.id}`, category: 'cashout', title: t.title, subtitle: t.subtitle, badge: 'NỔ HŨ',
          detailLines: t.tiers.map((x) => `• ${x.label} (${x.approxGold}): ${x.rewards.join(' / ')}`),
          compIdToPin: null, teamCode: null, unitApi: null, itemApi: null, playerLookupQuery: null, score: 180
        });
      }
    }
    return hits.slice(0, limit);
  }

  const qTokens = q.split(' ').filter(Boolean);
  const isUnlock = q.includes('mo khoa') || q.includes('unlock');
  const isCashout = q.includes('no hu') || q.includes('cashout') || q.includes('tim');

  if (category === 'all' || category === 'comp') {
    const seen = new Set();
    for (const { pb, titleNorm, hayNorm, teamCode } of idx.playbooks) {
      const sc = scoreMatch(q, qTokens, titleNorm, hayNorm, 45);
      if (sc !== null) {
        seen.add(pb.title);
        hits.push({ id: `pb_${pb.id}`, category: 'comp', title: pb.title, subtitle: `Hạng ${pb.tier} • ${pb.playstyle}`, badge: 'GIÁO ÁN', detailLines: (pb.commitWhen || []).slice(0, 2), compIdToPin: pb.linkedCompId || pb.id, teamCode, unitApi: pb.carries?.[0]?.unitApi || null, itemApi: null, playerLookupQuery: null, score: sc });
      }
    }
    for (const { c, titleNorm, hayNorm } of idx.comps) {
      if (seen.has(c.title)) continue;
      const sc = scoreMatch(q, qTokens, titleNorm, hayNorm, 30);
      if (sc !== null) hits.push({ id: `comp_${c.id}`, category: 'comp', title: c.title, subtitle: `Hạng ${c.proTier || c.tier} • ${c.style} • TB #${Number(c.avgPlacement ?? 4.5).toFixed(2)}`, badge: c.proTier || c.tier, detailLines: [], compIdToPin: c.id, teamCode: c.teamCode, unitApi: c.carries?.[0]?.unitApi || null, itemApi: null, playerLookupQuery: null, score: sc });
    }
  }
  if (category === 'all' || category === 'cashout') {
    for (const { t, titleNorm, hayNorm } of idx.cashouts) {
      const sc = scoreMatch(q, qTokens, titleNorm, hayNorm, isCashout ? 45 : 22);
      if (sc !== null) hits.push({ id: `cash_${t.id}`, category: 'cashout', title: t.title, subtitle: t.subtitle, badge: 'NỔ HŨ', detailLines: t.tiers.map((x) => `• ${x.label} (${x.approxGold}): ${x.rewards.join(' / ')}`), compIdToPin: null, teamCode: null, unitApi: null, itemApi: null, playerLookupQuery: null, score: sc });
    }
  }
  if (category === 'all' || category === 'unit') {
    for (const { u, titleNorm, hayNorm } of idx.units) {
      const hay = isUnlock && isUnlockableUnit(u) ? `${hayNorm} mo khoa unlock` : hayNorm;
      const sc = scoreMatch(q, qTokens, titleNorm, hay, isUnlock && isUnlockableUnit(u) ? 35 : 20);
      if (sc !== null) hits.push({ id: `u_${u.apiName}`, category: 'unit', title: `${u.nameVI} (${u.cost}v)`, subtitle: (u.traitsVI || []).join(' · '), badge: `${u.cost}V`, detailLines: u.unlockVI ? [`🔓 Mở khóa: ${u.unlockVI}`] : [], compIdToPin: null, teamCode: null, unitApi: u.apiName, itemApi: null, playerLookupQuery: null, score: sc });
    }
  }
  if (category === 'all' || category === 'item' || category === 'artifact') {
    for (const { it, isArtifact, isRadiant, titleNorm, hayNorm } of idx.items) {
      if ((category === 'artifact' && !isArtifact) || (category === 'item' && isArtifact)) continue;
      const sc = scoreMatch(q, qTokens, titleNorm, hayNorm, isArtifact ? 18 : (isRadiant ? 12 : 14));
      if (sc !== null) hits.push({ id: `it_${it.apiName}`, category: isArtifact ? 'artifact' : 'item', title: it.nameVI, subtitle: `Hạng ${it.tier} • TB #${Number(it.avgPlacement ?? 4.5).toFixed(2)}`, badge: isArtifact ? 'ORNN' : (isRadiant ? 'ÁNH SÁNG' : (it.proTier || it.tier)), detailLines: it.descVI ? [it.descVI] : [], compIdToPin: null, teamCode: null, unitApi: null, itemApi: it.apiName, playerLookupQuery: null, score: sc });
    }
  }
  if (category === 'all' || category === 'augment') {
    for (const { a, titleNorm, hayNorm } of idx.augments) {
      const sc = scoreMatch(q, qTokens, titleNorm, hayNorm, 10);
      if (sc !== null) hits.push({ id: `aug_${a.apiName}`, category: 'augment', title: a.nameVI, subtitle: `Lõi ${a.rarity} • Hạng ${a.tier}`, badge: a.tier, detailLines: [a.descVI || ''], compIdToPin: null, teamCode: null, unitApi: null, itemApi: null, playerLookupQuery: null, score: sc });
    }
  }
  if (category === 'all' || category === 'encounter') {
    for (const { e, titleNorm, hayNorm } of idx.encounters) {
      const sc = scoreMatch(q, qTokens, titleNorm, hayNorm, 12);
      if (sc !== null) hits.push({ id: `enc_${e.apiName}`, category: 'encounter', title: e.nameVI, subtitle: `Kỳ Ngộ Mùa 19 (${e.nameEN})`, badge: 'KỲ NGỘ', detailLines: [e.descVI || ''], compIdToPin: null, teamCode: null, unitApi: null, itemApi: null, playerLookupQuery: null, score: sc });
    }
  }
  return hits.sort((a, b) => (b.score - a.score) || a.title.localeCompare(b.title)).slice(0, limit);
}
