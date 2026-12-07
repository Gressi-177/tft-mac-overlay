import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  createMetaIndex,
  parseObservations,
  rankFlexComps,
  getLevelShopOdds,
  estimateRolldown,
  projectEconomyToNextSpike,
  defaultCalibrationProfile,
  solveShopGridFromOcr,
  refineHudCalibration,
  shopCardBox,
  augmentCardBox,
  nextLikelyOpponentIds,
  parseEoGReport
} from '../index.mjs';

const RES_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..', '..', 'Sources', 'TFTDomain', 'Resources');
const readJson = (name) => JSON.parse(fs.readFileSync(path.join(RES_DIR, name), 'utf8'));
const loadTestMeta = () => createMetaIndex({
  snapshot: readJson('seed_snapshot.json'),
  curatedPlaybooks: readJson('curated_playbooks.json'),
  academySeed: readJson('tftacademy_seed.json'),
  extras: readJson('set19_extras.json')
});

test('FlexLineFinder disjoint DFS prevents double-counting & penalizes contested comps', () => {
  const meta = loadTestMeta();
  const ahri = meta.unitsByNameVI.get('Ahri');
  const ranked = rankFlexComps({
    componentsVI: ['Nước Mắt Nữ Thần', 'Nước Mắt Nữ Thần', 'Gậy Quá Khổ'],
    augments: [], shopUnits: [ahri], metaIndex: meta, limit: 5
  });
  assert.ok(ranked.length >= 3);
  assert.ok(ranked[0].matchScore >= 50);
  assert.ok(ranked[0].craftableBiSItemsVI.length >= 1);

  const topId = ranked[0].id;
  const contestedRanked = rankFlexComps({
    componentsVI: ['Nước Mắt Nữ Thần', 'Nước Mắt Nữ Thần', 'Gậy Quá Khổ'],
    augments: [], shopUnits: [ahri], metaIndex: meta, limit: 20, contestedCompIds: new Set([topId])
  });
  const penalized = contestedRanked.find((r) => r.id === topId);
  assert.equal(penalized.isContestedWarning, true);
  assert.ok(penalized.matchScore < ranked[0].matchScore);
});

test('ShopOddsAndMath level odds sum to 100 & bag-depletion DP computes EV', () => {
  const meta = loadTestMeta();
  for (let lv = 2; lv <= 11; lv += 1) {
    assert.equal(getLevelShopOdds(lv).probabilities.reduce((a, b) => a + b, 0), 100);
  }
  const ahri = meta.unitsByNameVI.get('Ahri');
  const est = estimateRolldown({ level: 8, gold: 44, reserveFloor: 0, targetUnit: ahri, metaIndex: meta });
  assert.equal(est.rollsCount, 22);
  assert.ok(est.hitOneProbPercent >= est.hitTwoStarProbPercent);
  assert.ok(est.hitOneProbPercent > 20 && est.hitOneProbPercent <= 99);

  const depleted = estimateRolldown({ level: 8, gold: 50, reserveFloor: 0, targetUnit: ahri, metaIndex: meta, ownedCopies: 2, contestedCopiesOut: 8 });
  assert.equal(depleted.remainingPoolCopies, 0);
  assert.ok(depleted.summaryVI.includes('HẾT BỂ'));

  const pushCheck = estimateRolldown({ level: 6, gold: 48, reserveFloor: 0, targetUnit: ahri, metaIndex: meta, xpGoldToNextLevel: 16 });
  assert.ok(typeof pushCheck.shouldPushLevelFirst === 'boolean' && pushCheck.levelVsRollAdviceVI?.length > 0);
});

test('EconomyProjector detects interest break and 4-2 broke warning', () => {
  const breakProj = projectEconomyToNextSpike({ stage: { major: 2, minor: 5, label: '2-5' }, level: 4, gold: 21, playstyle: 'Fast 8 Chuẩn' });
  assert.ok(breakProj.interestLostIfPressFNow >= 1);

  const brokeProj = projectEconomyToNextSpike({ stage: { major: 3, minor: 5, label: '3-5' }, level: 6, gold: 10, playstyle: 'Fast 8 Chuẩn' });
  assert.equal(brokeProj.isBrokeWarning, true);
});

