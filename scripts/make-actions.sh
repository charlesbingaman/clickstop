#!/bin/bash
# Writes down in Resources/Metadata.appintents which actions Clickstop has for Apple's Shortcuts. macOS reads that file, not the app.
# Run it after a change in Sources/Automation. It needs Xcode, because Apple's Command Line Tools lack the tool for it. Without Xcode,
# take the files that the checks on GitHub keep for a day after they fail here.
# With --check it changes nothing in the repository and fails if the actions there are not those of the code.
set -euo pipefail
cd "$(dirname "$0")/.."
kept=Resources/Metadata.appintents
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
xcrun --find appintentsmetadataprocessor > /dev/null || { echo "This needs Xcode." >&2; exit 1; }
sdk=$(xcrun --sdk macosx --show-sdk-path)
target=arm64-apple-macos14.0
# What the tool wants to know about, as Xcode asks the compiler for it.
cat > "$work/protocols.json" <<'JSON'
["AnyResolverProviding", "AppEntity", "AppEnum", "AppExtension", "AppIntent", "AppIntentsPackage", "AppShortcutProviding", "AppShortcutsProvider",
 "DynamicOptionsProvider", "EntityQuery", "ExtensionPointDefining", "IntentValueQuery", "Resolver", "TransientAppEntity", "TransientEntity",
 "_AssistantIntentsProvider", "_GenerativeFunctionExtractable", "_IntentValueRepresentable"]
JSON
xcrun swiftc -swift-version 5 -target $target -sdk "$sdk" -module-name Automation -parse-as-library -O -whole-module-optimization \
    -emit-const-values-path "$work/Automation.swiftconstvalues" -Xfrontend -const-gather-protocols-file -Xfrontend "$work/protocols.json" \
    -c Sources/Automation/*.swift -o "$work/Automation.o"
ls "$PWD"/Sources/Automation/*.swift > "$work/sources"
echo "$work/Automation.swiftconstvalues" > "$work/values"
mkdir "$work/out"
xcrun appintentsmetadataprocessor --output "$work/out" --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" \
    --module-name Automation --sdk-root "$sdk" --xcode-version "$(xcodebuild -version | awk '/Build version/ { print $3 }')" \
    --platform-family macOS --deployment-target 14.0 --target-triple $target --binary-file "$work/Automation.o" \
    --source-file-list "$work/sources" --swift-const-vals-list "$work/values" --force --compile-time-extraction --deployment-aware-processing
new=$work/out/Metadata.appintents
[ -s "$new/extract.actionsdata" ] || { echo "The tool found no actions." >&2; exit 1; }
if [ "${1:-}" != --check ]; then
    mkdir -p "$kept"
    rsync -a --delete "$new/" "$kept/"
    echo "Wrote $kept"
# Another version of Xcode may write more about the same actions, so only what matters for people's shortcuts is compared.
elif ! python3 scripts/compare-actions.py "$new/extract.actionsdata" "$kept/extract.actionsdata"; then
    mkdir -p .build/actions
    rsync -a --delete "$new/" .build/actions/Metadata.appintents/
    echo "The actions in $kept are old. Run scripts/make-actions.sh, or copy .build/actions/Metadata.appintents there." >&2
    exit 1
fi
