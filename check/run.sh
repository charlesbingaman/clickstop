set -euo pipefail
b=$(mktemp -d)
swiftc -O -parse-as-library -emit-library -emit-module -module-name Assist -swift-version 6 Sources/Assist/Hearing.swift -emit-module-path "$b/Assist.swiftmodule" -o "$b/libAssist.dylib"
swiftc -O -swift-version 5 -I "$b" -L "$b" -lAssist -Xlinker -rpath -Xlinker "$b" Sources/Detent/Microphone.swift check/Stand.swift check/main.swift -o "$b/check"
"$b/check"