test('HUDGeometryResolver 2560x1440 alignment, shifted OCR solver & combat drift guard', () => {
  const meta = loadTestMeta();
  const scale = 1440 / 1080;
  const s0 = shopCardBox({ normX: 500 / 1920, normYTop: 1046 / 1080, winW: 2560, winH: 1440 });
  assert.ok(Math.abs(s0.frameCenterX - 575 * scale) <= 8.0);
  const a0 = augmentCardBox({ normX: 552 / 1920, winW: 2560, winH: 1440 });
  assert.ok(Math.abs(a0.frameCenterX - 552 * scale) <= 10.0);
  assert.ok(a0.badgeY <= 375.0);

  const tel = parseObservations(meta, [
    { text: '4-2', normX: 0.50, normYTop: 0.03 },
    { text: 'Lv. 8', normX: 0.17, normYTop: 0.82 },
    { text: 'Ahri', normX: 0.390, normYTop: 0.960, width: 0.034, height: 0.016 },
    { text: 'Leona', normX: 0.592, normYTop: 0.960, width: 0.046, height: 0.016 }
  ], 'UE5Test');
  const fit = solveShopGridFromOcr(tel.locatedShopSlots, 2560, 1440);
  assert.ok(fit && Math.abs(fit.slotStrideNormX - 0.098) < 0.005);

  const prof = refineHudCalibration({ profile: defaultCalibrationProfile(2560, 1440, 1.0), telemetry: tel, winW: 2560, winH: 1440 });
  assert.ok(prof.lockedShopBounds);

  const fitNoWidth = solveShopGridFromOcr([{ normX: 0.37, normYTop: 0.96 }, { normX: 0.57, normYTop: 0.96 }], 2560, 1440);
  assert.ok(fitNoWidth && Number.isFinite(fitNoWidth.slotStrideNormX));

  // Combat frame (empty shop) must not drift lockedShopBounds
  const emptyTel = parseObservations(meta, [{ text: '4-3', normX: 0.50, normYTop: 0.03 }], 'Combat');
  emptyTel.detectedShopBounds = { firstSlotCenterNormX: 0.1, slotStrideNormX: 0.1, cardWidthNorm: 0.09, cardTopNormY: 0.8, cardBottomNormY: 0.98, confidence: 0.9 };
  const afterCombat = refineHudCalibration({ profile: prof, telemetry: emptyTel, winW: 2560, winH: 1440 });
  assert.deepEqual(afterCombat.lockedShopBounds, prof.lockedShopBounds);
});

test('PostGameAnalyzer 8-player EoG contested forensics & Riot matchmaking exclusion window', () => {
  const meta = loadTestMeta();
  const entries = [1, 2, 3, 4, 5, 6, 7].map((id) => ({ id, lastFoughtRoundOrder: id, isEliminated: false }));
  const likely8 = nextLikelyOpponentIds(entries); // 8 alive -> exclude last 4 (4,5,6,7) -> {1,2,3}
  assert.deepEqual([...likely8].sort(), [1, 2, 3]);

  entries[6].isEliminated = true; // 7 alive -> exclude last 3 (4,5,6) -> {1,2,3}
  assert.deepEqual([...nextLikelyOpponentIds(entries)].sort(), [1, 2, 3]);

  entries[5].isEliminated = true; // 6 alive -> exclude last 2 (4,5) -> {1,2,3}
  assert.deepEqual([...nextLikelyOpponentIds(entries)].sort(), [1, 2, 3]);

  const rawEoG = {
    gameId: 99887766, isRanked: true,
    statsBlock: {
      gameLengthSeconds: 2040,
      players: [
        { ffaStanding: 5, riotIdGameName: 'MePlayer', riotIdTagLine: 'VN2', boardPieces: [{ championName: 'DA_Ahri19', itemNames: ['TFT_Item_GuinsoosRageblade', 'TFT_Item_RunaansHurricane'], price: 4, starLevel: 1 }] },
        { ffaStanding: 1, riotIdGameName: 'Opp1', riotIdTagLine: 'VN2', boardPieces: [{ championName: 'DA_Ahri19', itemNames: [], price: 4, starLevel: 2 }] },
        { ffaStanding: 2, riotIdGameName: 'Opp2', riotIdTagLine: 'VN2', boardPieces: [{ championName: 'DA_Ahri19', itemNames: [], price: 4, starLevel: 2 }] }
      ]
    }
  };
  const rep = parseEoGReport({
    rawEoG, preferredRiotName: 'MePlayer', activePlaybook: meta.curatedPlaybooks[1],
    timeline: [{ stageLabel: '3-2', hp: 48, level: 6, gold: 28 }, { stageLabel: '4-2', hp: 35, level: 8, gold: 18 }],
    metaIndex: meta
  });
  assert.equal(rep.placement, 5);
  assert.equal(rep.lobbyStandings.length, 3);
  assert.ok(rep.coachInsightsVI.some((s) => s.includes('Soi bể 8 nhà') && s.includes('6 bản sao')));
  assert.ok(rep.coachInsightsVI.some((s) => s.includes('1★')));
});
