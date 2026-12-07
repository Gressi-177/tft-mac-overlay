import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(SCRIPT_DIR, '..');
const MODELS_DIR = path.join(REPO_ROOT, 'desktop', 'src-tauri', 'resources', 'models');

const ARTIFACTS = [
  {
    file: 'ch_PP-OCRv4_det_infer.onnx',
    url: 'https://huggingface.co/SWHL/RapidOCR/resolve/main/PP-OCRv4/ch_PP-OCRv4_det_infer.onnx',
    sha256: 'd2a7720d45a54257208b1e13e36a8479894cb74155a5efe29462512d42f49da9'
  },
  {
    file: 'latin_PP-OCRv3_rec_infer.onnx',
    url: 'https://huggingface.co/Monkt/paddleocr-onnx/resolve/main/languages/latin/rec.onnx',
    sha256: '614ffc2d6d3902d360fad7f1b0dd455ee45e877069d14c4e51a99dc4ef144409'
  },
  {
    file: 'latin_dict.txt',
    url: 'https://huggingface.co/Monkt/paddleocr-onnx/resolve/main/languages/latin/dict.txt',
    sha256: '3c0a8a79b612653c25f765271714f71281e4e955962c153e272b7b8c1d2b13ff'
  }
];

function sha256File(filePath) {
  const hash = crypto.createHash('sha256');
  hash.update(fs.readFileSync(filePath));
  return hash.digest('hex');
}

async function ensureArtifact(item) {
  const target = path.join(MODELS_DIR, item.file);
  if (fs.existsSync(target) && sha256File(target) === item.sha256) {
    return { file: item.file, status: 'cached', sha256: item.sha256, bytes: fs.statSync(target).size };
  }

  const resp = await fetch(item.url, { redirect: 'follow', signal: AbortSignal.timeout(60_000) });
  if (!resp.ok) {
    throw new Error(`HTTP ${resp.status} fetching ${item.url}`);
  }
  const buf = Buffer.from(await resp.arrayBuffer());
  const actualHash = crypto.createHash('sha256').update(buf).digest('hex');
  if (actualHash !== item.sha256) {
    throw new Error(`SHA-256 mismatch for ${item.file}: expected ${item.sha256}, got ${actualHash}`);
  }

  const tmp = `${target}.tmp`;
  fs.writeFileSync(tmp, buf);
  fs.renameSync(tmp, target);
  return { file: item.file, status: 'downloaded', sha256: actualHash, bytes: buf.length };
}

async function main() {
  fs.mkdirSync(MODELS_DIR, { recursive: true });
  const results = [];
  for (const item of ARTIFACTS) {
    results.push(await ensureArtifact(item));
  }
  console.log(JSON.stringify({ ok: true, modelsDir: MODELS_DIR, artifacts: results }));
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
