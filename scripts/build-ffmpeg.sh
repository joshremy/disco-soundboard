#!/bin/bash
# Builds the ffmpeg that Disco bundles, from the official FFmpeg source kept in Vendor/ffmpeg/.
#
# Result: Vendor/ffmpeg/ffmpeg — a universal (Apple Silicon + Intel), audio-decoding-only
# program under the LGPL v2.1 or later. It uses no GPL, version-3 or "nonfree" options and no
# external libraries: it links only to macOS's own libraries (libSystem, zlib, and the
# CoreFoundation, CoreVideo and CoreMedia frameworks).
#
# Disco only asks ffmpeg to read audio that macOS can't decode and write it out as 32-bit
# float CAF (see Sources/Disco/Audio/AudioImporter.swift), so the build includes every
# demuxer, every built-in audio decoder, the parsers and bitstream filters, a few audio
# filters, the pcm_f32le encoder, the CAF muxer, and file/pipe input — nothing else.
#
# Needs only Apple's Command Line Tools. Takes a few minutes.
#   scripts/build-ffmpeg.sh               → Vendor/ffmpeg/ffmpeg
#   scripts/build-ffmpeg.sh /some/path    → writes the binary there instead
#   FFMPEG_ARCHS=arm64 scripts/build-ffmpeg.sh   → one architecture only
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION=9.0.2
TARBALL="$ROOT/Vendor/ffmpeg/ffmpeg-$VERSION.tar.xz"
SHA256=8c3850283eb25fa026482078a04051e0be17347b09ef81a0849bec15a96e002e
OUT="${1:-$ROOT/Vendor/ffmpeg/ffmpeg}"
ARCHS=(${FFMPEG_ARCHS:-arm64 x86_64})
JOBS=$(sysctl -n hw.ncpu 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/disco-ffmpeg-build.XXXXXX")

echo "$SHA256  $TARBALL" | shasum -a 256 -c - >/dev/null \
    || { echo "✗ $TARBALL doesn't match the expected SHA-256" >&2; exit 1; }

# FFmpeg's built-in audio decoders (configure names). Decoders that need external libraries
# (libopus, libvorbis…) or Apple's AudioToolbox are left out; FFmpeg's own decoders cover
# those formats.
AUDIO_DECODERS=(
    aac aac_fixed aac_latm ac3 ac3_fixed acelp_kelvin adpcm_4xm adpcm_adx adpcm_afc adpcm_agm
    adpcm_aica adpcm_argo adpcm_circus adpcm_ct adpcm_dtk adpcm_ea adpcm_ea_maxis_xa adpcm_ea_r1
    adpcm_ea_r2 adpcm_ea_r3 adpcm_ea_xas adpcm_g722 adpcm_g726 adpcm_g726le adpcm_ima_acorn
    adpcm_ima_alp adpcm_ima_amv adpcm_ima_apc adpcm_ima_apm adpcm_ima_cunning adpcm_ima_dat4
    adpcm_ima_dk3 adpcm_ima_dk4 adpcm_ima_ea_eacs adpcm_ima_ea_sead adpcm_ima_escape
    adpcm_ima_hvqm2 adpcm_ima_hvqm4 adpcm_ima_iss adpcm_ima_magix adpcm_ima_moflex adpcm_ima_mtf
    adpcm_ima_oki adpcm_ima_pda adpcm_ima_qt adpcm_ima_rad adpcm_ima_smjpeg adpcm_ima_ssi
    adpcm_ima_wav adpcm_ima_ws adpcm_ima_xbox adpcm_ms adpcm_mtaf adpcm_n64 adpcm_psx adpcm_psxc
    adpcm_sanyo adpcm_sbpro_2 adpcm_sbpro_3 adpcm_sbpro_4 adpcm_swf adpcm_thp adpcm_thp_le
    adpcm_vima adpcm_xa adpcm_xmd adpcm_yamaha adpcm_zork ahx alac als amrnb amrwb anull apac
    ape aptx aptx_hd atrac1 atrac3 atrac3al atrac3p atrac3pal atrac9 binkaudio_dct
    binkaudio_rdft bmv_audio bonk cbd2_dpcm comfortnoise cook dca derf_dpcm dfpwm dolby_e
    dsd_lsbf dsd_lsbf_planar dsd_msbf dsd_msbf_planar dsicinaudio dss_sp dst dvaudio eac3
    eightsvx_exp eightsvx_fib evrc fastaudio ffwavesynth flac ftr g723_1 g728 g729 gremlin_dpcm
    gsm gsm_ms hca hcom iac ilbc imc interplay_acm interplay_dpcm mace3 mace6 metasound misc4
    mlp mp1 mp1float mp2 mp2float mp3 mp3adu mp3adufloat mp3float mp3on4 mp3on4float mpc7 mpc8
    msnsiren nellymoser on2avc opus osq paf_audio pcm_alaw pcm_bluray pcm_dvd pcm_f16le
    pcm_f24le pcm_f32be pcm_f32le pcm_f64be pcm_f64le pcm_lxf pcm_mulaw pcm_s16be
    pcm_s16be_planar pcm_s16le pcm_s16le_planar pcm_s24be pcm_s24daud pcm_s24le pcm_s24le_planar
    pcm_s32be pcm_s32le pcm_s32le_planar pcm_s64be pcm_s64le pcm_s8 pcm_s8_planar pcm_sga
    pcm_u16be pcm_u16le pcm_u24be pcm_u24le pcm_u32be pcm_u32le pcm_u8 pcm_vidc qcelp qdm2 qdmc
    qoa ra_144 ra_288 ralf rka roq_dpcm s302m sbc sdx2_dpcm shorten sipr siren smackaud sol_dpcm
    speex tak truehd truespeech tta twinvq vmdaudio vorbis wady_dpcm wavarc wavpack wmalossless
    wmapro wmav1 wmav2 wmavoice ws_snd1 xan_dpcm xma1 xma2
)

COMMON=(
    --disable-everything --disable-autodetect --disable-network --disable-doc --disable-debug
    --disable-shared --enable-static
    --disable-ffplay --disable-ffprobe --disable-avdevice
    --enable-ffmpeg --enable-zlib
    --enable-protocol=file,pipe
    --enable-demuxers --enable-parsers --enable-bsfs
    --enable-decoder="$(IFS=,; echo "${AUDIO_DECODERS[*]}")"
    --enable-filter=abuffer,abuffersink,aformat,anull,aresample,atrim,buffer,buffersink,format,null
    --enable-encoder=pcm_f32le
    --enable-muxer=caf
)

slices=()
for arch in "${ARCHS[@]}"; do
    dir="$WORK/$arch"
    mkdir -p "$dir"
    tar -xJf "$TARBALL" -C "$dir" --strip-components 1
    flags="-arch $arch -mmacosx-version-min=14.0"
    extra=()
    if [[ "$arch" != "$(uname -m)" ]]; then extra+=(--enable-cross-compile --target-os=darwin); fi
    # No NASM needed: Intel builds skip FFmpeg's hand-written x86 assembly (decoding a sound
    # once on import is fast enough without it).
    if [[ "$arch" == x86_64 ]]; then extra+=(--disable-x86asm); fi
    echo "▸ Configuring ffmpeg $VERSION ($arch)…"
    (cd "$dir" && ./configure --arch="$arch" --cc=clang --extra-cflags="$flags" --extra-ldflags="$flags" \
        "${COMMON[@]}" ${extra[@]+"${extra[@]}"} > configure.log 2>&1) \
        || { echo "✗ configure failed — see $dir/configure.log" >&2; exit 1; }
    if grep -q "enable-gpl\|enable-nonfree\|enable-version3" "$dir/ffbuild/config.mak" 2>/dev/null \
        || grep -q "^#define CONFIG_GPL 1\|^#define CONFIG_NONFREE 1" "$dir/config.h"; then
        echo "✗ the configuration isn't LGPL-only" >&2; exit 1
    fi
    echo "▸ Compiling ($arch, $JOBS jobs)…"
    (cd "$dir" && make -j"$JOBS" ffmpeg > make.log 2>&1) \
        || { echo "✗ build failed — see $dir/make.log" >&2; exit 1; }
    slices+=("$dir/ffmpeg")
done

echo "▸ Combining ${ARCHS[*]} and signing…"
lipo -create "${slices[@]}" -output "$WORK/ffmpeg"
codesign --force --sign - "$WORK/ffmpeg"
"$WORK/ffmpeg" -hide_banner -L | head -4 | tr '\n' ' ' | grep -q "GNU Lesser General Public *License" \
    || { echo "✗ the result doesn't report the LGPL" >&2; exit 1; }
mkdir -p "$(dirname "$OUT")"
cp "$WORK/ffmpeg" "$OUT"
echo "✓ $OUT ($(lipo -archs "$OUT"), $(du -h "$OUT" | cut -f1 | tr -d ' ')) — LGPL v2.1 or later"
echo "  (build files left in $WORK)"
