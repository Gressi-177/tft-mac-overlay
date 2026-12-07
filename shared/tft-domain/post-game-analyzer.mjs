import { normalizeText } from './text-normalizer.mjs';

const normalizeItemToken = (raw) => String(raw || '')
  .replaceAll('TFT_Item_', '').replaceAll('TFT19_Item_', '').replaceAll('DA_', '')
  .toLowerCase().replace(/[^a-z0-9]/g, '');

const cleanToken = (api) => String(api || '')
  .replaceAll('TFT_Item_', '').replaceAll('TFT19_Item_', '')
  .replaceAll('TFT19_', '').replaceAll('DA_', '').replaceAll('19', '');

/** Riot dynamic matchmaking exclusion window: 8->4, 7->3, 6->2, 5->2, 4->1, <=3->0. */
export function nextLikelyOpponentIds(entries) {
  const alive = (entries || []).filter((e) => !e.isEliminated);
  if (!alive.length) return new Set();
  if (alive.length <= 2) return new Set(alive.map((e) => e.id));

  const lobbyAlive = alive.length + 1;
  const rawExclude = lobbyAlive >= 8 ? 4 : (lobbyAlive === 7 ? 3 : (lobbyAlive >= 5 ? 2 : (lobbyAlive === 4 ? 1 : 0)));
  const excludeLimit = Math.min(rawExclude, Math.max(0, alive.length - 1));
  const recentExcluded = new Set(
    alive.filter((e) => (e.lastFoughtRoundOrder || 0) > 0)
      .sort((a, b) => (b.lastFoughtRoundOrder - a.lastFoughtRoundOrder) || (b.id - a.id))
      .slice(0, excludeLimit)
      .map((e) => e.id)
  );
  return new Set(alive.filter((e) => !recentExcluded.has(e.id)).map((e) => e.id));
}

function buildItemLookup(items) {
  const map = new Map();
  for (const it of items || []) {
    const k = normalizeItemToken(it.apiName);
    if (!map.has(k) || !String(it.apiName).toLowerCase().includes('radiant')) map.set(k, it);
  }
  return map;
}

function resolveUnit(api, metaIndex) {
  const direct = metaIndex.unitsByApi.get(api);
  if (direct) return direct;
  const stripped = String(api || '').replaceAll('TFT19_', '').replaceAll('DA_', '').replaceAll('19', '').toLowerCase();
  return metaIndex.snapshot.units.find((u) => {
    const cand = u.apiName.replaceAll('DA_', '').replaceAll('19', '').replaceAll('_', '').toLowerCase();
    return cand === stripped || (u.nameEN || '').toLowerCase() === stripped;
  }) || null;
}

function decodePlayerBoard(player, itemLookup, metaIndex) {
  return (player.boardPieces || []).filter((p) => p?.championName).map((piece) => {
    const rec = resolveUnit(piece.championName, metaIndex);
    const rawItems = piece.itemNames || [];
    const itemsVI = rawItems.map((raw) => {
      const exact = metaIndex.snapshot.items.find((i) => i.apiName === raw);
      return exact ? exact.nameVI : (itemLookup.get(normalizeItemToken(raw))?.nameVI || cleanToken(raw));
    });
    return {
      apiName: rec?.apiName || piece.championName,
      nameVI: rec?.nameVI || cleanToken(piece.championName),
      cost: rec?.cost ?? piece.price ?? 1,
      starLevel: Math.max(1, piece.starLevel ?? 1),
      itemCount: rawItems.length,
      itemApis: rawItems,
      itemsVI
    };
  }).sort((a, b) => (b.itemCount - a.itemCount) || (b.cost - a.cost) || (b.starLevel - a.starLevel));
}

