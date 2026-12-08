import { COMPONENT_NAME_MAP, normalizeText } from './vendor/tft-domain/index.mjs';

export function escapeHtml(str) {
  return String(str ?? '').replace(/[&<>"']/g, (m) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[m]);
}

export function costColor(cost) {
  return ({ 1: '#94a3b8', 2: '#34d399', 3: '#38bdf8', 4: '#c084fc', 5: '#f0b232', 6: '#fb7185', 7: '#fb7185' })[Number(cost)] || '#94a3b8';
}

export function cdnUnitUrl(apiName) {
  return `https://cdn.metatft.com/file/metatft/champions/${String(apiName || '').toLowerCase()}.png`;
}

export function cdnUnitSplashUrl(apiName) {
  const low = String(apiName || '').toLowerCase();
  return `https://cdn.metatft.com/cdn-cgi/image/width=480,quality=80/https://cdn.metatft.com/file/metatft/championsplashes/${low}.png`;
}

export function cdnItemUrl(apiName) {
  return `https://cdn.metatft.com/file/metatft/items/${String(apiName || '').toLowerCase()}.png`;
}

export function cdnTraitUrl(apiName) {
  return `https://cdn.metatft.com/file/metatft/traits/${String(apiName || '').toLowerCase()}.png`;
}

export function resolveItemRecord(metaIndex, itemNameVI) {
  if (!itemNameVI) return null;
  const direct = metaIndex?.itemByNameVI?.get(itemNameVI);
  if (direct) return direct;
  const q = normalizeText(itemNameVI);
  if (q.length < 3) return null;
  const items = metaIndex?.snapshot?.items || [];
  return items.find((it) => normalizeText(it.nameVI).includes(q) && !String(it.apiName).toLowerCase().includes('radiant')) || null;
}

export function resolveItemApi(metaIndex, itemNameVI) {
  if (!itemNameVI) return null;
  const compHit = COMPONENT_NAME_MAP.find((c) => c.nameVI === itemNameVI || c.shortLabel === itemNameVI || c.api === itemNameVI);
  if (compHit) return compHit.api;
  const byMap = metaIndex?.itemApiByNameVI?.get(itemNameVI);
  if (byMap) return byMap;
  return resolveItemRecord(metaIndex, itemNameVI)?.apiName || null;
}

export function renderItemImg(metaIndex, itemNameVI, size = 14) {
  const api = resolveItemApi(metaIndex, itemNameVI);
  const label = escapeHtml(itemNameVI || '');
  const short = escapeHtml(String(itemNameVI || '?').slice(0, 2).toUpperCase());
  const imgTag = api
    ? `<img src="${cdnItemUrl(api)}" alt="${label}" loading="lazy" onerror="this.style.display='none'" />`
    : '';
  return `<span class="item-ico" style="width:${size}px;height:${size}px;" title="${label}"><span class="ico-fb">${short}</span>${imgTag}</span>`;
}

export function renderUnitTile({
  unit,
  apiName,
  metaIndex,
  itemsVI = [],
  isInShop = false,
  isOwned = false,
  star = 1,
  size = 36,
  showName = true,
  dataAttr = ''
}) {
  const api = unit?.apiName || apiName || '';
  const name = unit?.nameVI || api.replace(/^DA_(\d+_)?/i, '').replace(/19$/, '');
  const cost = Number(unit?.cost || 1);
  const border = isInShop ? '#facc15' : costColor(cost);
  const initials = escapeHtml(name.slice(0, 2).toUpperCase());
  const starHtml = star >= 3 ? '<span class="star-tag s3">★★★</span>' : (star === 2 ? '<span class="star-tag">★★</span>' : '');
  const shopHtml = isInShop ? '<span class="shop-hit-tag">MUA!</span>' : '';
  const ownedHtml = isOwned ? '<span class="owned-tag">✓</span>' : '';
  const itemsHtml = itemsVI.length
    ? `<div class="unit-items-row">${itemsVI.slice(0, 3).map((it) => renderItemImg(metaIndex, it, 12)).join('')}</div>`
    : '';
  const nameHtml = showName ? `<span class="unit-label">${escapeHtml(name)}</span>` : '';

  return `<div class="unit-tile ${isInShop ? 'in-shop' : ''} ${isOwned ? 'is-owned' : ''}" ${dataAttr} title="${escapeHtml(name)} (${cost}v)">
    <div class="unit-avatar-wrap" style="width:${size}px;height:${size}px;border-color:${border};">
      <span class="avatar-fb" style="color:${costColor(cost)};">${initials}</span>
      ${api ? `<img src="${cdnUnitUrl(api)}" alt="${escapeHtml(name)}" loading="lazy" onerror="this.style.display='none'" />` : ''}
      ${shopHtml}${ownedHtml}${starHtml}
    </div>
    ${itemsHtml}
    ${nameHtml}
  </div>`;
}

export function renderTraitChip(badge) {
  const tr = badge?.trait;
  if (!tr) return '';
  const style = badge.tierStyle || 'bronze';
  return `<span class="trait-chip tr-${escapeHtml(style)}" title="${escapeHtml(tr.nameVI)} (${badge.count})">
    <img src="${cdnTraitUrl(tr.apiName)}" alt="" loading="lazy" onerror="this.style.display='none'" />
    <span>${escapeHtml(tr.nameVI)} <b>${Number(badge.count || 0)}</b></span>
  </span>`;
}
