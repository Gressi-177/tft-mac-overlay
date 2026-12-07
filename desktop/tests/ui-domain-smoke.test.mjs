import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  augmentCardBox,
  createMetaIndex,
  createQuickSearchIndex,
  defaultCalibrationProfile,
  evaluateCoachRecommendation,
  parseObservations,
  searchQuickPalette,
  shopCardBox
} from '../ui/vendor/tft-domain/index.mjs';
import {
  buildTeamCodeForComp,
  renderBoardDrawer,
  renderFlexDrawer,
  renderLobbyDrawer,
  renderPinDrawer,
  renderPoolDrawer,
  resolveActiveComp
} from '../ui/top-dock-board.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const RES_DIR = path.resolve(HERE, '../../Sources/TFTDomain/Resources');

function loadRealBundle() {
  const read = (f) => JSON.parse(fs.readFileSync(path.join(RES_DIR, f), 'utf8'));
  return {
    snapshot: read('seed_snapshot.json'),
    curatedPlaybooks: read('curated_playbooks.json'),
    userPlaybooks: read('curated_playbooks.json'),
    extras: read('set19_extras.json'),
    academy: read('tftacademy_seed.json')
  };
}

test('Top Dock all 5 drawers render real Set 19 data without undefined or exceptions', () => {
  const bundle = loadRealBundle();
  const metaIndex = createMetaIndex({
    snapshot: bundle.snapshot,
    curatedPlaybooks: bundle.curatedPlaybooks,
    academySeed: bundle.academy,
    extras: bundle.extras
  });
  const comp = resolveActiveComp(bundle, bundle.snapshot.comps[0].id);
  assert.ok(comp && comp.title);

  const boardHtml = renderBoardDrawer(bundle, comp, metaIndex, 8, false, comp.id);
  assert.match(boardHtml, /hex-cell filled/);
  assert.doesNotMatch(boardHtml, /undefined/);

  const freeHtml = renderFlexDrawer(metaIndex, comp, { isProActive: false, remainingTrialSessions: 3 });
  assert.match(freeHtml, /Dùng thử 1 trận/);

  const proFlexHtml = renderFlexDrawer(metaIndex, comp, { isProActive: true });
  assert.match(proFlexHtml, /data-pin-id/);
  assert.doesNotMatch(proFlexHtml, /undefined/);

  const proPoolHtml = renderPoolDrawer(metaIndex, comp, 8, { isProActive: true });
  assert.match(proPoolHtml, /Toán Siêu Bội/);
  assert.doesNotMatch(proPoolHtml, /NaN|undefined/);

  const lobbyHtml = renderLobbyDrawer({ opponents: [{ riotId: 'Rival1#VN2' }, { riotId: 'Rival2#VN2' }] });
  assert.match(lobbyHtml, /Rival1#VN2/);

  const pinHtml = renderPinDrawer(bundle, comp.id);
  assert.match(pinHtml, /Đang ghim/);

  const code = buildTeamCodeForComp(comp, metaIndex);
  assert.match(code, /^02[0-9a-f]{30}TFTSet19$/i);
});

test('Quick Palette search and Spatial AR box math execute cleanly on real seeds', () => {
  const bundle = loadRealBundle();
  const metaIndex = createMetaIndex({
    snapshot: bundle.snapshot,
    curatedPlaybooks: bundle.curatedPlaybooks,
    academySeed: bundle.academy,
    extras: bundle.extras
  });
  const qIdx = createQuickSearchIndex(metaIndex, bundle.extras);
  const hits = searchQuickPalette(qIdx, 'ahri', { limit: 12 });
  assert.ok(hits.length >= 2);
  assert.ok(hits.some((h) => h.compIdToPin));

  const telemetry = parseObservations(metaIndex, [
    { text: '2-1', normX: 0.5, normYTop: 0.04, width: 0.04, height: 0.03 },
    { text: 'Lv. 4', normX: 0.16, normYTop: 0.88, width: 0.04, height: 0.03 },
    { text: '10', normX: 0.5, normYTop: 0.80, width: 0.02, height: 0.02 },
    { text: 'Ahri', normX: 0.30, normYTop: 0.94, width: 0.04, height: 0.03 }
  ]);
  const coach = evaluateCoachRecommendation({
    metaIndex,
    telemetry,
    playbook: bundle.curatedPlaybooks[0]
  });
  assert.ok(coach.phaseTitle);

  const prof = defaultCalibrationProfile();
  const augBox = augmentCardBox({ normX: 0.5, winW: 1920, winH: 1080, profile: prof });
  const shBox = shopCardBox({ slotIndex: 2, winW: 1920, winH: 1080, profile: prof });
  assert.ok(Number.isFinite(augBox.badgeX) && Number.isFinite(shBox.frameCenterX));
});