function analyzeGPIAndForensics({ placement, durationMinutes, units, timeline, playbook, metaIndex }) {
  const insights = placement <= 4
    ? [`🏆 Top #${placement} sau ${durationMinutes} phút • Khung ${units.length} tướng vận hành ổn định.`]
    : [`⚠️ Kết thúc Top #${placement} (${durationMinutes} phút) — cần kiểm soát rò rỉ vàng Stage 3 và nhịp lên Cấp Stage 4.`];

  const nearBrackets = (timeline || []).filter((s) => (s.stageLabel?.startsWith('2-') || s.stageLabel?.startsWith('3-')) && s.gold >= 18 && s.gold <= 49 && (s.gold % 10) >= 7);
  const g42 = (timeline || []).find((s) => s.stageLabel?.startsWith('4-2'))?.gold;
  let economy = Math.max(42, 92 - (placement - 1) * 6);
  if (nearBrackets.length) {
    economy = Math.max(35, economy - nearBrackets.length * 6);
    insights.push(`💰 Rò rỉ lãi kép (~${nearBrackets.length}v+): Ở ${nearBrackets[0].stageLabel} giữ ${nearBrackets[0].gold}v thiếu 1–2v chạm mốc lợi tức — nên bán tướng thừa hàng chờ sớm.`);
  }
  if (typeof g42 === 'number' && g42 < 25) {
    economy = Math.max(30, economy - 18);
    insights.push(`📉 Hụt vốn roll 4-2: Chỉ còn ${g42}v khi lên cấp — cần giữ chuỗi tích ≥ 40v qua Stage 3.`);
  }

  const carryMap = new Map((playbook?.carries || []).map((c) => [c.unitApi, c.itemsVI || []]));
  let totalBiSHits = 0;
  let totalAudit = 0;
  let mismatchNote = null;
  for (const u of units) {
    if (!u.itemsVI.length) continue;
    const ideal = carryMap.get(u.apiName) || metaIndex.unitsByApi.get(u.apiName)?.bestItemsVI || [];
    if (!ideal.length) continue;
    const idealNorm = new Set(ideal.slice(0, 4).map(normalizeText));
    let unitHits = 0;
    for (const it of u.itemsVI) {
      totalAudit += 1;
      if (idealNorm.has(normalizeText(it))) { totalBiSHits += 1; unitHits += 1; }
    }
    if (u.itemCount >= 2 && unitHits === 0 && !mismatchNote) {
      mismatchNote = `⚔️ Đồ ${u.nameVI} (${u.itemsVI.slice(0, 3).join(', ')}) lệch chuẩn meta (${ideal.slice(0, 3).join(', ')}) — ưu tiên ghép đúng công thức hoặc đổi tướng cầm đồ.`;
    }
  }
  const itemization = totalAudit === 0 ? Math.max(48, 86 - (placement - 1) * 5) : Math.min(98, Math.max(38, Math.round(46.0 + (totalBiSHits / totalAudit) * 52.0)));
  if (mismatchNote) insights.push(mismatchNote);
  else if (totalAudit >= 3 && totalBiSHits * 3 >= totalAudit * 2) insights.push(`✅ Độ chuẩn trang bị cao (${totalBiSHits}/${totalAudit} món khớp đồ chuẩn MetaTFT).`);

  const oneStarCarries = units.filter((u) => u.itemCount >= 2 && u.starLevel === 1);
  const upgradedCount = units.filter((u) => u.starLevel >= 2).length;
  let upgrade = Math.min(98, Math.max(35, Math.round(42.0 + (upgradedCount / Math.max(1, units.length)) * 56.0)));
  if (oneStarCarries.length) {
    upgrade = Math.max(25, upgrade - 22);
    insights.push(`⭐ Bẫy chủ lực 1★: ${oneStarCarries.map((u) => u.nameVI).join(', ')} cầm ${oneStarCarries[0].itemCount} đồ nhưng vẫn 1★ cuối trận — cần roll sớm 1–2 vòng hoặc kiểm tra bể tướng bị tranh!`);
  } else if (upgradedCount >= 5 && placement <= 4) {
    insights.push(`✅ Nâng cấp bàn cờ hiệu quả (${upgradedCount}/${Math.max(1, units.length)} tướng đạt 2★+).`);
  }

  let survivability = Math.max(35, 96 - (placement - 1) * 8);
  const stage3Low = (timeline || []).find((s) => s.stageLabel?.startsWith('3-') && typeof s.hp === 'number' && s.hp < 55);
  if (stage3Low) {
    survivability = Math.max(30, survivability - 16);
    insights.push(`🩸 Mất máu sâu Stage 3: Tụt xuống ${stage3Low.hp} HP ở ${stage3Low.stageLabel} — hãy Slam đồ giữ máu ngay đầu Stage 2.`);
  }
  const tempo = Math.min(98, Math.max(38, 94 - (placement - 1) * 7));
  const overall = Math.floor((economy + tempo + itemization + upgrade + survivability) / 5);
  return { gpi: { overall, economy, tempo, itemization, upgrade, survivability }, insights };
}

