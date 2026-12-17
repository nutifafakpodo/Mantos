#!/bin/bash
# Builds Mantos.app in ./build
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP=build/Mantos.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Mantos "$APP/Contents/MacOS/Mantos"

# Icon
TMP=$(mktemp -d); ICONSET="$TMP/Mantos.iconset"; mkdir "$ICONSET"
swift scripts/make_icon.swift "$TMP/icon.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Mantos.icns"
rm -rf "$TMP"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Mantos</string>
  <key>CFBundleDisplayName</key><string>Mantos</string>
  <key>CFBundleIdentifier</key><string>app.mantos.Mantos</string>
  <key>CFBundleExecutable</key><string>Mantos</string>
  <key>CFBundleIconFile</key><string>Mantos</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.2</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSDesktopFolderUsageDescription</key><string>Mantos looks for large files on your Desktop so you can review them.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>Mantos looks for large files in Documents so you can review them.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>Mantos looks for old installers (.dmg, .pkg) in your Downloads folder.</string>
</dict></plist>
PLIST
# Sign with a stable local identity when this Mac has one, so macOS keeps
# privacy permissions (like Full Disk Access) across rebuilds. Otherwise ad-hoc.
IDENTITY="Mantos Local Signing"
# MANTOS_ADHOC=1 forces ad-hoc signing (used for release DMGs).
if [ "${MANTOS_ADHOC:-0}" != "1" ] && security find-identity -v -p codesigning | grep -q "\"$IDENTITY\""; then
  codesign --force --deep --sign "$IDENTITY" "$APP"
else
  codesign --force --deep --sign - "$APP"
fi
echo "Built $APP"
