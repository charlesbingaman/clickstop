#!/bin/bash
# Signs the App Store build with the team that is signed in to Xcode, and makes the package that goes to Apple.
#   CLICKSTOP_TEAM=<team ID> scripts/store/pack.sh            makes dist/store/package/Clickstop.pkg, and uploads nothing
#   CLICKSTOP_TEAM=<team ID> scripts/store/pack.sh --validate asks Apple to check it as well, which needs the app in App Store Connect
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${CLICKSTOP_TEAM:?Set CLICKSTOP_TEAM to the ID of the team, from developer.apple.com/account}"
method=app-store-connect
[ "${1:-}" != --validate ] || method=validation
scripts/make-app.sh --store
scripts/store/check.sh
app=dist/store/Clickstop.app
archive=dist/store/Clickstop.xcarchive
fact() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Contents/Info.plist"; }
rm -rf "$archive" dist/store/package
mkdir -p "$archive/Products/Applications"
cp -R "$app" "$archive/Products/Applications/"
# What Xcode writes about an app when it archives one.
cat > "$archive/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>ApplicationProperties</key>
    <dict>
        <key>ApplicationPath</key><string>Applications/Clickstop.app</string>
        <key>Architectures</key><array><string>arm64</string></array>
        <key>CFBundleIdentifier</key><string>$(fact CFBundleIdentifier)</string>
        <key>CFBundleShortVersionString</key><string>$(fact CFBundleShortVersionString)</string>
        <key>CFBundleVersion</key><string>$(fact CFBundleVersion)</string>
        <key>SigningIdentity</key><string></string>
        <key>Team</key><string>$CLICKSTOP_TEAM</string>
    </dict>
    <key>ArchiveVersion</key><integer>2</integer>
    <key>CreationDate</key><date>$(date -u +%Y-%m-%dT%H:%M:%SZ)</date>
    <key>Name</key><string>Clickstop</string>
    <key>SchemeName</key><string>Clickstop</string>
</dict>
</plist>
PLIST
cat > dist/store/export.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>$method</string>
    <key>destination</key><string>export</string>
    <key>signingStyle</key><string>automatic</string>
    <key>teamID</key><string>$CLICKSTOP_TEAM</string>
    <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist dist/store/export.plist -exportPath dist/store/package -allowProvisioningUpdates
ls -l dist/store/package
