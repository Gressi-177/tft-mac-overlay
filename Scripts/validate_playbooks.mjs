#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');

const SEED_PATH = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'seed_snapshot.json');
const PLAYBOOKS_PATH = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'curated_playbooks.json');

const VALID_PLAYSTYLES = new Set([
  'Fast 9 / 10',
  'Fast 8 Chuẩn',
  'Reroll Cấp 6',
  'Reroll Cấp 7',
  'Linh Hoạt (Flex)'
]);

const HOTKEY_RE = /(?:\[F\]|\[D\]|Bấm F|Bấm D)/i;

function loadJSON(filePath) {
  return JSON.parse(fs.readFileSync(filePath, 'utf8'));
}

function validatePlaybook(pb, lookups) {
  const errors = [];
  const warnings = [];
  const { unitMap, itemMap, compMap } = lookups;

  if (!pb.id || !pb.title) errors.push('Missing id or title');
  if (!VALID_PLAYSTYLES.has(pb.playstyle)) {
    errors.push(`Invalid playstyle '${pb.playstyle}'`);
  }
  if (pb.linkedCompId && !compMap.has(pb.linkedCompId)) {
    errors.push(`linkedCompId '${pb.linkedCompId}' not found in seed_snapshot.json`);
  }

  // Hotkey leak check across entire JSON payload
  const rawStr = JSON.stringify(pb);
  if (HOTKEY_RE.test(rawStr)) {
    errors.push('Contains forbidden [F]/[D] hotkey clutter text');
  }

  // Carries + Items validation + anti-Emblem bias check
  if (!Array.isArray(pb.carries) || pb.carries.length < 2) {
    errors.push('Must specify at least 2 carry builds');
  }
  for (const cr of pb.carries || []) {
    if (!unitMap.has(cr.unitApi)) errors.push(`Unknown carry unitApi: ${cr.unitApi}`);
    for (const itemName of cr.itemsVI || []) {
      const it = itemMap.get(itemName);
      if (!it) {
        errors.push(`Unknown carry item: '${itemName}' on ${cr.unitApi}`);
      } else {
        const lowApi = String(it.apiName || '').toLowerCase();
        if (lowApi.includes('emblem') || itemName.startsWith('Ấn ')) {
          errors.push(`Primary carry build contains uncraftable Emblem bias: '${itemName}' on ${cr.unitApi}`);
        }
        if (lowApi.includes('radiant') || itemName.includes('Ánh Sáng')) {
          errors.push(`Primary carry build contains Radiant RNG bias: '${itemName}' on ${cr.unitApi}`);
        }
      }
    }
  }

  // Stages & 4x7 Hex board validation
  if (!Array.isArray(pb.stages) || pb.stages.length < 4) {
    errors.push(`Expected >= 4 stages, got ${(pb.stages || []).length}`);
  }
  for (const st of pb.stages || []) {
    const label = `${pb.id}:${st.id || st.title}`;
    for (const api of st.unitApis || []) {
      if (!unitMap.has(api)) errors.push(`${label} unknown unitApi '${api}'`);
    }
    for (const api of st.benchHoldApis || []) {
      if (!unitMap.has(api)) errors.push(`${label} unknown benchHoldApi '${api}'`);
    }
    for (const api of st.transitionInApis || []) {
      if (!unitMap.has(api)) errors.push(`${label} unknown transitionInApi '${api}'`);
    }
    for (const api of st.transitionOutApis || []) {
      if (!unitMap.has(api)) errors.push(`${label} unknown transitionOutApi '${api}'`);
    }

    const usedCoords = new Set();
    for (const pos of st.positions || []) {
      if (!unitMap.has(pos.unitApi)) errors.push(`${label} unknown positioned unit '${pos.unitApi}'`);
      if (!(Number.isInteger(pos.row) && pos.row >= 0 && pos.row <= 3)) {
        errors.push(`${label} invalid row ${pos.row} on ${pos.unitApi}`);
      }
      if (!(Number.isInteger(pos.col) && pos.col >= 0 && pos.col <= 6)) {
        errors.push(`${label} invalid col ${pos.col} on ${pos.unitApi}`);
      }
      const key = `${pos.row},${pos.col}`;
      if (usedCoords.has(key)) {
        errors.push(`${label} duplicate hex coordinate (${key}) on ${pos.unitApi}`);
      }
      usedCoords.add(key);
    }

    for (const alt of st.altOpeners || []) {
      const altCoords = new Set();
      for (const api of alt.unitApis || []) {
        if (!unitMap.has(api)) errors.push(`${label} altOpener unknown unitApi '${api}'`);
      }
      for (const pos of alt.positions || []) {
        if (!unitMap.has(pos.unitApi)) errors.push(`${label} altOpener unknown pos unit '${pos.unitApi}'`);
        if (pos.row < 0 || pos.row > 3 || pos.col < 0 || pos.col > 6) {
          errors.push(`${label} altOpener out-of-bounds hex (${pos.row},${pos.col})`);
        }
        const key = `${pos.row},${pos.col}`;
        if (altCoords.has(key)) errors.push(`${label} altOpener collision (${key})`);
        altCoords.add(key);
      }
    }

    for (const h of st.itemHolders || []) {
      if (!unitMap.has(h.holderApi)) errors.push(`${label} unknown holderApi '${h.holderApi}'`);
      for (const itName of h.itemsVI || []) {
        if (!itemMap.has(itName)) errors.push(`${label} unknown holder item '${itName}' on ${h.holderApi}`);
      }
    }
  }

  // Special domain invariants required by existing Swift tests
  if (pb.id === 'lilbear-jazz-set19') {
    for (const st of pb.stages || []) {
      if ((st.unitApis || []).length !== st.targetLevel) {
        errors.push(`lilbear step Lv${st.targetLevel} must have exact ${st.targetLevel} unitApis`);
      }
    }
    if ((pb.stages?.[0]?.altOpeners || []).length < 2) {
      errors.push('lilbear step 1 must have >= 2 altOpeners');
    }
  }

  // 100-Point Challenger Rubric Score
  let score = 0;
  // 1. Referential Integrity (25 pts)
  score += errors.length === 0 ? 25 : 0;
  // 2. Multi-Source Triangulation (15 pts)
  const srcCount = (pb.sources || []).length;
  score += srcCount >= 3 ? 15 : (srcCount === 2 ? 10 : 0);
  // 3. Unlock Mechanics Depth (20 pts)
  const unlockLen = (pb.unlockSecrets || []).length;
  score += unlockLen >= 3 ? 20 : (unlockLen >= 2 ? 15 : (unlockLen === 1 ? 8 : 0));
  // 4. Stage / Holder / Positioning Completeness (20 pts)
  const hasHoldersEverywhere = (pb.stages || []).every((s) => (s.itemHolders || []).length >= 1 && (s.checklist || []).length >= 1 && (s.positions || []).length >= 4);
  if (!hasHoldersEverywhere) warnings.push('Some stage missing holders, checklist, or 4+ positions');
  score += ((pb.stages || []).length >= 4 && hasHoldersEverywhere ? 14 : 7);
  score += ((pb.positioningTips || []).length >= 2 ? 6 : 3);
  // 5. Decision Actionability: Commit / Avoid / Pivot (20 pts)
  const commitPts = (pb.commitWhen || []).length >= 2 ? 7 : 3;
  const avoidPts = (pb.avoidWhen || []).length >= 2 ? 7 : 3;
  const pivotPts = (pb.pivotRoutes || []).length >= 2 ? 6 : 2;
  score += commitPts + avoidPts + pivotPts;

  return { id: pb.id, title: pb.title, score, errors, warnings };
}

