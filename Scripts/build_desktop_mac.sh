#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

echo "[1/5] Preparing shared ESM domain & seed assets..."
node desktop/scripts/prepare-assets.mjs

echo "[2/5] Verifying RapidOCR ONNX models (SHA-256)..."
node Scripts/fetch_ocr_models.mjs

echo "[3/5] Running Rust unit tests..."
cargo test --manifest-path desktop/src-tauri/Cargo.toml

echo "[4/5] Building macOS Tauri v2 bundle..."
(cd "$REPO_ROOT/desktop" && npx --yes @tauri-apps/cli@2 build --bundles app)

APP_BUNDLE="$(find desktop/src-tauri/target -path '*/bundle/macos/*.app' -maxdepth 5 | head -n 1)"
if [[ -z "${APP_BUNDLE}" ]]; then
  echo "ERROR: Built .app bundle not found" >&2
  exit 1
fi

PLIST="${APP_BUNDLE}/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :NSScreenCaptureUsageDescription string 'TFTOverlay captures the local TFT window at 1 FPS for HUD OCR.'" "$PLIST" 2>/dev/null || true

SIGN_ID="${APPLE_SIGN_IDENTITY:--}"
codesign --force --deep --sign "$SIGN_ID" "$APP_BUNDLE"

echo "[5/5] Packaging dist/TFTOverlay-macOS-arm64-v5.5.0.zip..."
mkdir -p "$REPO_ROOT/dist"
OUT_ZIP="$REPO_ROOT/dist/TFTOverlay-macOS-arm64-v5.5.0.zip"
rm -f "$OUT_ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$OUT_ZIP"

SHA256="$(shasum -a 256 "$OUT_ZIP" | awk '{print $1}')"
echo "RELEASE_ZIP_PATH=${OUT_ZIP}"
echo "RELEASE_ZIP_SHA256=${SHA256}"
