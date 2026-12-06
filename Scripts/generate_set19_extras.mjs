import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');
const SEED_PATH = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'seed_snapshot.json');
const OUT_PATH = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'set19_extras.json');

function cleanHTML(raw) {
  return String(raw || '')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;/gi, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

async function main() {
  const seed = JSON.parse(fs.readFileSync(SEED_PATH, 'utf8'));
  const itemByApi = new Map();
  for (const it of seed.items || []) {
    if (!itemByApi.has(it.apiName)) {
      itemByApi.set(it.apiName, it);
    }
  }

  let existing = {};
  if (fs.existsSync(OUT_PATH)) {
    try { existing = JSON.parse(fs.readFileSync(OUT_PATH, 'utf8')); } catch { existing = {}; }
  }

  let encounters = existing.encounters || [];
  let unitAltItemsByComp = existing.unitAltItemsByComp || {};

  try {
    const [viRes, cbRes] = await Promise.all([
      fetch('https://data.metatft.com/lookups/TFTSet19_latest_vi_vn.json', { signal: AbortSignal.timeout(15000) }).then((r) => r.json()),
      fetch('https://api-hc.metatft.com/tft-comps-api/comp_builds', { signal: AbortSignal.timeout(15000) }).then((r) => r.json())
    ]);

    for (const it of viRes.items || []) {
      if (!itemByApi.has(it.apiName) && it.name) {
        itemByApi.set(it.apiName, { apiName: it.apiName, nameVI: it.name });
      }
    }

    if (Array.isArray(viRes.encounters) && viRes.encounters.length > 0) {
      encounters = viRes.encounters
        .filter((e) => e && e.name)
        .map((e) => ({
          apiName: e.apiName || '',
          nameVI: e.name,
          nameEN: e.en_name || e.name,
          descVI: cleanHTML(e.postSpawnDesc || e.desc || ''),
          tags: e.tags || []
        }));
    }

    const buildsRoot = cbRes?.results || {};
    const nextAlt = {};
    for (const comp of seed.comps || []) {
      const clusterId = String(comp.id || '');
      const cidNum = clusterId.replace(/^cluster_/, '').replace(/[^0-9]/g, '');
      const clusterEntry = buildsRoot[cidNum] || buildsRoot[clusterId];
      if (!clusterEntry || !Array.isArray(clusterEntry.builds)) continue;

      const byUnit = {};
      for (const b of clusterEntry.builds) {
        const uApi = b.unit;
        if (!uApi || !Array.isArray(b.buildName)) continue;
        if (!byUnit[uApi]) byUnit[uApi] = new Map();
        for (const itApi of b.buildName) {
          const itemNameVI = itemByApi.get(itApi)?.nameVI;
          if (!itemNameVI) continue;
          const prev = byUnit[uApi].get(itemNameVI) || { nameVI: itemNameVI, count: 0, avg: b.avg || 4.1, delta: b.place_change || 0 };
          prev.count += (b.count || 1);
          if ((b.place_change || 0) < prev.delta) {
            prev.avg = b.avg || prev.avg;
            prev.delta = b.place_change || prev.delta;
          }
          byUnit[uApi].set(itemNameVI, prev);
        }
      }

      const carriesSet = new Map();
      for (const c of comp.carries || []) {
        carriesSet.set(c.unitApi, new Set(c.itemsVI || []));
      }

      const unitMap = {};
      for (const [uApi, mapObj] of Object.entries(byUnit)) {
        const primarySet = carriesSet.get(uApi) || new Set();
        const alts = Array.from(mapObj.values())
          .filter((x) => !primarySet.has(x.nameVI))
          .sort((a, b) => a.delta - b.delta || b.count - a.count)
          .slice(0, 3)
          .map((x) => ({
            nameVI: x.nameVI,
            avg: Number((x.avg || 4.0).toFixed(2)),
            delta: Number((x.delta || 0).toFixed(2))
          }));
        if (alts.length > 0) {
          unitMap[uApi] = alts;
        }
      }
      if (Object.keys(unitMap).length > 0) {
        nextAlt[comp.id] = unitMap;
      }
    }

    if (Object.keys(nextAlt).length > 0) {
      unitAltItemsByComp = nextAlt;
    }
  } catch (err) {
    console.warn('[generate_set19_extras] Network fetch skipped/failed, preserving existing:', err.message);
  }

  const output = {
    tftSet: seed.tftSet || 'TFTSet19',
    generatedAtISO: new Date().toISOString(),
    encounters,
    unitAltItemsByComp
  };

  fs.writeFileSync(OUT_PATH, JSON.stringify(output, null, 2));
  console.log(`Wrote ${OUT_PATH}: ${encounters.length} encounters, ${Object.keys(unitAltItemsByComp).length} comps with alt item builds.`);
}

main();
