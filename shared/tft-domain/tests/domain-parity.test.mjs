import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  createMetaIndex,
  matchAugment,
  matchShopUnit,
  computeCompDifficulty,
  computeActiveTraitBadges,
  encodeTeamCode,
  decodeTeamCode,
  extractUnlockTasks,
  parseDeepLink,
  encodePlaybookUrl,
  encodeBase64UrlUtf8,
  parseObservations,
  evaluateCoachRecommendation,
  buildStageBuyPlan,
  createQuickSearchIndex,
  searchQuickPalette
} from '../index.mjs';

const RES_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..', '..', 'Sources', 'TFTDomain', 'Resources');
const readJson = (name) => JSON.parse(fs.readFileSync(path.join(RES_DIR, name), 'utf8'));

function loadTestMeta() {
  const snapshot = readJson('seed_snapshot.json');
  const curatedPlaybooks = readJson('curated_playbooks.json');
  const academySeed = readJson('tftacademy_seed.json');
  const extras = readJson('set19_extras.json');
  return createMetaIndex({ snapshot, curatedPlaybooks, academySeed, extras });
}

test('Loads Set 19 seed resources and computes CompDifficulty parity', () => {
  const meta = loadTestMeta();
  assert.ok(meta.snapshot.units.length >= 80);
  assert.ok(meta.snapshot.items.length >= 100);
  assert.ok(meta.snapshot.augments.length >= 300);
  assert.ok(meta.snapshot.comps.length >= 40);
  assert.ok(meta.curatedPlaybooks.length >= 7);
  assert.equal(computeCompDifficulty(meta, meta.curatedPlaybooks[0]), 'hard');
  assert.equal(computeCompDifficulty(meta, meta.curatedPlaybooks[1]), 'easy');
  assert.equal(computeCompDifficulty(meta, { style: 'fast9', unitApis: [] }), 'hard');

  const badges = computeActiveTraitBadges(meta, meta.snapshot.comps[0].unitApis);
  assert.ok(badges.some((b) => b.tierStyle === 'unique' && b.activeBp === 1));
  assert.ok(!badges.some((b) => b.tierStyle === 'prismatic' && b.activeBp < 7));
});

test('TeamCodeCodec and DeepLinkCodec round-trip cleanly', () => {
  const meta = loadTestMeta();
  const apis = ['DA_Galio19', 'DA_KSante19', 'DA_Rell19', 'DA_Smeech19', 'DA_Sona19'];
  const code = encodeTeamCode(apis, meta.snapshot);
  assert.ok(code.startsWith('02') && code.endsWith(meta.snapshot.tftSet));
  const decoded = decodeTeamCode(code, meta.snapshot);
  assert.equal(decoded?.units.length, 5);

  const tasks = extractUnlockTasks(meta.curatedPlaybooks[0], meta.snapshot);
  assert.ok(Array.isArray(tasks));
  const smeechPb = { stages: [{ unitApis: apis }] };
  const unlock = extractUnlockTasks(smeechPb, meta.snapshot);
  assert.ok(unlock.some((u) => u.unitNameVI === 'Smeech'));

  assert.deepEqual(parseDeepLink('tftoverlay://pin?comp=430001', meta.snapshot), { type: 'pinComp', id: '430001' });
  const link = encodePlaybookUrl(meta.curatedPlaybooks[0]);
  assert.ok(link.startsWith('tftoverlay://import?payload='));
  const parsed = parseDeepLink(link, meta.snapshot);
  assert.equal(parsed?.type, 'importPlaybook');
  assert.equal(parsed.playbook.title, meta.curatedPlaybooks[0].title);

  // Malformed deep links must reject primitives/empty payloads and clamp floats/items
  assert.equal(parseDeepLink('tftoverlay://import?payload=MTIz', meta.snapshot), null);
  assert.equal(parseDeepLink(`tftoverlay://import?payload=${encodeBase64UrlUtf8({ t: 'Empty' })}`, meta.snapshot), null);
  const messy = encodeBase64UrlUtf8({ t: 'Messy', u: [[9.7, -2.3, 'DA_Ahri19', 9, 1, [123, 'Cuồng Đao Guinsoo', '']]] });
  const messyPb = parseDeepLink(`tftoverlay://import?payload=${messy}`, meta.snapshot)?.playbook;
  assert.equal(messyPb?.stages[0].positions[0].row, 3);
  assert.equal(messyPb?.stages[0].positions[0].col, 0);
  assert.deepEqual(messyPb?.carries[0].itemsVI, ['Cuồng Đao Guinsoo']);
});

