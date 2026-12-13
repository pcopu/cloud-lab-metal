#!/bin/bash
# Offline fixture layout: choose a previously verified local oracle directory.
# No Git checkout or package manager on the benchmark machine is necessary.
set -euo pipefail
cd "$(dirname "$0")"
shasum -a 256 -c SHA256SUMS
fixture="$1"
cache="$2"
(
    cd "$fixture"
    printf '%s  %s\n' fa921a2bab6dcf39fa76263ccf86d6ddd70d501cf800afab473d578893d3d913 main.swift \
      c0e905286eca7996e53a77031d76ae529fa31f508c2747a419257c18d24d91b1 reference.html \
      1f62e8a3113dd96e9e565e914339633fea536b6f9561971172fab699b1928daf Resources/cells.dat \
      3ceead6c2bfff3d0acb057b106c7824891f3a8a50d3ff85cf50d3c1b1c6f8361 Resources/CloudLab.metal.txt | shasum -a 256 -c -
)
set -C
# The only generated declarations come from this machine's existing local
# oracle. Reusing them ensures the camera knots, recipes and uniforms match.
{ head -n 327 "$fixture/main.swift"; sed -n '1140,1265p' "$fixture/main.swift"; } > Definitions.swift
printf '%s  %s\n' 7c4cbd77289081a5498284d81e38338d7365827d894863a8f0beef0d411e6371 Definitions.swift | shasum -a 256 -c -
mkdir Resources
cp "$fixture/Resources/cells.dat" "$fixture/Resources/CloudLab.metal.txt" Resources/
cp "$fixture/reference.html" .
xcrun --sdk macosx swiftc -parse-as-library -O -module-name CloudLabTiming \
    -module-cache-path "$cache" -target "$(uname -m)-apple-macosx13.0" Definitions.swift Timing.swift -o Timing
shasum -a 256 Timing
