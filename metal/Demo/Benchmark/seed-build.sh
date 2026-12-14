#!/bin/bash
# All input files remain local. Stage only the two generated tables and recipes
# needed to build the benchmark, never the renderer, GPU or browser fixture.
set -euo pipefail
cd "$(dirname "$0")"
shasum -a 256 -c SHA256SUMS
source_dir="$1"
mkdir -p "$2"
cache="$(cd "$2" && pwd -P)"
[[ ! -e SeedProbe && ! -L SeedProbe ]] || exit 1
set -C
if [[ -f "$source_dir/main.swift" ]]; then
    (cd "$source_dir"; printf '%s  main.swift\n' fa921a2bab6dcf39fa76263ccf86d6ddd70d501cf800afab473d578893d3d913 | shasum -a 256 -c -)
    sed -n '2,112p' "$source_dir/main.swift" > Catalog.swift
    sed -n '115,286p' "$source_dir/main.swift" > Recipes.swift
else
    cat "$source_dir/Catalog.swift" > Catalog.swift
    cat "$source_dir/Recipes.swift" > Recipes.swift
fi
printf '%s  %s\n' 6f875ee31eb60dd817e5e4c174b163d184d3663e9962db52b04f004cb065fe72 Catalog.swift \
    b0cf0f70bc82f92372333d13c75a5ae5abce7ac0d918a0df1af8ee36309011b9 Recipes.swift | shasum -a 256 -c -
sed 's/^extension Scaffold {$/extension StripedScaffold {/' Recipes.swift > LocalStriped.swift
swiftc -O -whole-module-optimization -parse-as-library -module-cache-path "$cache" \
    Catalog.swift Recipes.swift LocalStriped.swift Seed.swift -o SeedProbe
shasum -a 256 SeedProbe
