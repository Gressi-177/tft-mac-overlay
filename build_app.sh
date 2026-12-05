#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

echo "==> Compiling TFTOverlay v2 (Release ARM64)..."
swift build -c release

pkill -f "TFTOverlay.app/Contents/MacOS/TFTOverlayApp" 2>/dev/null || true

APP_DIR="dist/TFTOverlay.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

cp ".build/release/TFTOverlayApp" "$APP_DIR/Contents/MacOS/TFTOverlayApp"
cp "Sources/TFTDomain/Resources/seed_snapshot.json" "$APP_DIR/Contents/Resources/seed_snapshot.json"

cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>vi</string>
  <key>CFBundleDisplayName</key>
  <string>TFT Overlay &amp; Meta Hub</string>
  <key>CFBundleExecutable</key>
  <string>TFTOverlayApp</string>
  <key>CFBundleIdentifier</key>
  <string>local.antigravity.tftoverlay.set19</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>TFT Overlay &amp; Meta Hub</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>2.0.0</string>
  <key>CFBundleVersion</key>
  <string>2</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSScreenCaptureUsageDescription</key>
  <string>TFT Overlay cần quyền Đọc Màn Hình để tự động nhận diện Vòng đấu, Máu, Cấp độ, Cửa hàng và Lõi Nâng Cấp trong ĐTCL.</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_DIR"
echo "==> Packaged v2 successfully at: $(pwd)/$APP_DIR"