function main() {
  if (!fs.existsSync(SEED_PATH)) {
    console.error('Missing seed_snapshot.json at', SEED_PATH);
    process.exit(1);
  }
  if (!fs.existsSync(PLAYBOOKS_PATH)) {
    console.error('Missing curated_playbooks.json at', PLAYBOOKS_PATH);
    process.exit(1);
  }

  const seed = loadJSON(SEED_PATH);
  const playbooks = loadJSON(PLAYBOOKS_PATH);

  const unitMap = new Map((seed.units || []).map((u) => [u.apiName, u]));
  const itemMap = new Map();
  for (const it of seed.items || []) {
    if (!itemMap.has(it.nameVI) || !String(it.apiName).toLowerCase().includes('radiant')) {
      itemMap.set(it.nameVI, it);
    }
  }
  const compMap = new Map((seed.comps || []).map((c) => [c.id, c]));

  console.log(`Validating ${playbooks.length} curated playbooks against ${unitMap.size} units & ${itemMap.size} items...`);
  let totalErrors = 0;
  let minScore = 100;

  for (const pb of playbooks) {
    const res = validatePlaybook(pb, { unitMap, itemMap, compMap });
    totalErrors += res.errors.length;
    minScore = Math.min(minScore, res.score);
    const badge = res.errors.length === 0 && res.score >= 90 ? 'PASS' : 'FAIL';
    console.log(`  [${badge}] ${res.id} -> Score ${res.score}/100 | Errors: ${res.errors.length}`);
    for (const err of res.errors) console.error(`    ERROR: ${err}`);
    for (const w of res.warnings) console.warn(`    WARN:  ${w}`);
  }

  if (playbooks.length < 7) {
    console.error(`Expected at least 7 curated playbooks, found ${playbooks.length}`);
    process.exit(1);
  }
  if (totalErrors > 0 || minScore < 90) {
    console.error(`Validation failed! totalErrors=${totalErrors}, minScore=${minScore}`);
    process.exit(1);
  }
  console.log(`All ${playbooks.length} curated playbooks PASSED (minScore=${minScore}/100, 0 errors).`);
}

main();
