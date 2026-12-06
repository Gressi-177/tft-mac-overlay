import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { REPO_ROOT } from './db.mjs';

export const RELEASE_VERSION = '2.0.0';
const ZIP_NAME = `TFTOverlay-macOS-arm64-v${RELEASE_VERSION}.zip`;

export function resolveReleaseZipPath() {
  if (process.env.RELEASE_ZIP_PATH && fs.existsSync(process.env.RELEASE_ZIP_PATH)) {
    return process.env.RELEASE_ZIP_PATH;
  }
  const distDir = path.join(REPO_ROOT, 'dist');
  const appPath = path.join(distDir, 'TFTOverlay.app');
  const zipPath = path.join(distDir, ZIP_NAME);

  if (fs.existsSync(appPath)) {
    const appStat = fs.statSync(path.join(appPath, 'Contents', 'MacOS', 'TFTOverlayApp'));
    const needsRebuild = !fs.existsSync(zipPath) || fs.statSync(zipPath).mtimeMs < appStat.mtimeMs;
    if (needsRebuild) {
      fs.mkdirSync(distDir, { recursive: true });
      if (fs.existsSync(zipPath)) fs.unlinkSync(zipPath);
      execFileSync('/usr/bin/ditto', ['-c', '-k', '--sequesterRsrc', '--keepParent', appPath, zipPath]);
    }
    return zipPath;
  }

  if (fs.existsSync(zipPath)) return zipPath;
  return null;
}

let cachedMeta = null;

export function getLatestReleaseMetadata(db) {
  const zipPath = resolveReleaseZipPath();
  let sizeBytes = 0;
  let sha256 = '';
  let available = false;

  if (zipPath && fs.existsSync(zipPath)) {
    const stat = fs.statSync(zipPath);
    if (!cachedMeta || cachedMeta.mtimeMs !== stat.mtimeMs || cachedMeta.path !== zipPath) {
      const buf = fs.readFileSync(zipPath);
      cachedMeta = {
        path: zipPath,
        mtimeMs: stat.mtimeMs,
        sizeBytes: stat.size,
        sha256: crypto.createHash('sha256').update(buf).digest('hex')
      };
    }
    sizeBytes = cachedMeta.sizeBytes;
    sha256 = cachedMeta.sha256;
    available = true;
  }

  const countRow = db.prepare('SELECT COUNT(*) AS cnt FROM download_events').get();
  return {
    version: RELEASE_VERSION,
    tftSet: 'Set 19 (Prismatic Tour)',
    macosMinVersion: '14.0 Sonoma+',
    arch: 'Apple Silicon (M1 / M2 / M3 / M4)',
    fileName: ZIP_NAME,
    available,
    sizeBytes,
    sizeMB: sizeBytes > 0 ? Number((sizeBytes / (1024 * 1024)).toFixed(2)) : 0,
    sha256,
    downloadCount: (countRow?.cnt || 0),
    downloadUrl: '/api/releases/download'
  };
}
