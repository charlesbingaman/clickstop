#!/bin/bash
# Builds dist/Detent.app, or the app at the path given. Needs Xcode or Apple's free Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product Detent
app=${1:-dist/Detent.app}
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
rsync -a --delete Resources/ "$app/Contents/Resources/"
cp "$(swift build -c release --show-bin-path)/Detent" "$app/Contents/MacOS/Detent"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Detent</string>
    <!-- The layered icon for macOS 26 and later, and the plain one for older versions. -->
    <key>CFBundleIconName</key><string>Detent</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>ATSApplicationFontsPath</key><string>Fonts</string>
    <!-- Kept from the first name, so that saved settings carry over. -->
    <key>CFBundleIdentifier</key><string>app.opentether.OpenTether</string>
    <key>CFBundleName</key><string>Detent</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
cp -R Lightroom/Detent.lrplugin "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built $app"
