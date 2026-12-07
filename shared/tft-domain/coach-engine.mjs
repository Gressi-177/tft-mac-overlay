import { normalizeText } from './text-normalizer.mjs';
import { computeCompDifficulty } from './trigram-ocr-matcher.mjs';
import { extractUnlockTasks } from './team-code-codec.mjs';
import { projectEconomyToNextSpike } from './economy-projector.mjs';
import { estimateRolldown } from './shop-odds-math.mjs';
import { PLAYSTYLE_LABELS } from './deep-link-codec.mjs';

const AUG_CAT_LABELS = { ECON: 'Kinh tế', ITEMS: 'Trang bị', COMBAT: 'Giao tranh', EMBLEM: 'Ấn Tộc/Hệ', HERO: 'Lõi Anh Hùng' };
const AUG_CAT_TAGS = { ECON: 'econ', ITEMS: 'items', COMBAT: 'combat', EMBLEM: 'trait', HERO: 'trait' };
const TIER_DELTA = { S: -0.36, A: -0.18, B: 0.02, C: 0.26 };

export function scoreAugmentContextual({ aug, playbook, playbookTraits, stageMajor, stageLabel = null, hp = null }) {
  const baseDelta = TIER_DELTA[aug.tier] ?? 0.46;
  let delta = baseDelta;
  if (stageLabel && ['2-1', '3-2', '4-2'].includes(stageLabel) && aug.stageTiers?.[stageLabel]) {
    delta = (TIER_DELTA[aug.stageTiers[stageLabel]] ?? 0.46) * 0.55 + baseDelta * 0.45;
  }
  const effTier = (stageLabel && aug.stageTiers?.[stageLabel]) || aug.stageTiers?.All || aug.tier;
  if (String(aug.rarity).toLowerCase() === 'prismatic' && (effTier === 'S' || effTier === 'A')) delta -= 0.04;

  const normDesc = normalizeText(`${aug.nameVI} ${aug.descVI || ''}`);
  const tags = aug.tags || [];
  const isTrait = [...playbookTraits].some((t) => t.length >= 3 && normDesc.includes(t));
  const isRec = (playbook.recommendedAugmentApis || []).includes(aug.apiName);
  const isEcon = tags.includes('econ');
  const isCombat = tags.includes('combat') || tags.includes('items') || tags.includes('trait');
  const isPureEcon = isEcon && !tags.includes('combat') && !tags.includes('items');
  const isReroll = playbook.playstyle === PLAYSTYLE_LABELS.reroll6 || playbook.playstyle === PLAYSTYLE_LABELS.reroll7;

  let synergyNote = null;
  let isTrap = false;

  if (isPureEcon && (stageMajor >= 4 || (stageMajor >= 3 && (hp ?? 80) < 52))) {
    isTrap = true; delta += 0.85;
    synergyNote = `🪤 BẪY LÕI TIỀN Ở ${hp ?? 42} MÁU — Dễ Top 8, chọn Lõi Đánh Nhau!`;
  } else if ((hp ?? 80) <= 38 && (isEcon || normDesc.includes('kinh nghiem') || normDesc.includes('len cap'))) {
    isTrap = true; delta += 0.72;
    synergyNote = `🪤 BẪY MÁU THẤP (${hp ?? 38} HP) — Cần Lõi Giao Tranh cứu mạng!`;
  } else {
    if (isRec) { delta -= 0.28; synergyNote = '★ Lõi chuẩn Thách Đấu cho bài này!'; }
    else if (isTrait) { delta -= 0.24; synergyNote = 'Khớp trực tiếp Tộc/Hệ của bài!'; }
    else if (playbook.playstyle === PLAYSTYLE_LABELS.fast9 && isEcon && stageMajor <= 2) { delta -= 0.26; synergyNote = 'Lõi Kinh Tế — Chuẩn bài Fast 9!'; }
    else if (isReroll && (normDesc.includes('doi lai') || normDesc.includes('cua hang') || normDesc.includes('3 sao'))) { delta -= 0.22; synergyNote = 'Lõi hỗ trợ Reroll 3★!'; }

    const firstPrio = playbook.augmentPriority?.[0];
    if (firstPrio && tags.includes(AUG_CAT_TAGS[firstPrio.toUpperCase()] || firstPrio.toLowerCase())) {
      delta -= 0.10;
      if (!synergyNote) synergyNote = `Ưu tiên #1 nhóm ${AUG_CAT_LABELS[firstPrio.toUpperCase()] || firstPrio}`;
    }
    if ((hp ?? 80) <= 48 && stageMajor >= 3 && isCombat && !isPureEcon) {
      delta -= 0.16;
      if (!synergyNote) synergyNote = '⚔️ Ưu tiên Lõi Giao Tranh giữ máu';
    }
  }

  const estimatedDelta = Math.round(delta * 100) / 100;
  const estAvg = Math.min(6.2, Math.max(2.8, 4.30 + estimatedDelta));
  const deltaStr = `${estimatedDelta >= 0 ? '+' : ''}${estimatedDelta.toFixed(2)}`;
  const statLineVI = isTrap ? `⚠️ BẪY • TB ~${estAvg.toFixed(2)} • Δ ${deltaStr}` : `TB ~${estAvg.toFixed(2)} • Δ ${deltaStr}`;
  return { expectedDelta: estimatedDelta, note: synergyNote, statLineVI, isTrap };
}

