#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
out=$(mktemp -d "$PWD/.build/test.XXXXXX")
swiftc -j 4 -swift-version 5 -module-cache-path "$PWD/.build/ModuleCache" \
    -target "$(uname -m)-apple-macos14.0" -parse-as-library -D JP_TEST \
    Sources/Shared/*.swift Sources/JP/*.swift Tests/Checks.swift -o "$out/checks"
if [[ "${1:-}" == --render ]]; then
    export JP_TEST_ID="$(uuidgen)"
    swiftc -j 4 -swift-version 5 -module-cache-path "$PWD/.build/ModuleCache" \
        -target "$(uname -m)-apple-macos14.0" -D JP_TEST Sources/Shared/*.swift Sources/Bridge/main.swift -o "$out/test-bridge"
fi
"$out/checks" "$out" "$@"
echo "$out"
