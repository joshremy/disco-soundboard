#!/bin/bash
# Headless test of import → library → remote API routing → persistence.
# Usage: scripts/routertest.sh file1 file2 file3…
set -euo pipefail
cd "$(dirname "$0")/.."
SDK="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)"
OUT="${TMPDIR:-/tmp}/disco-routertest"
EXTRA=()
if [ -n "${MODULE_CACHE:-}" ]; then EXTRA+=(-module-cache-path "$MODULE_CACHE"); fi
find Sources/Disco -name '*.swift' ! -name 'DiscoApp.swift' -print0 | xargs -0 swiftc -O \
  -target "$(uname -m)-apple-macosx14.0" -sdk "$SDK" ${EXTRA[@]+"${EXTRA[@]}"} Tests/RouterTest/main.swift -o "$OUT"
LIB="${TMPDIR:-/tmp}/disco-routertest-library"
rm -rf "$LIB"
DISCO_LIBRARY_DIR="$LIB" DISCO_FFMPEG="${DISCO_FFMPEG:-$PWD/Vendor/ffmpeg/ffmpeg}" "$OUT" "$@"
