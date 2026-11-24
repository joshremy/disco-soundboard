#!/bin/bash
# Builds and runs Disco's headless self-test (format decoding, HTTP parsing, key names).
# Usage: scripts/selftest.sh [audio files or folders…]
set -euo pipefail
cd "$(dirname "$0")/.."
SDK="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)"
OUT="${TMPDIR:-/tmp}/disco-selftest"
EXTRA=()
if [ -n "${MODULE_CACHE:-}" ]; then EXTRA+=(-module-cache-path "$MODULE_CACHE"); fi
swiftc -O -target "$(uname -m)-apple-macosx14.0" -sdk "$SDK" ${EXTRA[@]+"${EXTRA[@]}"} \
  Sources/Disco/Audio/AudioImporter.swift \
  Sources/Disco/Remote/HTTP.swift \
  Sources/Disco/Model/KeyboardLayout.swift \
  Tests/SelfTest/main.swift \
  -o "$OUT"
DISCO_FFMPEG="${DISCO_FFMPEG:-$PWD/Vendor/ffmpeg/ffmpeg}" "$OUT" "$@"
