#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

echo "==> Compiling TFTOverlay v5.4.0 (Release ARM64)..."
swift build -c release

APP_DIR="dist/TFTOverlay.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

cp ".build/release/TFTOverlayApp" "$APP_DIR/Contents/MacOS/TFTOverlayApp"
cp "Sources/TFTDomain/Resources/seed_snapshot.json" "$APP_DIR/Contents/Resources/seed_snapshot.json"
cp "Sources/TFTDomain/Resources/set19_extras.json" "$APP_DIR/Contents/Resources/set19_extras.json"
cp "Sources/TFTDomain/Resources/curated_playbooks.json" "$APP_DIR/Contents/Resources/curated_playbooks.json"
cp "Sources/TFTDomain/Resources/tftacademy_seed.json" "$APP_DIR/Contents/Resources/tftacademy_seed.json"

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
  <string>5.4.0</string>
  <key>CFBundleVersion</key>
  <string>13</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key>
      <string>local.antigravity.tftoverlay.deeplink</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>tftoverlay</string>
      </array>
    </dict>
  </array>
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
echo "==> Packaged v5.4.0 successfully at: $(pwd)/$APP_DIR"
