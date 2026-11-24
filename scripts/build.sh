#!/bin/bash
# Builds Disco.app into ./build — needs only Apple's Command Line Tools.
#   scripts/build.sh            optimized build for this Mac's processor
#   scripts/build.sh --install  …and copy it to /Applications
#   ARCHS="arm64 x86_64" scripts/build.sh   universal app (Apple Silicon + Intel), for releases
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Disco.app"
SDK="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)"
ARCHS=(${ARCHS:-$(uname -m)})
EXTRA=()
if [ -n "${MODULE_CACHE:-}" ]; then EXTRA+=(-module-cache-path "$MODULE_CACHE"); fi

echo "▸ Compiling (${ARCHS[*]})…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/obj
SLICES=()
for arch in "${ARCHS[@]}"; do
  find Sources/Disco -name '*.swift' -print0 | xargs -0 swiftc \
    -O -parse-as-library -target "$arch-apple-macosx14.0" -sdk "$SDK" ${EXTRA[@]+"${EXTRA[@]}"} \
    -o "build/obj/Disco-$arch"
  SLICES+=("build/obj/Disco-$arch")
done
if [ ${#SLICES[@]} -eq 1 ]; then
  cp "${SLICES[0]}" "$APP/Contents/MacOS/Disco"
else
  lipo -create "${SLICES[@]}" -output "$APP/Contents/MacOS/Disco"
fi

echo "▸ Bundling resources…"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ ! -f Resources/AppIcon.icns ]; then scripts/make_icon.sh; fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
if [ -f Vendor/unicode-emoji/emoji-list.txt ]; then
  cp Vendor/unicode-emoji/emoji-list.txt "$APP/Contents/Resources/"
fi
if [ -f Vendor/material-symbols/MaterialSymbolsRounded.ttf ]; then
  cp Vendor/material-symbols/MaterialSymbolsRounded.ttf Vendor/material-symbols/MaterialSymbolsRounded.codepoints "$APP/Contents/Resources/"
  cp Vendor/material-symbols/LICENSE "$APP/Contents/Resources/MaterialSymbols-LICENSE.txt"
else
  echo "  (Vendor/material-symbols not found — Material icons won't be available)"
fi
if [ -x Vendor/ffmpeg/ffmpeg ]; then
  cp Vendor/ffmpeg/ffmpeg "$APP/Contents/Resources/ffmpeg"
else
  echo "  (Vendor/ffmpeg/ffmpeg not found — exotic formats will need a system ffmpeg)"
fi
# Licenses: Disco's own, the third-party NOTICE, and the texts it points to.
mkdir -p "$APP/Contents/Resources/Licenses"
cp LICENSE "$APP/Contents/Resources/Licenses/LICENSE.txt"
cp NOTICE "$APP/Contents/Resources/Licenses/NOTICE.txt"
[ -f Vendor/ffmpeg/COPYING.LGPLv2.1 ] && cp Vendor/ffmpeg/COPYING.LGPLv2.1 "$APP/Contents/Resources/Licenses/FFmpeg-LGPLv2.1.txt"
[ -f Vendor/unicode-emoji/LICENSE.txt ] && cp Vendor/unicode-emoji/LICENSE.txt "$APP/Contents/Resources/Licenses/Unicode-LICENSE.txt"
[ -f Vendor/material-symbols/LICENSE ] && cp Vendor/material-symbols/LICENSE "$APP/Contents/Resources/Licenses/MaterialSymbols-LICENSE.txt"
# The Bitfocus Companion module (built by scripts/build-companion-module.sh).
COMPANION_PACKAGE=$(ls CompanionModule/package/disco-soundboard-*.tgz 2>/dev/null | tail -1 || true)
if [ -n "$COMPANION_PACKAGE" ]; then
  mkdir -p "$APP/Contents/Resources/Companion"
  rm -f "$APP/Contents/Resources/Companion/"disco-soundboard-*.tgz
  cp "$COMPANION_PACKAGE" "$APP/Contents/Resources/Companion/"
else
  echo "  (Companion module not built — run scripts/build-companion-module.sh to include it)"
fi

echo "▸ Signing (ad-hoc)…"
codesign --force --sign - --timestamp=none "$APP" >/dev/null

# Tell Launch Services the app changed so Finder and the Dock show the current icon
# (rebuilding in place otherwise leaves a stale or blank icon in their caches).
touch "$APP"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -f "$APP" >/dev/null 2>&1 || true

echo "✓ Built $APP"
if [ "${1:-}" = "--install" ]; then
  rm -rf /Applications/Disco.app
  cp -R "$APP" /Applications/Disco.app
  "$LSREGISTER" -f /Applications/Disco.app >/dev/null 2>&1 || true
  echo "✓ Installed /Applications/Disco.app"
fi
