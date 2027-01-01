#!/bin/bash
# Build in a fresh, private directory. Never installs or starts the application.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
out=$(mktemp -d "$PWD/.build/build.XXXXXX")
app="$out/J&P.app"
ext="$app/Contents/PlugIns/JPDate.appex"
mkdir -p "$app/Contents/"{Helpers,MacOS,Resources} "$ext/Contents/MacOS"
cp Resources/App.plist "$app/Contents/Info.plist"
cp Resources/Widget.plist "$ext/Contents/Info.plist"
flags=(-j 4 -swift-version 5 -module-cache-path "$PWD/.build/ModuleCache")
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
arches=("$(uname -m)")
if [[ "${1:-}" == --universal ]]; then arches=(arm64 x86_64); fi
for arch in "${arches[@]}"; do
    echo "Building for $arch" >&2
    args=("${flags[@]}" -target "$arch-apple-macos14.0")
    swiftc "${args[@]}" -parse-as-library Sources/Shared/*.swift Sources/JP/*.swift -o "$out/app-$arch"
    swiftc "${args[@]}" Sources/Shared/*.swift Sources/Bridge/main.swift -o "$out/mcp-$arch"
    swiftc "${args[@]}" -application-extension -parse-as-library Sources/Widgets/*.swift -o "$out/widget-$arch"
done
lipo -create "$out"/app-* -output "$app/Contents/MacOS/JandP"
lipo -create "$out"/mcp-* -output "$app/Contents/Helpers/jp-mcp"
lipo -create "$out"/widget-* -output "$ext/Contents/MacOS/JPDate"
codesign --force --sign - --timestamp=none "$app/Contents/Helpers/jp-mcp"
codesign --force --sign - --timestamp=none --entitlements Resources/Widget.entitlements "$ext"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
printf '%s\n' "$app"
