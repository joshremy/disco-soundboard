#!/bin/bash
# Builds Disco's Bitfocus Companion module into
#   CompanionModule/package/disco-soundboard-<version>.tgz
# which scripts/build.sh then bundles into Disco.app (Settings › Remote › Download Module).
#
# Needs Node.js 22 (https://nodejs.org). If `node` isn't on your PATH, point NODE_BIN at
# the folder containing it:  NODE_BIN=~/node-v22/bin scripts/build-companion-module.sh
#
# The first run downloads the Companion libraries from npm (about 100 MB, kept in a
# temporary build folder between runs).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE="$ROOT/CompanionModule"
WORK="${COMPANION_BUILD_DIR:-${TMPDIR:-/tmp}/disco-companion-build}"
if [[ -n "${NODE_BIN:-}" ]]; then export PATH="$NODE_BIN:$PATH"; fi
export npm_config_update_notifier=false
if [[ -n "${NPM_CACHE:-}" ]]; then export npm_config_cache="$NPM_CACHE"; fi

if ! command -v node >/dev/null; then
    echo "✗ Node.js 22 is needed to build the Companion module — install it from https://nodejs.org" >&2
    exit 1
fi
echo "▸ Node $(node --version)"

# Work on a copy, so node_modules (~100 MB) never lands in the project folder.
mkdir -p "$WORK"
rsync -a --delete --exclude node_modules --exclude package --exclude pkg --exclude '*.tgz' \
    --exclude package-lock.json "$SOURCE/" "$WORK/"
cd "$WORK"

echo "▸ Installing Companion libraries…"
npm install --no-audit --no-fund --loglevel=error

echo "▸ Testing against recorded Disco responses…"
node test/run.js | tail -1

echo "▸ Packaging…"
npx companion-module-build | grep -v "^License inventory" || true
PACKAGE=$(ls -t disco-soundboard-*.tgz | head -1)

mkdir -p "$SOURCE/package"
find "$SOURCE/package" -name 'disco-soundboard-*.tgz' -delete
cp "$PACKAGE" "$SOURCE/package/"
echo "✓ Built CompanionModule/package/$PACKAGE ($(du -h "$PACKAGE" | cut -f1 | tr -d ' '))"
