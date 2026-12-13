#!/bin/bash
# Run in the folder produced by stage.mjs. No downloads or Apple credentials.
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -s)" == Darwin ]] || { echo "Cloud Lab Demo requires macOS." >&2; exit 1; }
shasum -a 256 -c SHA256SUMS
plutil -lint Info.plist
app='Cloud Lab.app'
mkdir "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Resources" modules
cp Info.plist "$app/Contents/Info.plist"
cp cells.dat CloudLab.metal.txt "$app/Contents/Resources/Resources/"
xcrun --sdk macosx swiftc -parse-as-library -O -D SWIFT_PACKAGE \
  -module-name CloudLabDemo -module-cache-path "$PWD/modules" \
  -target "$(uname -m)-apple-macosx13.0" CloudLab.swift -o "$app/Contents/MacOS/CloudLab"
"$app/Contents/MacOS/CloudLab" --verify
printf 'Open with: open "%s/%s"\n' "$PWD" "$app"
