import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const DESKTOP_DIR = path.resolve(SCRIPT_DIR, '..');
const REPO_ROOT = path.resolve(DESKTOP_DIR, '..');

const DOMAIN_SRC = path.join(REPO_ROOT, 'shared', 'tft-domain');
const DOMAIN_DEST = path.join(DESKTOP_DIR, 'ui', 'vendor', 'tft-domain');
const SEEDS_SRC = path.join(REPO_ROOT, 'Sources', 'TFTDomain', 'Resources');
const SEEDS_DEST = path.join(DESKTOP_DIR, 'src-tauri', 'resources', 'seeds');
const ICONS_DEST = path.join(DESKTOP_DIR, 'src-tauri', 'icons');

const SEED_FILES = [
  'seed_snapshot.json',
  'curated_playbooks.json',
  'set19_extras.json',
  'tftacademy_seed.json'
];

function buildCrcTable() {
  const table = new Uint32Array(256);
  for (let i = 0; i < 256; i += 1) {
    let c = i;
    for (let k = 0; k < 8; k += 1) {
      c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    }
    table[i] = c >>> 0;
  }
  return table;
}

const CRC_TABLE = buildCrcTable();

function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i += 1) {
    c = CRC_TABLE[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
  }
  return (c ^ 0xffffffff) >>> 0;
}

function pngChunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length, 0);
  const typeBuf = Buffer.from(type, 'ascii');
  const crcBuf = Buffer.alloc(4);
  crcBuf.writeUInt32BE(crc32(Buffer.concat([typeBuf, data])), 0);
  return Buffer.concat([len, typeBuf, data, crcBuf]);
}

function renderHexOverlayRgba(size) {
  const stride = 1 + size * 4;
  const raw = Buffer.alloc(stride * size);
  const cx = (size - 1) / 2;
  const cy = (size - 1) / 2;
  const outer = size * 0.44;
  const inner = size * 0.30;

  for (let y = 0; y < size; y += 1) {
    const rowOff = y * stride;
    raw[rowOff] = 0;
    for (let x = 0; x < size; x += 1) {
      const dx = Math.abs(x - cx);
      const dy = Math.abs(y - cy);
      const hexDist = Math.max(dx * 0.8660254 + dy * 0.5, dy);
      const isBorder = hexDist <= outer && hexDist >= inner;
      const isCore = hexDist < size * 0.14;
      const px = rowOff + 1 + x * 4;
      if (isBorder || isCore) {
        raw[px] = 240;
        raw[px + 1] = 178;
        raw[px + 2] = 50;
        raw[px + 3] = 255;
      } else {
        raw[px] = 11;
        raw[px + 1] = 14;
        raw[px + 2] = 20;
        raw[px + 3] = 255;
      }
    }
  }
  return raw;
}

function encodePngRgba(size) {
  const sig = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(size, 0);
  ihdr.writeUInt32BE(size, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 6; // RGBA
  const compressed = zlib.deflateSync(renderHexOverlayRgba(size));
  return Buffer.concat([
    sig,
    pngChunk('IHDR', ihdr),
    pngChunk('IDAT', compressed),
    pngChunk('IEND', Buffer.alloc(0))
  ]);
}

function encodeIcoFromPng(png32, size = 32) {
  const header = Buffer.alloc(6);
  header.writeUInt16LE(0, 0);
  header.writeUInt16LE(1, 2);
  header.writeUInt16LE(1, 4);

  const entry = Buffer.alloc(16);
  entry[0] = size >= 256 ? 0 : size;
  entry[1] = size >= 256 ? 0 : size;
  entry[2] = 0;
  entry[3] = 0;
  entry.writeUInt16LE(1, 4);
  entry.writeUInt16LE(32, 6);
  entry.writeUInt32LE(png32.length, 8);
  entry.writeUInt32LE(22, 12);
  return Buffer.concat([header, entry, png32]);
}

function copyDomainModules() {
  fs.mkdirSync(DOMAIN_DEST, { recursive: true });
  const files = fs.readdirSync(DOMAIN_SRC).filter((name) => name.endsWith('.mjs'));
  for (const file of files) {
    fs.copyFileSync(path.join(DOMAIN_SRC, file), path.join(DOMAIN_DEST, file));
  }
  return files.length;
}

function copySeedResources() {
  fs.mkdirSync(SEEDS_DEST, { recursive: true });
  let count = 0;
  for (const file of SEED_FILES) {
    const src = path.join(SEEDS_SRC, file);
    if (!fs.existsSync(src)) {
      throw new Error(`Missing required seed file: ${src}`);
    }
    fs.copyFileSync(src, path.join(SEEDS_DEST, file));
    count += 1;
  }
  return count;
}

function ensureIcons() {
  fs.mkdirSync(ICONS_DEST, { recursive: true });
  const png32 = encodePngRgba(32);
  const png128 = encodePngRgba(128);
  fs.writeFileSync(path.join(ICONS_DEST, '32x32.png'), png32);
  fs.writeFileSync(path.join(ICONS_DEST, '128x128.png'), png128);
  fs.writeFileSync(path.join(ICONS_DEST, 'icon.png'), png128);
  fs.writeFileSync(path.join(ICONS_DEST, 'icon.ico'), encodeIcoFromPng(png32, 32));
}

const domainCount = copyDomainModules();
const seedCount = copySeedResources();
ensureIcons();
console.log(JSON.stringify({ ok: true, domainModules: domainCount, seedFiles: seedCount, iconsDir: ICONS_DEST }));
