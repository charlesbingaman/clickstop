#!/bin/bash
# Looks through a build for the Mac App Store for what Apple turns away. It cannot replace Apple's own check at the upload.
set -euo pipefail
cd "$(dirname "$0")/../.."
app=${1:-dist/store/Clickstop.app}
faults=0
check() { if "${@:2}" > /dev/null 2>&1; then echo "✓ $1"; else echo "✘ $1"; faults=$((faults + 1)); fi; }
fact() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Contents/Info.plist"; }
right() { codesign -d --entitlements - --xml "$app" 2> /dev/null | plutil -convert json -o - - | python3 -c 'import json, sys; sys.exit(json.load(sys.stdin).get(sys.argv[1]) is not True)' "$1"; }
lacks() { ! grep -aq "$1" "$app/Contents/MacOS/Clickstop"; }
hasOnlyPublic() { ! otool -L "$app/Contents/MacOS/Clickstop" | grep -q PrivateFrameworks; }
hasOneProgram() { [ "$(find "$app" -type f -exec file {} + | grep -c 'Mach-O')" = 1 ]; }
isVersion() { [[ $(fact "$1") =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; }
check "the signature is whole" codesign --verify --strict --deep "$app"
check "it runs in the sandbox" right com.apple.security.app-sandbox
check "it has no right that only a debugger needs" eval '! right com.apple.security.get-task-allow'
check "it asks for no exception from the sandbox" eval '! codesign -d --entitlements - --xml "$app" 2> /dev/null | grep -q temporary-exception'
check "it leaves out the undocumented choice for cameras" lacks ICEnumerationPrioritizeTethering
check "it does not offer Sony cameras yet" lacks "Shoot with a Sony"
check "it leaves out the pretend App Store" lacks PretendShop
check "it links no private framework" hasOnlyPublic
check "it holds no second program" hasOneProgram
check "its hidden name is the final one" [ "$(fact CFBundleIdentifier)" = app.clickstop.Clickstop ]
check "version" isVersion CFBundleShortVersionString
check "build number" isVersion CFBundleVersion
for key in LSApplicationCategoryType LSMinimumSystemVersion NSHumanReadableCopyright NSMicrophoneUsageDescription NSSpeechRecognitionUsageDescription \
    NSLocalNetworkUsageDescription NSRemovableVolumesUsageDescription NSAppleEventsUsageDescription CFBundleIconName; do check "Info.plist has $key" fact "$key"; done
check "icon" [ -s "$app/Contents/Resources/Assets.car" ]
check "privacy manifest" plutil -lint "$app/Contents/Resources/PrivacyInfo.xcprivacy"
[ $faults = 0 ] || { echo "$faults problems for the App Store" >&2; exit 1; }
