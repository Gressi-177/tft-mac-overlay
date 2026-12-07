export {
  COMPONENT_NAME_MAP,
  EARLY_SLAM_NORMS,
  normalizeText,
  toUtf8Bytes,
  trigrams,
  boundedUtf8Distance,
  isUnlockableUnit
} from './text-normalizer.mjs';

export {
  createMetaIndex,
  matchAugment,
  matchShopUnit,
  computeCompDifficulty,
  computeActiveTraitBadges
} from './trigram-ocr-matcher.mjs';

export {
  encodeTeamCode,
  decodeTeamCode,
  computeActiveNonUniqueTraits,
  extractUnlockTasks
} from './team-code-codec.mjs';

export {
  PLAYSTYLE_LABELS,
  mapPlaystyle,
  encodeBase64UrlUtf8,
  decodeBase64Flexible,
  parseDeepLink,
  encodePlaybookUrl
} from './deep-link-codec.mjs';

export {
  parseStageCode,
  parseObservations,
  isCombatPhaseLikely
} from './ocr-zone-parser.mjs';

export { projectEconomyToNextSpike } from './economy-projector.mjs';
export {
  ODDS_TABLE,
  getLevelShopOdds,
  getPoolCopies,
  defaultXpCostToNextLevel,
  simulateBagDepletion,
  computeExpectedGoldToHit,
  estimateRolldown
} from './shop-odds-math.mjs';
export { rankFlexComps } from './flex-line-finder.mjs';
export { buildStageBuyPlan } from './stage-buy-planner.mjs';
export { scoreAugmentContextual, buildPlaystyleGuidance, evaluateCoachRecommendation } from './coach-engine.mjs';
export {
  SHOP_SLOT_OFFSETS_1080,
  AUGMENT_SLOT_OFFSETS_1080,
  hudScale,
  resolutionKey,
  defaultCalibrationProfile,
  solveShopGridFromOcr,
  refineHudCalibration,
  shopSlotIndex,
  shopCardBox,
  augmentSlotIndex,
  augmentCardBox
} from './hud-geometry-resolver.mjs';
export { nextLikelyOpponentIds, parseEoGReport } from './post-game-analyzer.mjs';
export { DEFAULT_CASHOUT_TABLES, createQuickSearchIndex, searchQuickPalette } from './quick-search-engine.mjs';
