import { matchAugment, matchShopUnit } from './trigram-ocr-matcher.mjs';

const STAGE_REGEX = /(?:^|\b)([1-7])\s*[-–]\s*([1-7])(?:\b|$)/;
const LEVEL_REGEX = /(?:lv\.?|lvl\.?|cấp|cap|level)\s*([1-9]|1[0-1])\b/i;
const GOLD_REGEX = /^(\d{1,3})\s*(?:vàng|vang|gold|g)?$/i;
const EXPLICIT_HP_REGEX = /(?:hp|máu|mau)\s*[:\-]?\s*(\d{1,3})\b|^(\d{1,3})\s*(?:hp|máu|mau)$/i;
const TRAILING_SIDEBAR_HP_REGEX = /(?:^|\s)(\d{1,3})$/;

export function parseStageCode(rawText) {
  const m = String(rawText || '').trim().match(STAGE_REGEX);
  if (!m) return null;
  const major = Number(m[1]);
  const minor = Number(m[2]);
  return { major, minor, label: `${major}-${minor}` };
}

function extractLevel(text) {
  const m = text.match(LEVEL_REGEX);
  return m ? Number(m[1]) : null;
}

function extractGold(text) {
  const m = text.match(GOLD_REGEX);
  if (!m) return null;
  const val = Number(m[1]);
  return val >= 0 && val <= 200 ? val : null;
}

function extractExplicitHP(text) {
  const m = text.match(EXPLICIT_HP_REGEX);
  if (!m) return null;
  const val = Number(m[1] || m[2]);
  return val >= 1 && val <= 115 ? val : null;
}

function extractTrailingSidebarHP(text) {
  if (/^\d{1,3}$/.test(text)) {
    const val = Number(text);
    return val >= 1 && val <= 115 ? val : null;
  }
  const m = text.match(TRAILING_SIDEBAR_HP_REGEX);
  if (!m) return null;
  const val = Number(m[1]);
  return val >= 1 && val <= 115 ? val : null;
}

export function parseObservations(metaIndex, observations, sourceName = 'live') {
  let stage = null;
  let level = null;
  let levelAnchor = null;
  let gold = null;
  const hpCandidates = [];
  const augments = [];
  const augSet = new Set();
  const locatedAugments = [];
  const shopUnits = [];
  const locatedShopSlots = [];
  const rawLines = [];

  for (const obs of observations || []) {
    const clean = String(obs.text || '').trim();
    if (!clean) continue;
    rawLines.push(clean);
    const nx = Number(obs.normX ?? 0);
    const ny = Number(obs.normYTop ?? 0);
    const nw = Number(obs.width ?? 0);
    const nh = Number(obs.height ?? 0);

    if (!stage && ny <= 0.15 && nx >= 0.18 && nx <= 0.82) {
      const parsed = parseStageCode(clean);
      if (parsed) stage = parsed;
    }
    if (level === null && ny >= 0.70 && nx <= 0.35) {
      const lv = extractLevel(clean);
      if (lv !== null) {
        level = lv;
        levelAnchor = { x: nx, yTop: ny };
      }
    }
    if (gold === null && ny >= 0.68 && ny <= 0.92 && nx >= 0.34 && nx <= 0.70) {
      const g = extractGold(clean);
      if (g !== null) gold = g;
    }

    const explicitHp = extractExplicitHP(clean);
    if (explicitHp !== null) {
      hpCandidates.unshift({ y: ny, val: explicitHp });
    } else if (nx >= 0.80 && ny >= 0.10 && ny <= 0.86) {
      const val = extractTrailingSidebarHP(clean);
      if (val !== null) hpCandidates.push({ y: ny, val });
    }

    if (ny >= 0.36 && ny <= 0.64 && nx >= 0.16 && nx <= 0.84) {
      const aug = matchAugment(metaIndex, clean);
      if (aug) {
        if (!augSet.has(aug.apiName)) { augSet.add(aug.apiName); augments.push(aug); }
        if (!locatedAugments.some((x) => x.augment.apiName === aug.apiName)) {
          locatedAugments.push({ augment: aug, normX: nx, normYTop: ny });
        }
      }
    }

    if (ny >= 0.82 && nx >= 0.16 && nx <= 0.86) {
      const unit = matchShopUnit(metaIndex, clean);
      if (unit) {
        if (!shopUnits.some((u) => u.apiName === unit.apiName)) shopUnits.push(unit);
        if (!locatedShopSlots.some((s) => Math.abs(s.normX - nx) < 0.055)) {
          locatedShopSlots.push({ unit, normX: nx, normYTop: ny, normWidth: nw, normHeight: nh });
        }
      }
    }
  }

  // Combine vertically stacked 2-line Augment titles
  const centerObs = (observations || [])
    .filter((o) => o.text && o.normYTop >= 0.36 && o.normYTop <= 0.64 && o.normX >= 0.16 && o.normX <= 0.84)
    .sort((a, b) => a.normYTop - b.normYTop);

  for (let i = 0; i < centerObs.length - 1; i += 1) {
    for (let j = i + 1; j < centerObs.length; j += 1) {
      const top = centerObs[i];
      const bot = centerObs[j];
      if (Math.abs(top.normX - bot.normX) <= 0.09 && (bot.normYTop - top.normYTop) <= 0.09) {
        const aug = matchAugment(metaIndex, `${top.text.trim()} ${bot.text.trim()}`);
        if (aug) {
          if (!augSet.has(aug.apiName)) { augSet.add(aug.apiName); augments.push(aug); }
          if (!locatedAugments.some((x) => x.augment.apiName === aug.apiName)) {
            locatedAugments.push({ augment: aug, normX: (top.normX + bot.normX) * 0.5, normYTop: top.normYTop });
          }
        }
      }
    }
  }

  locatedShopSlots.sort((a, b) => a.normX - b.normX);
  locatedAugments.sort((a, b) => a.normX - b.normX);

  if (!stage) {
    for (const line of rawLines) {
      const s = parseStageCode(line);
      if (s) { stage = s; break; }
    }
  }

  return {
    sourceName,
    stage,
    playerHP: hpCandidates.length ? hpCandidates[0].val : null,
    level,
    gold,
    matchedAugments: augments.slice(0, 4),
    shopUnits,
    locatedShopSlots,
    locatedAugments: locatedAugments.slice(0, 4),
    levelAnchor,
    detectedShopBounds: null,
    rawLines
  };
}

export function isCombatPhaseLikely(telemetry, hasTargetFrame = true) {
  return Boolean(
    hasTargetFrame
    && (telemetry?.shopUnits?.length || 0) === 0
    && !telemetry?.detectedShopBounds
    && (telemetry?.matchedAugments?.length || 0) === 0
  );
}
