import { PLAYSTYLE_LABELS } from './deep-link-codec.mjs';

const STAGE_TIMELINE = [
  [2, 1, 5], [2, 2, 5], [2, 3, 5], [2, 4, 3], [2, 5, 5], [2, 6, 5], [2, 7, 5],
  [3, 1, 5], [3, 2, 5], [3, 3, 5], [3, 4, 3], [3, 5, 5], [3, 6, 5], [3, 7, 5],
  [4, 1, 5], [4, 2, 5], [4, 3, 5], [4, 4, 3], [4, 5, 5], [4, 6, 5], [4, 7, 5],
  [5, 1, 5], [5, 2, 5], [5, 3, 5], [5, 4, 3], [5, 5, 5], [5, 6, 5], [5, 7, 5]
];

const XP_COST_PER_STEP = { 3: 6, 4: 10, 5: 20, 6: 36, 7: 48, 8: 76, 9: 84 };

function inferredLevel(stage) {
  if (stage.major === 2 && stage.minor <= 4) return 4;
  if (stage.major === 2) return 5;
  if (stage.major === 3 && stage.minor <= 5) return 6;
  if (stage.major === 3) return 7;
  if (stage.major === 4 && stage.minor <= 5) return 8;
  return 9;
}

function cumulativeXpNeeded(curLv, targetLv) {
  if (curLv >= targetLv) return 0;
  let total = 0;
  for (let lv = curLv; lv < targetLv; lv += 1) {
    total += XP_COST_PER_STEP[lv] ?? 48;
  }
  return total;
}

function resolveSpikeTarget(stage, playstyle) {
  if (stage.major === 2 && stage.minor < 7) return { major: 3, minor: 2, lv: 6 };
  if (stage.major < 4 || (stage.major === 4 && stage.minor < 2)) {
    if (playstyle === PLAYSTYLE_LABELS.reroll6 || playstyle === 'reroll6') {
      return stage.major <= 2 ? { major: 3, minor: 2, lv: 6 } : null;
    }
    if (playstyle === PLAYSTYLE_LABELS.reroll7 || playstyle === 'reroll7') {
      return { major: 4, minor: 1, lv: 7 };
    }
    return { major: 4, minor: 2, lv: 8 };
  }
  if (stage.major === 4 && stage.minor < 6 && (playstyle === PLAYSTYLE_LABELS.fast9 || playstyle === 'fast9')) {
    return { major: 5, minor: 1, lv: 9 };
  }
  return null;
}

/** Projects compound interest gold trajectory to the next rolldown/level spike. */
export function projectEconomyToNextSpike({ stage, level = null, gold = null, playstyle }) {
  if (!stage || gold === null || gold === undefined) return null;
  const curLv = level ?? inferredLevel(stage);
  const spike = resolveSpikeTarget(stage, playstyle);
  if (!spike) return null;

  const curIdx = STAGE_TIMELINE.findIndex(([maj, min]) => maj === stage.major && min === stage.minor);
  const targetIdx = STAGE_TIMELINE.findIndex(([maj, min]) => maj === spike.major && min === spike.minor);
  if (curIdx < 0 || targetIdx <= curIdx) return null;

  const roundsAway = targetIdx - curIdx;
  let simHold = gold;
  let simPressF = Math.max(0, gold - 4);
  for (let idx = curIdx; idx < targetIdx; idx += 1) {
    const base = STAGE_TIMELINE[idx][2];
    simHold += base + Math.min(5, Math.floor(simHold / 10));
    if (gold >= 4) {
      simPressF += base + Math.min(5, Math.floor(simPressF / 10));
    }
  }

  const rawXpNeeded = cumulativeXpNeeded(curLv, spike.lv);
  const remainingXp = Math.max(0, rawXpNeeded - roundsAway * 2);
  const fPressesNeeded = Math.ceil(remainingXp / 4);
  const xpGoldCostHold = fPressesNeeded * 4;
  const xpGoldCostAfterF = Math.max(0, xpGoldCostHold - 4);

  const postLevelHold = Math.max(0, simHold - xpGoldCostHold);
  const postLevelAfterF = gold >= 4 ? Math.max(0, simPressF - xpGoldCostAfterF) : postLevelHold;
  const interestLost = gold >= 4 ? Math.max(0, (simHold - simPressF) - 4) : 0;

  const anchorStage = `${spike.major}-${spike.minor}`;
  const isBrokeWarning = (spike.lv >= 8 && postLevelHold < 24) || (spike.lv === 7 && postLevelHold < 18);

  let headlineVI;
  let detailVI;
  if (isBrokeWarning) {
    headlineVI = `⚠️ Đứt vốn ${anchorStage}: Dự kiến Lv.${spike.lv} chỉ còn ~${postLevelHold}v!`;
    detailVI = `Còn ${roundsAway} vòng tới ${anchorStage} (Lv.${spike.lv}): Tổng tích dự kiến ${simHold}v, trừ ${xpGoldCostHold}v lên cấp chỉ còn ${postLevelHold}v để roll. Hạn chế lên cấp sớm nếu chưa cần giữ chuỗi!`;
  } else if (interestLost >= 1 && (gold % 10) < 4) {
    const bracket = Math.floor(gold / 10) * 10;
    headlineVI = `💡 Mốc ${anchorStage} còn ~${postLevelHold}v • Lên cấp giờ mất -${interestLost}v lãi!`;
    detailVI = `Đang giữ ${gold}v (lãi +${Math.min(5, Math.floor(gold / 10))}v). Mua XP ngay gãy mốc ${bracket}v làm hụt ${interestLost}v đến ${anchorStage} (còn ${postLevelAfterF}v thay vì ${postLevelHold}v).`;
  } else {
    headlineVI = `💰 Dự phóng ${anchorStage}: Lên Lv.${spike.lv} dư ~${postLevelHold}v`;
    detailVI = `Còn ${roundsAway} vòng tới ${anchorStage}: giữ lãi đều bạn sẽ lên Cấp ${spike.lv} với ~${postLevelHold}v (~${Math.floor(postLevelHold / 2)} lượt roll).`;
  }

  return {
    anchorStage,
    targetLevel: spike.lv,
    roundsAway,
    projectedGoldAfterLevel: postLevelHold,
    projectedGoldIfPressFNow: postLevelAfterF,
    interestLostIfPressFNow: interestLost,
    isBrokeWarning,
    headlineVI,
    detailVI
  };
}