/** Parses TFTEoGStats.json or LCU eog-stats-block into 8-player forensics & 5-axis GPI. */
export function parseEoGReport({ rawEoG, preferredRiotName = null, activePlaybook = null, timeline = [], metaIndex }) {
  const block = rawEoG?.statsBlock || rawEoG;
  const players = block?.players;
  if (!Array.isArray(players) || !players.length) return null;

  const cleanPref = String(preferredRiotName || '').trim().toLowerCase();
  const targetApis = new Set((activePlaybook?.stages || []).flatMap((s) => s.unitApis || []));
  let chosen = null;
  if (cleanPref) {
    chosen = players.find((p) => {
      const g = (p.riotIdGameName || '').toLowerCase();
      const s = (p.summonerName || '').toLowerCase();
      return g === cleanPref || s === cleanPref || g.includes(cleanPref);
    });
  }
  if (!chosen && targetApis.size) {
    let bestHits = 0;
    for (const p of players) {
      const seen = new Set();
      for (const x of p.boardPieces || []) {
        if (x?.championName && targetApis.has(x.championName)) seen.add(x.championName);
      }
      if (seen.size > bestHits) { bestHits = seen.size; chosen = p; }
    }
  }
  if (!chosen) chosen = [...players].sort((a, b) => (a.ffaStanding ?? 8) - (b.ffaStanding ?? 8))[0];

  const placement = Math.min(8, Math.max(1, chosen.ffaStanding ?? 4));
  const durationMinutes = Math.max(1, Math.round((block.gameLengthSeconds ?? 1800) / 60.0));
  const playerName = chosen.riotIdGameName ? (chosen.riotIdTagLine ? `${chosen.riotIdGameName}#${chosen.riotIdTagLine}` : chosen.riotIdGameName) : (chosen.summonerName || 'Tactician');
  const itemLookup = buildItemLookup(metaIndex.snapshot.items);
  const units = decodePlayerBoard(chosen, itemLookup, metaIndex);

  const watchCarry = new Set((activePlaybook?.carries || []).map((c) => c.unitApi));
  for (const u of units) if (u.itemCount >= 2 || u.cost >= 4) watchCarry.add(u.apiName);

  const oppCopies = new Map();
  const lobbyStandings = [...players].sort((a, b) => (a.ffaStanding ?? 8) - (b.ffaStanding ?? 8)).map((p, idx) => {
    const pStanding = Math.min(8, Math.max(1, p.ffaStanding ?? idx + 1));
    const pName = p.riotIdGameName ? (p.riotIdTagLine ? `${p.riotIdGameName}#${p.riotIdTagLine}` : p.riotIdGameName) : (p.summonerName || `Nhà #${pStanding}`);
    const isMe = p === chosen;
    const pUnits = isMe ? units : decodePlayerBoard(p, itemLookup, metaIndex);
    const contestedUnitsVI = [];
    let contestedCopiesCount = 0;
    if (!isMe) {
      for (const u of pUnits) {
        if (!watchCarry.has(u.apiName)) continue;
        const copies = u.starLevel >= 3 ? 9 : (u.starLevel === 2 ? 3 : 1);
        contestedCopiesCount += copies;
        if (!contestedUnitsVI.includes(u.nameVI)) contestedUnitsVI.push(u.nameVI);
        const prev = oppCopies.get(u.apiName) || { nameVI: u.nameVI, copies: 0 };
        oppCopies.set(u.apiName, { nameVI: u.nameVI, copies: prev.copies + copies });
      }
    }
    return { placement: pStanding, playerName: pName, isMe, units: pUnits, contestedUnitsVI, contestedCopiesCount };
  });

  const { gpi, insights } = analyzeGPIAndForensics({ placement, durationMinutes, units, timeline, playbook: activePlaybook, metaIndex });
  const topContested = [...oppCopies.values()].sort((a, b) => b.copies - a.copies)[0];
  if (topContested && topContested.copies >= 4) {
    insights.push(`🔍 Soi bể 8 nhà: Các nhà khác trong phòng giữ ${topContested.copies} bản sao ${topContested.nameVI} — bể tướng bị tranh mạnh, nên rẽ nhánh phụ sớm ở 4-1.`);
  }
  const grade = placement <= 2 ? 'S' : (placement <= 4 ? 'A' : (placement <= 6 ? 'B' : 'C'));
  return {
    id: rawEoG?.gameId ? String(rawEoG.gameId) : `eog_${placement}_${durationMinutes}_${units.map((u) => u.apiName).join('_')}`,
    isRanked: Boolean(rawEoG?.isRanked),
    durationMinutes, placement, playerName,
    playbookTitle: activePlaybook?.title || '',
    grade, boardUnits: units, roundTimeline: timeline, coachInsightsVI: insights, gpi, lobbyStandings
  };
}
