#!/bin/bash
# Turns Unicode's emoji-test.txt into Disco's compact emoji list:
#   "# Group name" lines, then "emoji<TAB>name" lines, in Apple / CLDR order.
# Keeps fully-qualified emoji only, drops skin-tone variants and the "Component" group.
set -euo pipefail
cd "$(dirname "$0")/.."
IN=Vendor/unicode-emoji/emoji-test.txt
OUT=Vendor/unicode-emoji/emoji-list.txt
awk -F'\t' '
  /^# group: / { group = substr($0, 10); if (group != "Component") print "# " group; next }
  group == "Component" { next }
  /; fully-qualified/ {
    split($0, halves, ";"); codes = halves[1]
    if (codes ~ /1F3F[B-F]/) next              # skin-tone variants
    sub(/^[^#]*# /, ""); emoji = $0
    sub(/ .*/, "", emoji)                        # the emoji itself
    name = $0; sub(/^[^ ]+ E[0-9.]+ /, "", name) # its CLDR name
    print emoji "\t" name
  }
' "$IN" > "$OUT"
echo "✓ $OUT ($(grep -vc '^#' "$OUT") emoji)"
