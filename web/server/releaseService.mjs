import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { REPO_ROOT } from './db.mjs';

export const RELEASE_VERSION = '5.5.0';
const MAC_ZIP_NAME = `TFTOverlay-macOS-arm64-v${RELEASE_VERSION}.zip`;
const WIN_INSTALLER_NAME = `TFTOverlay-Windows-x64-v${RELEASE_VERSION}-setup.exe`;

export const FALLBACK_RELEASE_URL =
  process.env.RELEASE_DOWNLOAD_URL ||
  `https://github.com/Gressi-177/tft-mac-overlay/releases/download/v${RELEASE_VERSION}/${MAC_ZIP_NAME}`;

export const FALLBACK_WIN_RELEASE_URL =
  process.env.RELEASE_WIN_DOWNLOAD_URL ||
  `https://github.com/Gressi-177/tft-mac-overlay/releases/download/v${RELEASE_VERSION}/${WIN_INSTALLER_NAME}`;

const FALLBACK_SIZE_BYTES = 2516728;
const FALLBACK_SHA256 = '1278bbd4b277fc11c19e28275a5a74b11e2ad47c20d797795254b45da41e17b9';
const FALLBACK_WIN_SIZE_BYTES = 18874368;
const FALLBACK_WIN_SHA256 = null;

export function detectRequestedPlatform(platformParam, userAgent = '') {
  const explicit = String(platformParam || '').trim().toLowerCase();
  if (explicit.startsWith('win')) return 'windows';
  if (explicit.startsWith('mac') || explicit.startsWith('darwin')) return 'macos';
  return /Windows NT|Win64|WOW64/i.test(String(userAgent || '')) ? 'windows' : 'macos';
}

export function resolveReleaseZipPath() {
  if (process.env.RELEASE_ZIP_PATH) {
    return fs.existsSync(process.env.RELEASE_ZIP_PATH) ? process.env.RELEASE_ZIP_PATH : null;
  }
  const distDir = path.join(REPO_ROOT, 'dist');
  const appPath = path.join(distDir, 'TFTOverlay.app');
  const zipPath = path.join(distDir, MAC_ZIP_NAME);

  if (process.platform === 'darwin' && fs.existsSync('/usr/bin/ditto') && fs.existsSync(appPath)) {
    const appStat = fs.statSync(path.join(appPath, 'Contents', 'MacOS', 'TFTOverlayApp'));
    const needsRebuild = !fs.existsSync(zipPath) || fs.statSync(zipPath).mtimeMs < appStat.mtimeMs;
    if (needsRebuild) {
      fs.mkdirSync(distDir, { recursive: true });
      if (fs.existsSync(zipPath)) fs.unlinkSync(zipPath);
      execFileSync('/usr/bin/ditto', ['-c', '-k', '--sequesterRsrc', '--keepParent', appPath, zipPath]);
    }
    return zipPath;
  }

  return fs.existsSync(zipPath) ? zipPath : null;
}

export function resolveWindowsInstallerPath() {
  if (process.env.RELEASE_WIN_PATH) {
    return fs.existsSync(process.env.RELEASE_WIN_PATH) ? process.env.RELEASE_WIN_PATH : null;
  }
  const distDir = path.join(REPO_ROOT, 'dist');
  const candidates = [
    path.join(distDir, WIN_INSTALLER_NAME),
    path.join(distDir, `TFTOverlay-Windows-x64-v${RELEASE_VERSION}.zip`)
  ];
  return candidates.find((p) => fs.existsSync(p)) || null;
}

export function resolveReleaseArtifact(platform = 'macos') {
  const cleanPlatform = detectRequestedPlatform(platform);
  if (cleanPlatform === 'windows') {
    const localPath = resolveWindowsInstallerPath();
    const fileName = localPath ? path.basename(localPath) : WIN_INSTALLER_NAME;
    const isZip = fileName.toLowerCase().endsWith('.zip');
    return {
      platform: 'windows',
      platformId: 'windows-x64',
      arch: 'Windows 10/11 (x64)',
      minOsVersion: 'Windows 10/11 (64-bit)',
      localPath,
      fileName,
      contentType: isZip ? 'application/zip' : 'application/octet-stream',
      fallbackUrl: FALLBACK_WIN_RELEASE_URL,
      fallbackSizeBytes: FALLBACK_WIN_SIZE_BYTES,
      fallbackSha256: FALLBACK_WIN_SHA256
    };
  }
  return {
    platform: 'macos',
    platformId: 'macos-arm64',
    arch: 'Apple Silicon (M1 / M2 / M3 / M4)',
    minOsVersion: '14.0 Sonoma+',
    localPath: resolveReleaseZipPath(),
    fileName: MAC_ZIP_NAME,
    contentType: 'application/zip',
    fallbackUrl: FALLBACK_RELEASE_URL,
    fallbackSizeBytes: FALLBACK_SIZE_BYTES,
    fallbackSha256: FALLBACK_SHA256
  };
}

const cachedMetaByPlatform = new Map();

function buildPlatformReleaseInfo(platform, countsByPlatformId) {
  const art = resolveReleaseArtifact(platform);
  let sizeBytes = art.fallbackSizeBytes;
  let sha256 = art.fallbackSha256;
  let hostedExternally = true;

  if (art.localPath && fs.existsSync(art.localPath)) {
    const stat = fs.statSync(art.localPath);
    const cached = cachedMetaByPlatform.get(platform);
    if (!cached || cached.mtimeMs !== stat.mtimeMs || cached.path !== art.localPath) {
      const buf = fs.readFileSync(art.localPath);
      cachedMetaByPlatform.set(platform, {
        path: art.localPath,
        mtimeMs: stat.mtimeMs,
        sizeBytes: stat.size,
        sha256: crypto.createHash('sha256').update(buf).digest('hex')
      });
    }
    const meta = cachedMetaByPlatform.get(platform);
    sizeBytes = meta.sizeBytes;
    sha256 = meta.sha256;
    hostedExternally = false;
  }

  return {
    platform: art.platform,
    platformId: art.platformId,
    version: RELEASE_VERSION,
    tftSet: 'Set 19 (Prismatic Tour)',
    minOsVersion: art.minOsVersion,
    arch: art.arch,
    fileName: art.fileName,
    available: true,
    sizeBytes,
    sizeMB: sizeBytes > 0 ? Number((sizeBytes / (1024 * 1024)).toFixed(2)) : 0,
    sha256,
    downloadCount: countsByPlatformId.get(art.platformId) || 0,
    downloadUrl: `/api/releases/download?platform=${art.platform}`,
    externalRedirectUrl: hostedExternally ? art.fallbackUrl : null
  };
}

export function getLatestReleaseMetadata(db, { platform = 'macos' } = {}) {
  const selected = detectRequestedPlatform(platform);
  const rows = db.prepare('SELECT platform, COUNT(*) AS cnt FROM download_events GROUP BY platform').all();
  const countsByPlatformId = new Map(rows.map((r) => [r.platform, r.cnt]));
  const totalCount = rows.reduce((acc, r) => acc + (r.cnt || 0), 0);

  const macos = buildPlatformReleaseInfo('macos', countsByPlatformId);
  const windows = buildPlatformReleaseInfo('windows', countsByPlatformId);
  const active = selected === 'windows' ? windows : macos;

  return {
    ...active,
    selectedPlatform: selected,
    macosMinVersion: macos.minOsVersion,
    windowsMinVersion: windows.minOsVersion,
    downloadCount: totalCount,
    platforms: { macos, windows }
  };
}
