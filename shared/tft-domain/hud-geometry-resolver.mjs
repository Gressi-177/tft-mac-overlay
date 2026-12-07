export const SHOP_SLOT_OFFSETS_1080 = [-385.0, -185.0, 15.0, 215.0, 415.0];
export const AUGMENT_SLOT_OFFSETS_1080 = [-408.0, 0.0, 405.0];

export const hudScale = (winW, winH) => Math.min(winW / 1920.0, winH / 1080.0);

export const resolutionKey = (winW, winH, uiScale = 1.0) =>
  `${Math.round(winW)}x${Math.round(winH)}_ui${Math.round(uiScale * 100)}`;

export function defaultCalibrationProfile(winW = 1920, winH = 1080, uiScale = 1.0) {
  return {
    resolutionKey: resolutionKey(winW, winH, uiScale),
    uiScale,
    safeZoneInsetRatio: 0.0,
    shopOffsetX: 0.0,
    shopOffsetY: 0.0,
    shopWidthScale: 1.0,
    augmentOffsetX: 0.0,
    augmentOffsetY: 0.0,
    lockedShopBounds: null
  };
}

/** Fits a 1D linear Shop Grid (`X_i = X_0 + i * Stride`) from >= 2 left-aligned OCR slots. */
export function solveShopGridFromOcr(slots, winW, winH) {
  const sorted = [...(slots || [])].sort((a, b) => (a.normX - (a.normWidth || 0) * 0.5) - (b.normX - (b.normWidth || 0) * 0.5));
  if (sorted.length < 2 || winW <= 100 || winH <= 100) return null;

  const scale = hudScale(winW, winH);
  const refStrideNorm = (200.0 * scale) / winW;
  const refFirstLeftNorm = (winW * 0.5 - 485.0 * scale) / winW;
  const leftEdges = sorted.map((s) => Math.max(0.10, s.normX - (s.normWidth || 0) * 0.5));
  const k = leftEdges.length;

  const combos = [];
  const backtrack = (start, cur) => {
    if (cur.length === k) { combos.push([...cur]); return; }
    if (start > 4 || 5 - start < k - cur.length) return;
    for (let idx = start; idx < 5; idx += 1) { cur.push(idx); backtrack(idx + 1, cur); cur.pop(); }
  };
  backtrack(0, []);

  let bestFit = null;
  for (const combo of combos) {
    const s0 = combo[0];
    const sSpan = combo[k - 1] - s0;
    if (sSpan < 1.0) continue;
    const stride = (leftEdges[k - 1] - leftEdges[0]) / sSpan;
    if (stride < refStrideNorm * 0.72 || stride > refStrideNorm * 1.32) continue;

    const x0 = leftEdges[0] - s0 * stride;
    if (x0 < 0.14 || x0 > 0.42 || x0 + 5.0 * stride > 0.90) continue;

    let mse = 0.0;
    for (let i = 0; i < k; i += 1) {
      const err = leftEdges[i] - (x0 + combo[i] * stride);
      mse += err * err;
    }
    mse /= k;
    if (mse > 0.00035) continue;

    const stridePenalty = Math.abs(stride - refStrideNorm) / Math.max(0.001, refStrideNorm);
    const originPenalty = Math.abs(x0 - refFirstLeftNorm);
    const cost = mse * 1200.0 + stridePenalty * 0.28 + originPenalty * 0.22;
    if (!bestFit || cost < bestFit.cost) bestFit = { cost, x0, stride, mse };
  }
  if (!bestFit) return null;

  const cardWidthNorm = bestFit.stride * 0.96;
  const firstSlotCenterNormX = (bestFit.x0 - bestFit.stride * 0.025) + cardWidthNorm * 0.5;
  const avgTextBottom = sorted.reduce((acc, s) => acc + s.normYTop + (s.normHeight || 0), 0) / k;
  const cardBottomNormY = Math.min(0.996, Math.max(0.88, avgTextBottom + 0.006));
  const cardHeightNorm = cardWidthNorm * (148.0 / 192.0) * (winW / winH);
  const cardTopNormY = Math.max(0.75, cardBottomNormY - cardHeightNorm);
  const confidence = Math.max(0.65, Math.min(0.98, 0.72 + k * 0.05 - bestFit.mse * 300.0));

  return {
    firstSlotCenterNormX,
    slotStrideNormX: bestFit.stride,
    cardWidthNorm,
    cardTopNormY,
    cardBottomNormY,
    confidence
  };
}

/** Blends OCR / pixel grid bounds into the calibration profile using EMA without drift. */
export function refineHudCalibration({ profile, telemetry, winW, winH }) {
  const next = { ...profile };
  if (winW <= 100 || winH <= 100) return next;

  const ocrBounds = solveShopGridFromOcr(telemetry?.locatedShopSlots || [], winW, winH);
  const refStrideNorm = (200.0 * hudScale(winW, winH)) / winW;

  let cand = ocrBounds;
  if (!cand && (telemetry?.shopUnits?.length || 0) > 0 && telemetry?.detectedShopBounds?.confidence >= 0.74) {
    cand = telemetry.detectedShopBounds;
  }
  if (!cand) return next;

  const strideDeltaRatio = Math.abs(cand.slotStrideNormX - refStrideNorm) / Math.max(0.0001, refStrideNorm);
  if (strideDeltaRatio > 0.28) return next;

  const prev = next.lockedShopBounds;
  if (!prev) {
    next.lockedShopBounds = cand;
    return next;
  }
  const alpha = ocrBounds ? 0.35 : 0.20;
  const lerp = (a, b) => a * (1 - alpha) + b * alpha;
  next.lockedShopBounds = {
    firstSlotCenterNormX: lerp(prev.firstSlotCenterNormX, cand.firstSlotCenterNormX),
    slotStrideNormX: lerp(prev.slotStrideNormX, cand.slotStrideNormX),
    cardWidthNorm: lerp(prev.cardWidthNorm, cand.cardWidthNorm),
    cardTopNormY: lerp(prev.cardTopNormY, cand.cardTopNormY),
    cardBottomNormY: lerp(prev.cardBottomNormY, cand.cardBottomNormY),
    confidence: Math.max(prev.confidence, cand.confidence)
  };
  return next;
}