export function buildPlaystyleGuidance({ playbook, stageLabel, stageMajor, hp, lv }) {
  const sTxt = stageLabel || `${stageMajor}-x`;
  const note0 = playbook.stages?.[0]?.checklist?.[0] || '';
  if (playbook.playstyle === PLAYSTYLE_LABELS.reroll6) {
    if (stageMajor <= 2) return [`Vòng ${sTxt} • Tích 50v Chuẩn Bị Reroll Cấp 6`, 'neutral', 'Không mua KN sớm • Gom bản sao tướng 1-2 vàng', ['Giữ tiền chạm mốc 50 vàng nhanh nhất. Chỉ mua tướng thuộc đội hình tự ra.', 'Ưu tiên mảnh đồ chuẩn ở Vòng Đi Chợ cho chủ lực 2 vàng.']];
    if (stageMajor === 3 || (stageMajor === 4 && (lv ?? 6) <= 6)) {
      const sig = (hp ?? 65) < 40 ? 'red' : 'green';
      return [`Vòng ${sTxt} • Cấp 6 Slow-Roll Kiếm 3★`, sig, sig === 'red' ? `Máu thấp (${hp ?? 0}) — Xả sâu xuống 20v chốt 3★ ngay!` : 'Slow-roll ở Cấp 6 phần vàng dư trên 50v!', ['Ở Cấp 6 (tỉ lệ tướng 2 vàng cao nhất 40%), mỗi vòng chỉ roll phần tiền lẻ trên 50 vàng.', 'Khi chủ lực chính đã lên 3★ (hoặc máu < 35), mới đẩy cấp lên 7 → 8 kẹp thêm hệ.']];
    }
    return [`Vòng ${sTxt} • Đẩy Cấp Khóa Sổ Đội Hình`, 'green', 'Đã qua giai đoạn Reroll — Lên Cấp 8/9 kẹp thêm tướng đắt tiền', ['Bổ sung các tướng 4-5 vàng kích hệ và xếp bài khắc chế góc đối thủ.']];
  }
  if (playbook.playstyle === PLAYSTYLE_LABELS.reroll7) {
    if (stageMajor <= 2) return [`Vòng ${sTxt} • Giữ Máu & Tích 50v Lên Cấp 7`, 'neutral', 'Ghép đồ sớm • 0 Roll ở Stage 2', ['2-1 lên 4, 2-5 lên 5, tích lợi tức chuẩn bị lên Cấp 7 ở 3-5 / 4-1.']];
    if (stageMajor === 3 || (stageMajor === 4 && (lv ?? 7) <= 7)) {
      const sig = (hp ?? 60) < 40 ? 'red' : 'green';
      return [`Vòng ${sTxt} • Cấp 7 Slow-Roll Tướng 3 Vàng 3★`, sig, sig === 'red' ? 'Máu nguy hiểm — Roll mạnh chốt 3★ cứu máu!' : 'Lên Cấp 7 • Slow-roll trên 50 vàng tìm tướng 3 vàng 3★', ['Giữ ở Cấp 7 roll lợi tức trên 50v cho tới khi chủ lực/tank 3 vàng đạt 3★.']];
    }
    return [`Vòng ${sTxt} • Đẩy Cấp 8-9 Hoàn Thiện Bàn`, 'green', 'Đẩy cấp bổ sung tướng 4-5 vàng hỗ trợ chủ lực 3★', ['Đảo vị trí chủ lực tránh bị khống chế góc.']];
  }
  if (playbook.playstyle === PLAYSTYLE_LABELS.fast9) {
    if (stageMajor <= 2) return [`Vòng ${sTxt} • Khởi Đầu Giữ Máu Fast 9`, 'neutral', '0 Roll • Ghép đồ đè máu sớm • Làm nhiệm vụ Mở Khóa', ['2-1 lên Cấp 4, 2-5 lên Cấp 5. Ghép thẳng đồ thủ / đồ đa dụng giữ máu.', note0 || 'Kiểm tra điều kiện Mở Khóa sớm.']];
    if (stageMajor === 3) {
      const sig = (hp ?? 70) < 55 ? 'yellow' : 'green';
      return [`Vòng ${sTxt} • Giữ Đáy 50 Vàng & Gom Cầu Nối`, sig, sig === 'yellow' ? `Máu ${hp ?? 0} HP — Ghép hết mảnh đồ lẻ giảm mất máu!` : 'Kinh tế đẹp — 0 Roll, giữ trên 50 vàng lấy lợi tức tối đa', ['3-2 lên Cấp 6 (giàu thì 3-5/3-7 lên 7). Mua cất sẵn các quân cầu nối 3-4 vàng tự ra.']];
    }
    if (stageMajor === 4) {
      const curHP = hp ?? 65;
      if (curHP >= 65) return [`Vòng ${sTxt} • Ngã Rẽ Stage 4 (Fast 9)`, 'green', `ĐÈN XANH (${curHP} Máu) — Nhịn Roll Cấp 8, đẩy Cấp 9 ở 4-5 / 4-7!`, ['Lên Cấp 8 ở 4-1/4-2, đặt khung cầu nối vào sân và KHÔNG ROLL.', 'Đến 4-5 hoặc 4-7 lên Cấp 9 để mở khóa và roll dàn 5-7 vàng!']];
      if (curHP >= 42) return [`Vòng ${sTxt} • Ngã Rẽ Stage 4 (Fast 9)`, 'yellow', `ĐÈN VÀNG (${curHP} Máu) — Phanh nhẹ Cấp 8 (giữ đáy 30v) rồi lên 9 ở 5-1!`, ['Lên Cấp 8 ở 4-2, roll nhẹ 10-20v nâng 1-2 quân giữ máu 2★.']];
      return [`Vòng ${sTxt} • Cứu Máu Khẩn Cấp Stage 4`, 'red', `ĐÈN ĐỎ (${curHP} Máu) — Xả vàng ở Cấp 8 ổn định bàn cứu mạng ngay!`, ['Tạm hoãn lên 9: xả vàng ở Cấp 8 nâng toàn bộ bàn lên 2★ giữ mạng vào Top 4 trước.']];
    }
    const onLv10 = (lv ?? 9) >= 10;
    return [onLv10 ? `Vòng ${sTxt} • Cấp 10 Khóa Sổ Top 1` : `Vòng ${sTxt} • Cấp 9 Nâng Chủ Lực 5-7 Vàng 2★`, onLv10 ? 'green' : ((hp ?? 30) <= 20 ? 'red' : 'yellow'), onLv10 ? 'Hoàn thiện bàn cờ Cấp 10 & Đảo cánh chủ lực!' : 'Chốt chủ lực 5-7 vàng lên 2★ ở Cấp 9 trước khi lên 10!', ['Hoàn thiện nâng cấp 2★ và soi góc chủ lực địch.']];
  }
  if (stageMajor <= 2) return [`Vòng ${sTxt} • Khởi Đầu Giữ Máu (${playbook.playstyle})`, 'neutral', '2-1 lên 4 • 2-5 lên 5 • Ghép đồ giữ máu', ['Không bấm đổi cửa hàng ở Stage 2. Ghép ngay đồ chuẩn hoặc đồ thủ đa dụng.', note0 || 'Dùng khung tướng rẻ 2★ cầm hộ đồ cho chủ lực 4 vàng.']];
  if (stageMajor === 3) {
    const sig = (hp ?? 70) < 52 ? 'yellow' : 'green';
    return [`Vòng ${sTxt} • Tích 50 Vàng Chuẩn Bị Lên 8 Ở 4-2`, sig, sig === 'yellow' ? `Máu ${hp ?? 0} hơi thấp — Tối ưu bàn cờ tránh thua đậm` : 'Giữ cứng trên 50 vàng • 3-2 lên Cấp 6', ['3-2 lên Cấp 6. Hạn chế tối đa việc roll ở Cấp 6-7 để dồn 40-50 vàng cho vòng 4-2.']];
  }
  if (stageMajor === 4) {
    const curHP = hp ?? 60;
    const sig = curHP >= 68 ? 'green' : (curHP >= 40 ? 'yellow' : 'red');
    return [`Vòng ${sTxt} • Xoay Bài Chủ Lực Cấp 8`, sig, curHP < 40 ? `ĐÈN ĐỎ (${curHP} Máu) — Xả cạn vàng ở Cấp 8 chốt 4 vàng 2★ cứu mạng!` : 'Lên Cấp 8 ở 4-2 • Roll nâng chủ lực & tank 4 vàng lên 2★!', ['4-2 lên Cấp 8 và xả vàng tìm khung chủ lực + chống chịu 4 vàng 2★.']];
  }
  return [`Vòng ${sTxt} • Cấp 9 Khóa Trần & Đảo Vị Trí`, 'green', 'Lên Cấp 9 kẹp thêm tướng 5-7 vàng khóa sổ ván đấu', ['Hoàn thiện nốt các nâng cấp 2★ còn thiếu và soi góc xếp bài đối thủ.']];
}