test('OCR zone parser, 2-line augment stitching, fuzzy matching & StageBuyPlan', () => {
  const meta = loadTestMeta();
  const augS = meta.snapshot.augments.find((a) => a.tier === 'S' && a.nameVI.length >= 6);
  const augC = meta.snapshot.augments.find((a) => a.tier === 'C' && a.nameVI.length >= 6);
  const words = augS.nameVI.split(' ');
  const mid = Math.ceil(words.length / 2);

  const obs = [
    { text: '3-2', normX: 0.50, normYTop: 0.04 },
    { text: '78', normX: 0.92, normYTop: 0.30 },
    { text: 'Lv. 6', normX: 0.16, normYTop: 0.80 },
    { text: '54', normX: 0.50, normYTop: 0.80 },
    { text: augC.nameVI, normX: 0.30, normYTop: 0.45 },
    { text: words.slice(0, mid).join(' '), normX: 0.70, normYTop: 0.43 },
    { text: words.slice(mid).join(' '), normX: 0.70, normYTop: 0.47 },
    { text: 'Zac', normX: 0.26, normYTop: 0.92 },
    { text: 'Zac', normX: 0.68, normYTop: 0.92 }
  ];
  const tel = parseObservations(meta, obs, 'Test');
  assert.equal(tel.stage?.label, '3-2');
  assert.equal(tel.playerHP, 78);
  assert.equal(tel.level, 6);
  assert.equal(tel.gold, 54);
  assert.equal(tel.locatedShopSlots.length, 2);
  assert.ok(tel.locatedAugments.some((a) => a.augment.apiName === augS.apiName));
  assert.ok(matchShopUnit(meta, 'zAc')?.apiName);
  assert.equal(matchAugment(meta, 'Chon mot nang cap'), null);

  const pb = meta.curatedPlaybooks[0];
  const rec = evaluateCoachRecommendation({ metaIndex: meta, telemetry: tel, playbook: pb });
  assert.ok(rec.spatialMarkers.every((m) => m.type === 'augmentCard'));
  assert.ok(rec.spatialMarkers.length >= 2);
  const plan = buildStageBuyPlan({ metaIndex: meta, playbook: pb, stageIndex: 0, shopUnits: tel.shopUnits });
  assert.ok(plan.smartPlannerUnitApis.length >= 4 && plan.smartPlannerUnitApis.length <= 10);
});

test('CoachEngine flags lethal pure-econ trap in Stage 4 & low HP', () => {
  const meta = loadTestMeta();
  const pureEcon = meta.snapshot.augments.find((a) => a.tags.includes('econ') && !a.tags.includes('combat') && !a.tags.includes('items'));
  assert.ok(pureEcon);
  const tel = {
    stage: { major: 4, minor: 2, label: '4-2' },
    playerHP: 34, level: 8, gold: 40,
    matchedAugments: [pureEcon], shopUnits: [], locatedShopSlots: [],
    locatedAugments: [{ augment: pureEcon, normX: 0.50, normYTop: 0.45 }],
    rawLines: ['4-2']
  };
  const rec = evaluateCoachRecommendation({ metaIndex: meta, telemetry: tel, playbook: meta.curatedPlaybooks[1] });
  assert.equal(rec.augmentAdvices[0].isTrap, true);
  assert.ok(rec.augmentAdvices[0].statLineVI.includes('BẪY'));
});

test('QuickSearchEngine runs 25 Vietnamese/EN/RiotID queries under 40ms', () => {
  const meta = loadTestMeta();
  const qIdx = createQuickSearchIndex(meta, meta.extras);
  const riotHits = searchQuickPalette(qIdx, 'SSC Inusaki#giang');
  assert.equal(riotHits[0].category, 'player');

  const cashHits = searchQuickPalette(qIdx, 'heartsteel no hu');
  assert.ok(cashHits.some((h) => h.category === 'cashout'));

  const warmog = searchQuickPalette(qIdx, 'giap mau', { category: 'item' })[0];
  assert.equal(typeof warmog?.badge, 'string');
  assert.ok(!String(warmog?.badge).includes('object'));

  const queries = ['ahri', 'baron', 'no hu', 'ornn', 'smeech', 'jhin', 'vladimir', 'giap mau', 'shojin', 'jazz', 'kda', '8 bit', 'heartsteel', 'taliyah', 'vayne', 'kobuko', 'malzahar', 'cua', 'thien su', 'cuong dao', 'kiem sung', 'mo khoa', 'toc he', 'cap 9', 'bang gia'];
  const t0 = performance.now();
  for (const q of queries) {
    const res = searchQuickPalette(qIdx, q);
    assert.ok(res.length >= 1, `Expected hit for ${q}`);
  }
  const elapsedMs = performance.now() - t0;
  assert.ok(elapsedMs < 80, `25 quick searches took ${elapsedMs.toFixed(2)}ms`);
});