export function shopSlotIndex(normX, winW, winH, profile = defaultCalibrationProfile()) {
  if (profile.lockedShopBounds) {
    const leftEdge0 = profile.lockedShopBounds.firstSlotCenterNormX - profile.lockedShopBounds.slotStrideNormX * 0.5;
    const raw = Math.floor((normX - leftEdge0) / Math.max(0.01, profile.lockedShopBounds.slotStrideNormX));
    return Math.min(4, Math.max(0, raw));
  }
  const scale = hudScale(winW, winH) * profile.uiScale * (1.0 - profile.safeZoneInsetRatio);
  const obsX = normX * winW - profile.shopOffsetX * hudScale(winW, winH);
  const leftEdge = winW * 0.5 - 485.0 * scale * profile.shopWidthScale;
  const stride = 200.0 * scale * profile.shopWidthScale;
  return Math.min(4, Math.max(0, Math.floor((obsX - leftEdge) / Math.max(1.0, stride))));
}

export function shopCardBox({ slotIndex = null, normX = null, normYTop = null, winW, winH, profile = defaultCalibrationProfile() }) {
  const slot = slotIndex !== null ? Math.min(4, Math.max(0, slotIndex)) : shopSlotIndex(normX, winW, winH, profile);
  const baseScale = hudScale(winW, winH);
  if (profile.lockedShopBounds) {
    const l = profile.lockedShopBounds;
    const frameCenterX = (l.firstSlotCenterNormX + slot * l.slotStrideNormX) * winW + profile.shopOffsetX * baseScale;
    const frameWidth = l.cardWidthNorm * winW * profile.shopWidthScale;
    const cardBottomY = l.cardBottomNormY * winH + profile.shopOffsetY * baseScale;
    const cardTopY = l.cardTopNormY * winH + profile.shopOffsetY * baseScale;
    const frameHeight = Math.max(40.0, cardBottomY - cardTopY);
    return { slotIndex: slot, frameCenterX, frameCenterY: cardBottomY - frameHeight * 0.5, frameWidth, frameHeight, badgeX: frameCenterX, badgeY: cardTopY + 2.0 * baseScale, uiScale: baseScale * profile.uiScale };
  }
  const scale = baseScale * profile.uiScale * (1.0 - profile.safeZoneInsetRatio);
  const frameCenterX = winW * 0.5 + SHOP_SLOT_OFFSETS_1080[slot] * scale * profile.shopWidthScale + profile.shopOffsetX * baseScale;
  const frameWidth = 192.0 * scale * profile.shopWidthScale;
  const frameHeight = 148.0 * scale;
  let cardBottomY = winH - 8.0 * scale + profile.shopOffsetY * baseScale;
  if (normYTop !== null && normYTop >= 0.76 && normYTop <= 0.992) {
    cardBottomY = Math.min(winH - 2.0, Math.max(winH * 0.82, normYTop * winH + 26.0 * scale + profile.shopOffsetY * baseScale));
  }
  return { slotIndex: slot, frameCenterX, frameCenterY: cardBottomY - frameHeight * 0.5, frameWidth, frameHeight, badgeX: frameCenterX, badgeY: cardBottomY - frameHeight + 2.0 * scale, uiScale: scale };
}

export function augmentSlotIndex(normX, winW, winH) {
  const scale = hudScale(winW, winH);
  const obsX = normX * winW;
  let bestSlot = 1;
  let bestDist = Infinity;
  AUGMENT_SLOT_OFFSETS_1080.forEach((offset, i) => {
    const d = Math.abs(obsX - (winW * 0.5 + offset * scale));
    if (d < bestDist) { bestDist = d; bestSlot = i; }
  });
  return bestSlot;
}

export function augmentCardBox({ normX, winW, winH, profile = defaultCalibrationProfile() }) {
  const baseScale = hudScale(winW, winH);
  const scale = baseScale * profile.uiScale;
  const slot = augmentSlotIndex(normX, winW, winH);
  const refCenterX = winW * 0.5 + AUGMENT_SLOT_OFFSETS_1080[slot] * scale;
  const obsCenterX = normX * winW;
  const blendedX = Math.abs(obsCenterX - refCenterX) <= 60.0 * scale ? 0.65 * refCenterX + 0.35 * obsCenterX : refCenterX;
  const frameCenterX = blendedX + profile.augmentOffsetX * baseScale;
  const frameWidth = 336.0 * scale;
  const frameHeight = 510.0 * scale;
  const frameCenterY = winH * 0.5 + 3.0 * scale + profile.augmentOffsetY * baseScale;
  const badgeY = Math.max(28.0 * scale, (frameCenterY - frameHeight * 0.5) - 26.0 * scale);
  return { slotIndex: slot, frameCenterX, frameCenterY, frameWidth, frameHeight, badgeX: frameCenterX, badgeY, uiScale: scale };
}
