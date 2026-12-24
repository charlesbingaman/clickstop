#!/bin/bash
# Compiles Icon/Detent.icon into Resources/Assets.car. Needs Xcode 26 or later, so the result
# is kept in the repository and make-app.sh works with the Command Line Tools alone.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
xcrun actool Icon/Detent.icon --compile "$out" --app-icon Detent --include-all-app-icons \
  --output-partial-info-plist "$out/partial.plist" --platform macosx --target-device mac \
  --minimum-deployment-target 26.0 --enable-on-demand-resources NO --errors --warnings --notices
cp "$out/Assets.car" Resources/Assets.car
xcrun assetutil --info Resources/Assets.car | grep -E '"(Name|Appearance|AssetType)"' | sort | uniq -c
