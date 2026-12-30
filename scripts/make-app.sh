#!/bin/bash
# Builds dist/Clickstop.app, or the app at the path given. Needs Xcode or Apple's free Command Line Tools.
# With --store it builds dist/store/Clickstop.app for the Mac App Store: in Apple's sandbox, and without anything undocumented.
set -euo pipefail
cd "$(dirname "$0")/.."
build=(-c release --product Clickstop)
rights=()
usual=dist/Clickstop.app
if [ "${1:-}" = --store ]; then
    shift
    build+=(--scratch-path .build/store -Xswiftc -DAPPSTORE)
    rights=(--entitlements scripts/store/Clickstop.entitlements)
    usual=dist/store/Clickstop.app
fi
swift build "${build[@]}"
app=${1:-$usual}
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
rsync -a --delete Resources/ "$app/Contents/Resources/"
# macOS picks the design of windows and controls by the SDK an app says it was built with. The Command
# Line Tools write the oldest supported version there instead, which gives the app the look of macOS 14.
sdk=$(xcrun --sdk macosx --show-sdk-version)
xcrun vtool -set-build-version macos 14.0 "$sdk" -replace -output "$app/Contents/MacOS/Clickstop" \
    "$(swift build "${build[@]}" --show-bin-path)/Clickstop" 2> >(grep -v "code signature" >&2)
chmod +x "$app/Contents/MacOS/Clickstop"
xcrun vtool -show-build "$app/Contents/MacOS/Clickstop" | grep -q "sdk $sdk" || { echo "Clickstop is not marked as built with SDK $sdk" >&2; exit 1; }
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <!-- Each has a folder in Resources, but English, whose texts are the ones in the code. -->
    <key>CFBundleLocalizations</key><array><string>en</string><string>de</string><string>fr</string><string>es</string><string>it</string><string>ja</string></array>
    <key>CFBundleExecutable</key><string>Clickstop</string>
    <!-- The layered icon for macOS 26 and later, and the plain one for older versions. -->
    <key>CFBundleIconName</key><string>Clickstop</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>ATSApplicationFontsPath</key><string>Fonts</string>
    <key>CFBundleIdentifier</key><string>app.clickstop.Clickstop</string>
    <key>CFBundleName</key><string>Clickstop</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.photography</string>
    <key>NSHumanReadableCopyright</key><string>© 2026 Charles Bingaman. All rights reserved.</string>
    <key>NSAppleEventsUsageDescription</key><string>Clickstop runs the shortcuts that you choose in Settings &gt; Automation.</string>
    <!-- The words for AppleScript are in Resources/Clickstop.sdef. -->
    <key>NSAppleScriptEnabled</key><true/>
    <key>OSAScriptingDefinition</key><string>Clickstop.sdef</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSBonjourServices</key><array><string>_ptp._tcp</string></array>
    <key>NSLocalNetworkUsageDescription</key><string>Clickstop looks for your camera on this network, to connect to it over Wi-Fi.</string>
    <key>NSMicrophoneUsageDescription</key><string>Clickstop listens for spoken commands such as “Camera, next set” while voice control is on. The sound stays on this Mac and is not kept.</string>
    <key>NSRemovableVolumesUsageDescription</key><string>macOS counts the card in your camera as a removable volume. Clickstop needs it to control the camera and to copy your photos.</string>
    <key>NSSpeechRecognitionUsageDescription</key><string>Clickstop turns spoken commands into camera settings and marks, on this Mac.</string>
</dict>
</plist>
PLIST
cp -R Lightroom/Clickstop.lrplugin "$app/Contents/Resources/"
# Without a certificate from Apple, macOS 27 lists the actions for Shortcuts but does not run them.
codesign --force --sign "${CLICKSTOP_SIGNATURE:--}" ${rights[@]+"${rights[@]}"} "$app"
echo "Built $app"
