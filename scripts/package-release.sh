#!/bin/bash
# Builds a universal (Apple Silicon + Intel) Disco.app and packages it for a GitHub Release.
#   scripts/package-release.sh         → build/release/Disco-<version>-macOS.zip (+ .sha256)
#   scripts/package-release.sh --dmg   → also Disco-<version>-macOS.dmg (+ .sha256)
# The version comes from CFBundleShortVersionString in Resources/Info.plist.
#
# The app is ad-hoc signed, not signed with an Apple Developer ID or notarized, so macOS
# Gatekeeper warns on first launch after downloading — see "Download a release" in README.md.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
NAME="Disco-$VERSION-macOS"
OUT="build/release"
APP="build/Disco.app"

ARCHS="arm64 x86_64" scripts/build.sh

echo "▸ Checking the build…"
for binary in "$APP/Contents/MacOS/Disco" "$APP/Contents/Resources/ffmpeg"; do
    archs=$(lipo -archs "$binary")
    [[ "$archs" == *arm64* && "$archs" == *x86_64* ]] \
        || { echo "✗ $binary isn't universal ($archs)" >&2; exit 1; }
done
codesign --verify --strict "$APP" || { echo "✗ the app's code signature doesn't verify" >&2; exit 1; }

mkdir -p "$OUT"
rm -f "$OUT/$NAME.zip" "$OUT/$NAME.zip.sha256"
echo "▸ Zipping…"
# ditto keeps the app's code signature, permissions and macOS metadata intact (plain `zip`
# can break them).
ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/$NAME.zip"
(cd "$OUT" && shasum -a 256 "$NAME.zip" > "$NAME.zip.sha256")
echo "✓ $OUT/$NAME.zip ($(du -h "$OUT/$NAME.zip" | cut -f1 | tr -d ' '))"

if [[ "${1:-}" == "--dmg" ]]; then
    echo "▸ Making a disk image…"
    STAGE=$(mktemp -d "${TMPDIR:-/tmp}/disco-dmg.XXXXXX")
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"
    rm -f "$OUT/$NAME.dmg" "$OUT/$NAME.dmg.sha256"
    hdiutil create -quiet -volname "Disco $VERSION" -srcfolder "$STAGE" -format UDZO "$OUT/$NAME.dmg"
    (cd "$OUT" && shasum -a 256 "$NAME.dmg" > "$NAME.dmg.sha256")
    echo "✓ $OUT/$NAME.dmg ($(du -h "$OUT/$NAME.dmg" | cut -f1 | tr -d ' '))"
fi
cat "$OUT"/*.sha256
