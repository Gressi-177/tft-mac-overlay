#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { buildTFTAcademySeedPayload } from '../web/server/tftAcademyNormalizer.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');
const SEED_PATH = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'seed_snapshot.json');
const OUT_PATH = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'tftacademy_seed.json');

async function fetchJSON(url) {
  const res = await fetch(url, {
    headers: { 'User-Agent': 'TFTOverlay-SeedSync/5.1', Accept: 'application/json' },
    signal: AbortSignal.timeout(20_000)
  });
  if (!res.ok) {
    throw new Error(`HTTP ${res.status} fetching ${url}`);
  }
  return res.json();
}

async function main() {
  const seedSnapshot = JSON.parse(fs.readFileSync(SEED_PATH, 'utf8'));
  const setMatch = String(seedSnapshot.tftSet || 'TFTSet19').match(/\d+/);
  const setNum = setMatch ? Number(setMatch[0]) : 19;

  const [compsData, augmentsData, itemsData, championsData] = await Promise.all([
    fetchJSON(`https://tftacademy.com/api/tierlist/comps?set=${setNum}`),
    fetchJSON(`https://tftacademy.com/api/tierlist/augments?set=${setNum}`),
    fetchJSON(`https://tftacademy.com/api/tierlist/items?set=${setNum}`),
    fetchJSON(`https://tftacademy.com/api/assets/champions?set=${setNum}`)
  ]);

  const payload = buildTFTAcademySeedPayload({
    seedSnapshot,
    compsData,
    augmentsData,
    itemsData,
    championsData
  });

  const rawOut = JSON.stringify(payload, null, 2) + '\n';
  if (/\[[FD]\]|Bấm\s+[FD]/i.test(rawOut)) {
    throw new Error('Generated tftacademy_seed.json contains forbidden [F]/[D] hotkey clutter');
  }

  fs.writeFileSync(OUT_PATH, rawOut, 'utf8');
  console.log(
    `Synced TFTAcademy Set ${setNum} -> ${path.relative(REPO_ROOT, OUT_PATH)} ` +
    `(guides=${payload.compGuides.length}, unitBIS=${Object.keys(payload.unitCuratedBIS).length}, ` +
    `augStage=${Object.keys(payload.augmentStageTiers).length}, itemsPro=${Object.keys(payload.itemProTiers).length})`
  );
}

main().catch((err) => {
  console.error('❌ TFTAcademy seed sync failed:', err.message);
  process.exit(1);
});