export function evaluateCoachRecommendation({ metaIndex, telemetry, playbook, ownedCarryCopies = 0, contestedCarryCopies = 0 }) {
  const stageMajor = telemetry.stage?.major ?? 2;
  const stageMinor = telemetry.stage?.minor ?? 1;
  const hp = telemetry.playerHP;
  const lv = telemetry.level;
  let desiredLevel = lv && lv >= 4 ? lv : 4;
  if (!lv || lv < 4) {
    if (stageMajor === 1 || (stageMajor === 2 && stageMinor <= 4)) desiredLevel = 4;
    else if (stageMajor === 2 || (stageMajor === 3 && stageMinor === 1)) desiredLevel = 5;
    else if (stageMajor === 3 && stageMinor <= 5) desiredLevel = 6;
    else if (stageMajor === 3) desiredLevel = 7;
    else if (stageMajor === 4 && stageMinor <= 4) desiredLevel = 8;
    else if (stageMajor === 4) desiredLevel = playbook.playstyle === PLAYSTYLE_LABELS.fast9 ? 9 : 8;
    else if (stageMajor === 5 && stageMinor <= 3) desiredLevel = 9;
    else desiredLevel = 10;
  }

  let stageIdx = 0;
  let bestDiff = Infinity;
  for (let i = 0; i < (playbook.stages || []).length; i += 1) {
    const stp = playbook.stages[i];
    const diff = Math.abs(stp.targetLevel - desiredLevel);
    if (stp.targetLevel <= desiredLevel && diff <= bestDiff) { bestDiff = diff; stageIdx = i; }
  }
  const stages = playbook.stages || [];
  const recommendedStageIndex = Math.min(stageIdx, Math.max(0, stages.length - 1));
  const currentStep = stages[recommendedStageIndex] || null;
  const targetApis = new Set(stages.flatMap((s) => s.unitApis || []));
  const highlightedShopUnits = (telemetry.shopUnits || []).filter((u) => targetApis.has(u.apiName));

  const playbookTraits = new Set();
  for (const api of targetApis) for (const tr of metaIndex.unitsByApi.get(api)?.traitsVI || []) playbookTraits.add(normalizeText(tr));

  const stageLabel = telemetry.stage?.label || null;
  const evalAug = (aug) => scoreAugmentContextual({ aug, playbook, playbookTraits, stageMajor, stageLabel, hp });
  const augmentAdvices = (telemetry.matchedAugments || []).map((aug) => {
    const ev = evalAug(aug);
    return { record: aug, synergyNote: ev.note, estimatedDelta: ev.expectedDelta, statLineVI: ev.statLineVI, isTrap: ev.isTrap };
  }).sort((a, b) => a.estimatedDelta - b.estimatedDelta);

  const [phaseTitle, tempoSignal, tempoHeadline, actionBullets] = buildPlaystyleGuidance({ playbook, stageLabel, stageMajor, hp, lv });
  const economyProjection = projectEconomyToNextSpike({ stage: telemetry.stage, level: lv, gold: telemetry.gold, playstyle: playbook.playstyle });
  if (economyProjection && (economyProjection.isBrokeWarning || economyProjection.interestLostIfPressFNow >= 1)) actionBullets.push(economyProjection.detailVI);

  const spatialMarkers = [];
  const isAugStage = ['2-1', '3-2', '4-2'].includes(stageLabel || '');
  const hasAugHeader = (telemetry.rawLines || []).some((l) => { const n = normalizeText(l); return n.includes('nang cap') || n.includes('augment'); });
  const locAugs = telemetry.locatedAugments || [];
  if (locAugs.length >= 2 || (locAugs.length === 1 && (isAugStage || hasAugHeader))) {
    const scored = locAugs.map((loc) => ({ loc, ev: evalAug(loc.augment) }));
    const sortedBest = [...scored].sort((a, b) => a.ev.expectedDelta - b.ev.expectedDelta);
    for (const item of scored) {
      const rank = sortedBest.findIndex((x) => x.loc.augment.apiName === item.loc.augment.apiName) + 1;
      spatialMarkers.push({
        id: `aug_${item.loc.augment.apiName}`, type: 'augmentCard',
        normX: item.loc.normX, normYTop: item.loc.normYTop, augment: item.loc.augment,
        rank, totalCount: scored.length, synergyNote: item.ev.note, statLine: item.ev.statLineVI, isTrap: item.ev.isTrap
      });
    }
  }

  const effectiveLv = lv ?? currentStep?.targetLevel ?? desiredLevel;
  const reserveFloor = !currentStep ? 0 : (currentStep.rollTone === 'allin' ? 0 : 50);
  const mathTargetUnit = (playbook.carries || []).map((c) => metaIndex.unitsByApi.get(c.unitApi)).find(Boolean)
    || (currentStep?.unitApis || []).map((a) => metaIndex.unitsByApi.get(a)).filter(Boolean).sort((a, b) => b.cost - a.cost)[0] || null;
  const rolldownEstimate = estimateRolldown({
    level: effectiveLv, gold: telemetry.gold ?? 50, reserveFloor, targetUnit: mathTargetUnit, metaIndex,
    ownedCopies: ownedCarryCopies, contestedCopiesOut: contestedCarryCopies,
    wantThreeStar: playbook.playstyle === PLAYSTYLE_LABELS.reroll6 || playbook.playstyle === PLAYSTYLE_LABELS.reroll7
  });

  let bailoutWarning = null;
  if (computeCompDifficulty(metaIndex, playbook) === 'hard') {
    const hasEcon = (telemetry.matchedAugments || []).some((a) => (a.tags || []).includes('econ'));
    if (stageMajor === 2 && telemetry.matchedAugments?.length && !hasEcon) {
      bailoutWarning = '⚠️ Bài này SIÊU KHÓ & không có Lõi Tiền ở 2-1! Rất dễ gãy — khuyên đổi sang bài 🟢 Dễ leo rank!';
    } else if (stageMajor === 3 && (hp ?? 80) < 62) {
      bailoutWarning = `⚠️ Máu còn ${hp ?? 0} ở Stage 3 — Ép Fast 9/10 rất dễ Top 8! Khuyên chuyển sang bài Fast 8 🟢 Dễ giữ máu!`;
    }
  }

  return {
    phaseTitle, tempoSignal, tempoHeadline, actionBullets, recommendedStageIndex, highlightedShopUnits,
    augmentAdvices, unlockTasks: extractUnlockTasks(playbook, metaIndex.snapshot), spatialMarkers,
    bailoutWarning, rolldownMathSummary: rolldownEstimate?.summaryVI || null, rolldownEstimate, economyProjection
  };
}
