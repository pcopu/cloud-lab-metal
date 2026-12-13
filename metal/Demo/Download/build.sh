#!/bin/bash
# Compile only. Does not acquire source files, credentials or signing rights.
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -s)" == Darwin ]] || { echo 'Build the viewer on macOS.' >&2; exit 1; }
shasum -a 256 -c SHA256SUMS
plutil -lint Info.plist
app="Cloud Lab.app"
mkdir "$app"
cache="$1"
[[ -d "$cache" ]] || { echo 'Pass an existing Swift module-cache directory.' >&2; exit 1; }
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"
xcrun --sdk macosx swiftc -parse-as-library -O -module-name CloudLabViewer \
    -module-cache-path "$cache" -target "$(uname -m)-apple-macosx13.0" \
    Client.swift -o "$app/Contents/MacOS/CloudLab"
shasum -a 256 "$app/Contents/MacOS/CloudLab"
