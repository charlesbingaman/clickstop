#!/bin/bash
# Builds dist/OpenTether.app, or the app at the path given. Needs Xcode or Apple's free Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product OpenTether
app=${1:-dist/OpenTether.app}
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/OpenTether" "$app/Contents/MacOS/OpenTether"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>OpenTether</string>
    <key>CFBundleIdentifier</key><string>app.opentether.OpenTether</string>
    <key>CFBundleName</key><string>OpenTether</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
rm -rf "$app/Contents/Resources/OpenTether.lrplugin"
cp -R Lightroom/OpenTether.lrplugin "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built $app"
