#!/bin/bash
# Local source installation for the developer preview. No privilege changes.
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:---check}"
case "$mode" in --check|--install) ;; *) echo "Usage: $0 [--check|--install]" >&2; exit 2;; esac
[[ "$(uname -s)" == Darwin ]] || { echo "Requires macOS 14+" >&2; exit 1; }
major=$(sw_vers -productVersion | cut -d. -f1)
(( major >= 14 )) || { echo "Requires macOS 14+" >&2; exit 1; }
xcode-select -p >/dev/null
xcrun --find swiftc >/dev/null
dest="$HOME/Applications/J&P.app"
if [[ -e "$dest" || -L "$dest" || -e "/Applications/J&P.app" ]]; then
    echo "An installation already exists. No files were replaced." >&2
    exit 3
fi
app=$(bash Scripts/build.sh)
bash Scripts/verify.sh "$app"
if [[ "$mode" == --check ]]; then
    printf 'Verified build (not installed): %s\n' "$app"
    exit 0
fi
mkdir -p "$HOME/Applications"
stage=$(mktemp -d "$HOME/Applications/.jp-stage.XXXXXX")
ditto "$app" "$stage/J&P.app"
codesign --verify --deep --strict "$stage/J&P.app"
[[ ! -e "$dest" && ! -L "$dest" ]] || exit 3
mv -n "$stage/J&P.app" "$dest"
rmdir "$stage"
printf 'Installed: %s\nMCP executable: %s\n' "$dest" "$dest/Contents/Helpers/jp-mcp"
