#!/bin/bash
# Compiles main.swift with the app's own Sony code into .build/try-sony. The modules are put into one, so that no package has to be built.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); repo=$(cd "$here/../.." && pwd); mkdir -p "$repo/.build"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
for module in Cameras PTP SonyPTP; do
    for file in "$repo/Sources/$module"/*.swift; do
        sed -E '/^(@_exported |@testable |public )?import (Cameras|PTP|SonyPTP)$/d' "$file" > "$work/$module-$(basename "$file")"
    done
done
cp "$here/main.swift" "$work/main.swift"
swiftc -swift-version 5 -O -package-name clickstop -module-name TryCamera "$work"/*.swift -o "$repo/.build/try-sony"
