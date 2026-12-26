#!/bin/bash
set -e

cd "$(dirname "${BASH_SOURCE[0]}")"

swift build -c release

APP="$PWD/dist/Herbarium.app"

mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"

BIN="$(swift build -c release --show-bin-path)"
cp "$BIN/Herbarium" "$APP/Contents/MacOS/Herbarium"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
"http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Herbarium</string>
    <key>CFBundleIdentifier</key>
    <string>com.akta.herbarium</string>
    <key>CFBundleName</key>
    <string>Herbarium</string>
    <key>CFBundleDisplayName</key>
    <string>Herbarium</string>
    <key>CFBundleIconFile</key>
    <string>Herbarium.icns</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

cp Assets/Herbarium.icns "$APP/Contents/Resources/"
cp Assets/Herbarium.svg "$APP/Contents/Resources/"
codesign --force --sign - "$APP"

echo "Built $APP"
open "$APP"
