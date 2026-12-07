const UTF8_ENCODER = new TextEncoder();

export const COMPONENT_NAME_MAP = [
  { api: 'DA_Component_BFSword', nameVI: 'Kiếm B.F.', shortLabel: 'Kiếm' },
  { api: 'DA_Component_RecurveBow', nameVI: 'Cung Gỗ', shortLabel: 'Cung' },
  { api: 'DA_Component_NeedlesslyLargeRod', nameVI: 'Gậy Quá Khổ', shortLabel: 'Gậy' },
  { api: 'DA_Component_TearOfTheGoddess', nameVI: 'Nước Mắt Nữ Thần', shortLabel: 'Nước Mắt' },
  { api: 'DA_Component_ChainVest', nameVI: 'Giáp Lưới', shortLabel: 'Giáp' },
  { api: 'DA_Component_NegatronCloak', nameVI: 'Áo Choàng Bạc', shortLabel: 'Áo Choàng' },
  { api: 'DA_Component_GiantsBelt', nameVI: 'Đai Khổng Lồ', shortLabel: 'Đai' },
  { api: 'DA_Component_SparringGloves', nameVI: 'Găng Đấu Tập', shortLabel: 'Găng' },
  { api: 'DA_Component_Spatula', nameVI: 'Xẻng Vàng', shortLabel: 'Xẻng' },
  { api: 'DA_Component_FryingPan', nameVI: 'Chảo Vàng', shortLabel: 'Chảo' }
];

export const EARLY_SLAM_NORMS = new Set([
  'giap mau warmog',
  'thu tuong thach giap',
  'ao choang lua',
  'ngon giao shojin',
  'bua do',
  'vo cuc kiem',
  'mong vuot sterak',
  'quyen nang khong lo',
  'no set',
  'giap tam linh',
  'loi the ho ve',
  'dao dien statikk',
  'bua xanh',
  'gang bao thach',
  'kiem sung hextech',
  'cung xanh',
  'cuong dao guinsoo',
  'vuong mien hoang gia'
]);

/** Folds Vietnamese diacritics and punctuation to space-separated lowercase ASCII. */
export function normalizeText(input) {
  return String(input ?? '')
    .replaceAll('đ', 'd')
    .replaceAll('Đ', 'd')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^a-zA-Z0-9]+/g, ' ')
    .trim()
    .toLowerCase();
}

export function toUtf8Bytes(str) {
  return UTF8_ENCODER.encode(str);
}

export function trigrams(bytes) {
  if (!bytes || bytes.length < 3) return [];
  const out = new Array(bytes.length - 2);
  for (let i = 0; i <= bytes.length - 3; i += 1) {
    out[i] = ((bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2]) >>> 0;
  }
  return out;
}

/** Early-exit Levenshtein distance over UTF-8 byte arrays; returns null when > maxDistance. */
export function boundedUtf8Distance(a, b, maxDistance) {
  const n = a.length;
  const m = b.length;
  if (n === 0) return m <= maxDistance ? m : null;
  if (m === 0) return n <= maxDistance ? n : null;
  if (Math.abs(n - m) > maxDistance) return null;

  let prev = new Int32Array(m + 1);
  let curr = new Int32Array(m + 1);
  for (let j = 0; j <= m; j += 1) prev[j] = j;

  for (let i = 1; i <= n; i += 1) {
    curr[0] = i;
    let rowMin = i;
    const ai = a[i - 1];
    for (let j = 1; j <= m; j += 1) {
      const cost = ai === b[j - 1] ? 0 : 1;
      const val = Math.min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost);
      curr[j] = val;
      if (val < rowMin) rowMin = val;
    }
    if (rowMin > maxDistance) return null;
    const tmp = prev;
    prev = curr;
    curr = tmp;
  }
  return prev[m] <= maxDistance ? prev[m] : null;
}

export function isUnlockableUnit(unit) {
  return Boolean(unit?.unlockVI && String(unit.unlockVI).trim().length > 0);
}
