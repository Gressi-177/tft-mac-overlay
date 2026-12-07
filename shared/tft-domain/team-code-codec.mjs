/** Generates an official Riot Team Planner code (`02` + 10 3-hex-char slots + `TFTSetXX`). */
export function encodeTeamCode(unitApis, snapshot) {
  const byApi = new Map((snapshot?.units || []).map((u) => [u.apiName, u]));
  const ordered = (unitApis || [])
    .map((api) => byApi.get(api))
    .filter((u) => u && u.code)
    .slice(0, 10)
    .sort((a, b) => a.cost - b.cost || a.nameVI.localeCompare(b.nameVI));

  let result = '02';
  for (let i = 0; i < 10; i += 1) {
    result += i < ordered.length
      ? String(ordered[i].code).toLowerCase().padStart(3, '0')
      : '000';
  }
  return result + (snapshot?.tftSet || 'TFTSet19');
}

/** Decodes a Riot Team Planner code (`02...TFTSet19`) back into `{ tftSet, units }`. */
export function decodeTeamCode(rawCode, snapshot) {
  const trimmed = String(rawCode || '').trim();
  if (trimmed.length < 32 || !trimmed.startsWith('02')) return null;

  const byCode = new Map();
  for (const u of snapshot?.units || []) {
    if (u.code) {
      const low = String(u.code).toLowerCase();
      if (!byCode.has(low)) byCode.set(low, u);
    }
  }

  const hexBody = trimmed.slice(2, 32).toLowerCase();
  const setSuffix = trimmed.slice(32);
  const units = [];
  for (let slot = 0; slot < 10; slot += 1) {
    const chunk = hexBody.slice(slot * 3, slot * 3 + 3);
    if (chunk === '000') continue;
    const stripped = chunk.replace(/^0+/, '') || '0';
    const unit = byCode.get(chunk) || byCode.get(stripped);
    if (unit) units.push(unit);
  }
  if (!units.length) return null;
  return { tftSet: setSuffix || snapshot?.tftSet || 'TFTSet19', units };
}

/** Computes active non-unique traits for a list of unit apiNames. */
export function computeActiveNonUniqueTraits(unitApis, snapshot) {
  const byApi = new Map((snapshot?.units || []).map((u) => [u.apiName, u]));
  const traitByName = new Map();
  for (const t of snapshot?.traits || []) {
    if (!traitByName.has(t.nameVI)) traitByName.set(t.nameVI, t);
  }

  const counts = new Map();
  for (const api of new Set(unitApis || [])) {
    const u = byApi.get(api);
    if (!u) continue;
    for (const tr of u.traitsVI || []) counts.set(tr, (counts.get(tr) || 0) + 1);
  }

  const active = [];
  for (const [name, count] of counts.entries()) {
    const tObj = traitByName.get(name);
    if (!tObj || tObj.isUnique) continue;
    const minBp = tObj.breakpoints?.[0];
    if (typeof minBp === 'number' && count >= minBp) {
      active.push({ name, count, breakpoint: minBp });
    }
  }
  return active.sort((a, b) => b.count - a.count);
}

/** Extracts all unique Unlockable quests across every stage of a Playbook. */
export function extractUnlockTasks(playbook, snapshot) {
  const byApi = new Map((snapshot?.units || []).map((u) => [u.apiName, u]));
  const seen = new Set();
  const tasks = [];
  for (const stage of playbook?.stages || []) {
    for (const api of stage.unitApis || []) {
      if (seen.has(api)) continue;
      seen.add(api);
      const u = byApi.get(api);
      if (u?.unlockVI) {
        tasks.push({
          unitApi: u.apiName,
          unitNameVI: u.nameVI,
          cost: u.cost,
          requiredLevel: u.unlockLevel ?? null,
          conditionVI: u.unlockVI
        });
      }
    }
  }
  return tasks.sort((a, b) => a.cost - b.cost);
}
