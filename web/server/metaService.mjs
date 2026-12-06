import fs from 'node:fs';
import path from 'node:path';
import { REPO_ROOT } from './db.mjs';

let cachedSummary = null;

export function getMetaSummary() {
  if (cachedSummary) return cachedSummary;

  const snapPath = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources', 'seed_snapshot.json');
  if (!fs.existsSync(snapPath)) {
    return {
      tftSet: 'TFTSet19',
      totalMatchesAnalyzed: 0,
      compsCount: 0,
      unitsCount: 0,
      itemsCount: 0,
      augmentsCount: 0,
      comps: []
    };
  }

  const raw = JSON.parse(fs.readFileSync(snapPath, 'utf8'));
  const unitByApi = new Map();
  for (const u of raw.units || []) {
    unitByApi.set(u.apiName, u);
  }

  const itemByNameVI = new Map();
  for (const it of raw.items || []) {
    if (!itemByNameVI.has(it.nameVI) || !String(it.apiName).toLowerCase().includes('radiant')) {
      itemByNameVI.set(it.nameVI, it);
    }
  }

  const topComps = (raw.comps || []).slice(0, 12).map((comp) => {
    const carriesByApi = new Map();
    for (const c of comp.carries || []) {
      carriesByApi.set(c.unitApi, c);
    }

    const units = (comp.unitApis || []).slice(0, 10).map((api) => {
      const u = unitByApi.get(api);
      const carry = carriesByApi.get(api);
      const items = (carry?.itemsVI || []).slice(0, 3).map((itemName) => {
        const it = itemByNameVI.get(itemName);
        return {
          nameVI: itemName,
          iconUrl: it ? `https://cdn.metatft.com/file/metatft/items/${String(it.apiName).toLowerCase()}.png` : null
        };
      });
      return {
        apiName: api,
        nameVI: u?.nameVI || api.replace(/^DA_/, '').replace(/19$/, ''),
        cost: u?.cost || 1,
        isCarry: Boolean(carry),
        isUnlockable: Boolean(u?.unlockVI),
        iconUrl: `https://cdn.metatft.com/file/metatft/champions/${String(api).toLowerCase()}.png`,
        items
      };
    });

    return {
      id: comp.id,
      title: comp.title,
      tier: comp.tier || 'S',
      style: comp.style || 'Fast 8',
      avgPlacement: comp.avgPlacement || 4.1,
      winRate: comp.winRate || 14.0,
      top4Rate: comp.top4Rate || 58.0,
      teamCode: comp.teamCode || '',
      units
    };
  });

  cachedSummary = {
    tftSet: raw.tftSet || 'TFTSet19',
    syncedAtISO: raw.syncedAtISO || new Date().toISOString(),
    totalMatchesAnalyzed: raw.totalMatchesAnalyzed || 0,
    compsCount: (raw.comps || []).length,
    unitsCount: (raw.units || []).length,
    itemsCount: (raw.items || []).length,
    augmentsCount: (raw.augments || []).length,
    comps: topComps
  };
  return cachedSummary;
}
