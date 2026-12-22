#!/usr/bin/env bash
# Builds the README's quick start (its Package.swift and main.swift blocks) against this checkout.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
app=$(mktemp -d)
trap 'rm -rf "$app"' EXIT
block() { awk -v first="$1" '/^```/ { on = 0 } on || $0 == first { on = 1; print }' "$root/README.md"; }

ln -s "$root" "$app/cmux-customization-sdk"
mkdir -p "$app/Counter/Sources/Counter"
block "// swift-tools-version: 6.0" | sed 's|\.package(url: .*cmux-customization-sdk.*)|.package(path: "../cmux-customization-sdk")|' >"$app/Counter/Package.swift"
block "// main.swift" >"$app/Counter/Sources/Counter/main.swift"
grep -q 'path: "../cmux-customization-sdk"' "$app/Counter/Package.swift"
grep -q 'import CmuxRemoteLayerKit' "$app/Counter/Sources/Counter/main.swift"
swift build --package-path "$app/Counter"
