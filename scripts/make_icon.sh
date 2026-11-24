#!/bin/bash
# Regenerates Resources/AppIcon.icns from scripts/make_icon.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="${TMPDIR:-/tmp}/disco-icon"
rm -rf "$WORK"; mkdir -p "$WORK"
EXTRA=()
if [ -n "${MODULE_CACHE:-}" ]; then EXTRA+=(-module-cache-path "$MODULE_CACHE"); fi
swiftc -O -sdk "$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)" ${EXTRA[@]+"${EXTRA[@]}"} scripts/make_icon.swift -o "$WORK/icon-maker"
"$WORK/icon-maker" "$WORK/AppIcon.iconset" Resources/AppIcon.icns
cp "$WORK/AppIcon.iconset/icon_512x512@2x.png" Resources/AppIcon.png
echo "✓ Resources/AppIcon.icns"
