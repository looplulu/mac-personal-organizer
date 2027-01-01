#!/bin/bash
set -euo pipefail
app="${1:?Path to J&P.app required}"
plutil -lint "$app/Contents/Info.plist" "$app/Contents/PlugIns/JPDate.appex/Contents/Info.plist"
codesign --verify --deep --strict "$app"
bridge="$app/Contents/Helpers/jp-mcp"
for bin in "$bridge" "$app/Contents/MacOS/JandP" "$app/Contents/PlugIns/JPDate.appex/Contents/MacOS/JPDate"; do
    test -x "$bin"
    lipo -verify_arch "$(uname -m)" "$bin"
done
result=$(printf '%s\n' \
    '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"jp-test","version":"1"}}}' \
    '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
    '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
    '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"capabilities_list","arguments":{}}}' \
    '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"task_update","arguments":{}}}' \
    '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"unsupported","arguments":{}}}' \
    | "$bridge")
test "$(echo "$result" | wc -l | tr -d ' ')" = 5
printf '%s\n' "$result" | sed -n '1p' | grep -q '2025-11-25'
printf '%s\n' "$result" | sed -n '2p' | grep -q 'appearance_apply'
printf '%s\n' "$result" | sed -n '3p' | grep -q '"isError":false'
printf '%s\n' "$result" | sed -n '4p' | grep -q -- '-32602'
printf '%s\n' "$result" | sed -n '5p' | grep -q -- '-32602'
echo "PASS bundle, native architecture and MCP handshake, discovery, capabilities, malformed calls"
