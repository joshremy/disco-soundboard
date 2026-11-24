#!/bin/bash
# Writes four 2-second stereo test tones (WAV) for scripts/routertest.sh and selftest.sh,
# and prints the folder they're in. The tests check exact lengths, so use these tones rather
# than your own audio. Uses the Python 3 that comes with Apple's Command Line Tools.
#   scripts/make-test-tones.sh            → a new temporary folder
#   scripts/make-test-tones.sh some/dir   → that folder
set -euo pipefail
OUT="${1:-$(mktemp -d "${TMPDIR:-/tmp}/disco-tones.XXXXXX")}"
mkdir -p "$OUT"
/usr/bin/python3 - "$OUT" <<'PYTHON'
import math, struct, sys, wave
folder = sys.argv[1]
for name, freq in [("tone-a.wav", 440), ("tone-b.wav", 550), ("tone-c.wav", 660), ("tone-d.wav", 330)]:
    with wave.open(f"{folder}/{name}", "wb") as out:
        out.setnchannels(2)
        out.setsampwidth(2)
        out.setframerate(44100)
        frames = bytearray()
        for i in range(2 * 44100):
            value = int(0.5 * 32767 * math.sin(2 * math.pi * freq * i / 44100))
            frames += struct.pack("<hh", value, value)
        out.writeframes(bytes(frames))
PYTHON
echo "$OUT"
