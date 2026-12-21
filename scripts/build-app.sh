#!/bin/sh
# Builds a release "build/Spelldown Helper.app", ad-hoc signed.
set -eu
cd "$(dirname "$0")/.."

swift build -c release --product SpelldownHelper
BIN="$(swift build -c release --show-bin-path)/SpelldownHelper"

APP="build/Spelldown Helper.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SpelldownHelper"
cp Resources/words.tsv Resources/OpenSans.ttf Resources/OpenSans-OFL.txt "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>SpelldownHelper</string>
    <key>CFBundleIdentifier</key><string>local.spelldown.helper</string>
    <key>CFBundleName</key><string>Spelldown Helper</string>
    <key>CFBundleDisplayName</key><string>Spelldown Helper</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSCameraUsageDescription</key><string>The camera reads the Spelldown boards on your phone screen. Pictures stay on this Mac.</string>
    <key>NSCameraUseContinuityCameraDeviceType</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built $APP"
