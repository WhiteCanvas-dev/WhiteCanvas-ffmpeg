#!/usr/bin/env bash
# Builds ffmpeg.exe and ffprobe.exe for Windows x64 (cross-compiled on Linux with mingw-w64).
#
# Only what WhiteCanvas needs is built in, and nothing under the GPL, so the result is LGPL 2.1 or later:
#   FFmpeg (LGPL 2.1+)          the programs, the demuxers and the built-in decoders, d3d11va / dxva2
#   libwebp (BSD-3-Clause)      WebP output (thumbnails, sprites, contact sheets)
#   dav1d (BSD-2-Clause)        AV1 decoding
#   zlib (zlib)                 PNG and other deflate data
#   nv-codec-headers (MIT)      NVIDIA decoding and encoding (headers only; the driver is loaded at run time)
#   AMF headers (MIT)           AMD encoding (headers only; the driver is loaded at run time)
#
# H.264 / HEVC encoding uses only what Windows or the GPU driver provides (x264 / x265 are GPL and are not used):
#   Media Foundation (h264_mf, hevc_mf; part of Windows, uses the GPU's encoder when there is one),
#   NVENC (h264_nvenc, hevc_nvenc), AMF (h264_amf, hevc_amf). AAC uses FFmpeg's built-in encoder.
#
# Usage: ./build.sh            (needs: mingw-w64, nasm, meson, ninja, cmake, pkg-config, curl, xz)
# Output:
#   out/dist/ffmpeg.exe, out/dist/ffprobe.exe, out/dist/licenses/, out/dist/BUILDINFO.txt
#   out/sources/   the exact source archives used (published next to the binaries)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=versions.env
source "$ROOT/versions.env"

HOST=x86_64-w64-mingw32
OUT="$ROOT/out"
SRC="$OUT/sources"
WORK="$OUT/work"
PREFIX="$OUT/prefix"
DIST="$OUT/dist"
JOBS="$(nproc)"

rm -rf "$WORK" "$PREFIX" "$DIST"
mkdir -p "$SRC" "$WORK" "$PREFIX" "$DIST/licenses"

export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

# Downloads an archive (once), checks its sha256 when pinned, and unpacks it into $WORK/<name>.
fetch() {
  local name="$1" url="$2" sha="$3"
  local file="$SRC/$(basename "$url")"
  # nv-codec-headers comes from a GitHub tag archive named only by the tag
  [[ "$name" == nv-codec-headers ]] && file="$SRC/nv-codec-headers-$(basename "$url")"
  if [[ ! -f "$file" ]]; then
    curl -fL --retry 3 -o "$file" "$url"
  fi
  local got
  got="$(sha256sum "$file" | cut -d' ' -f1)"
  echo "sha256 $got  $(basename "$file")"
  if [[ -n "$sha" && "$got" != "$sha" ]]; then
    echo "error: sha256 of $(basename "$file") does not match versions.env" >&2
    exit 1
  fi
  mkdir -p "$WORK/$name"
  tar -xf "$file" -C "$WORK/$name" --strip-components=1
}

fetch zlib "$ZLIB_URL" "$ZLIB_SHA256"
fetch libwebp "$LIBWEBP_URL" "$LIBWEBP_SHA256"
fetch dav1d "$DAV1D_URL" "$DAV1D_SHA256"
fetch nv-codec-headers "$NVCODEC_URL" "$NVCODEC_SHA256"
fetch amf "$AMF_URL" "$AMF_SHA256"
fetch ffmpeg "$FFMPEG_URL" "$FFMPEG_SHA256"

# --- zlib -------------------------------------------------------------
(
  cd "$WORK/zlib"
  make -f win32/Makefile.gcc PREFIX="$HOST-" -j"$JOBS" libz.a
  install -d "$PREFIX/lib" "$PREFIX/include" "$PREFIX/lib/pkgconfig"
  install -m644 libz.a "$PREFIX/lib/"
  install -m644 zlib.h zconf.h "$PREFIX/include/"
  cat > "$PREFIX/lib/pkgconfig/zlib.pc" <<EOF
prefix=$PREFIX
libdir=\${prefix}/lib
includedir=\${prefix}/include
Name: zlib
Description: zlib compression library
Version: $ZLIB_VERSION
Libs: -L\${libdir} -lz
Cflags: -I\${includedir}
EOF
)

# --- libwebp ----------------------------------------------------------
(
  cd "$WORK/libwebp"
  cmake -S . -B build -G Ninja \
    -DCMAKE_SYSTEM_NAME=Windows \
    -DCMAKE_C_COMPILER="$HOST-gcc" \
    -DCMAKE_RC_COMPILER="$HOST-windres" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$PREFIX" \
    -DBUILD_SHARED_LIBS=OFF \
    -DWEBP_BUILD_ANIM_UTILS=OFF -DWEBP_BUILD_CWEBP=OFF -DWEBP_BUILD_DWEBP=OFF \
    -DWEBP_BUILD_GIF2WEBP=OFF -DWEBP_BUILD_IMG2WEBP=OFF -DWEBP_BUILD_VWEBP=OFF \
    -DWEBP_BUILD_WEBPINFO=OFF -DWEBP_BUILD_WEBPMUX=OFF -DWEBP_BUILD_EXTRAS=OFF \
    -DWEBP_BUILD_LIBWEBPMUX=ON
  cmake --build build -j"$JOBS"
  cmake --install build
)

# --- dav1d ------------------------------------------------------------
cat > "$WORK/cross.meson" <<EOF
[binaries]
c = '$HOST-gcc'
cpp = '$HOST-g++'
ar = '$HOST-ar'
strip = '$HOST-strip'
windres = '$HOST-windres'
pkg-config = 'pkg-config'

[host_machine]
system = 'windows'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
EOF
(
  cd "$WORK/dav1d"
  meson setup build --cross-file "$WORK/cross.meson" \
    --prefix="$PREFIX" --libdir=lib --buildtype=release --default-library=static \
    -Denable_tools=false -Denable_tests=false -Denable_examples=false
  ninja -C build -j"$JOBS"
  ninja -C build install
)

# --- nv-codec-headers -------------------------------------------------
make -C "$WORK/nv-codec-headers" PREFIX="$PREFIX" install

# --- AMF headers ------------------------------------------------------
# FFmpeg includes them as <AMF/core/Factory.h>
install -d "$PREFIX/include"
cp -r "$WORK/amf/AMF" "$PREFIX/include/"

# --- FFmpeg -----------------------------------------------------------
# --disable-autodetect: build in only what is listed here (nothing found by chance on the build machine).
# Without --enable-gpl / --enable-version3 the result stays LGPL 2.1+; configure refuses GPL parts.
CONFIGURE_FLAGS=(
  --prefix="$PREFIX"
  --target-os=mingw32 --arch=x86_64 --cross-prefix="$HOST-"
  --pkg-config=pkg-config --pkg-config-flags=--static
  --enable-static --disable-shared
  --disable-debug --disable-doc --disable-ffplay
  --disable-autodetect
  --enable-w32threads
  --enable-zlib
  --enable-libwebp
  --enable-libdav1d
  --enable-d3d11va --enable-dxva2
  --enable-ffnvcodec --enable-cuda --enable-cuvid --enable-nvdec
  --enable-nvenc --enable-amf --enable-mediafoundation
  --extra-cflags="-I$PREFIX/include"
  --extra-ldflags="-L$PREFIX/lib -static"
)
(
  cd "$WORK/ffmpeg"
  ./configure "${CONFIGURE_FLAGS[@]}"
  # stop here rather than ship a build without the encoders WhiteCanvas converts videos with
  for enc in h264_mf h264_nvenc h264_amf aac; do
    grep -q "ff_${enc}_encoder" libavcodec/codec_list.c || { echo "error: encoder $enc is not enabled" >&2; exit 1; }
  done
  make -j"$JOBS"
  "$HOST-strip" ffmpeg.exe ffprobe.exe
  cp ffmpeg.exe ffprobe.exe "$DIST/"
  cp COPYING.LGPLv2.1 "$DIST/licenses/FFmpeg-COPYING.LGPLv2.1"
  cp LICENSE.md "$DIST/licenses/FFmpeg-LICENSE.md"
)
cp "$WORK/libwebp/COPYING" "$DIST/licenses/libwebp-COPYING"
cp "$WORK/libwebp/PATENTS" "$DIST/licenses/libwebp-PATENTS"
cp "$WORK/dav1d/COPYING" "$DIST/licenses/dav1d-COPYING"
cp "$WORK/zlib/LICENSE" "$DIST/licenses/zlib-LICENSE"
# nv-codec-headers carries its MIT notice at the top of each header
sed -n '1,/\*\//p' "$WORK/nv-codec-headers/include/ffnvcodec/dynlink_loader.h" > "$DIST/licenses/nv-codec-headers-LICENSE.txt"
# the AMF headers carry their MIT notice at the top of each header too
sed -n '1,/\*\//p' "$WORK/amf/AMF/core/Factory.h" > "$DIST/licenses/AMF-LICENSE.txt"

{
  echo "FFmpeg $FFMPEG_VERSION for WhiteCanvas (Windows x64)"
  echo
  echo "License: GNU Lesser General Public License version 2.1 or later (see licenses/)."
  echo "Built with: libwebp $LIBWEBP_VERSION, dav1d $DAV1D_VERSION, zlib $ZLIB_VERSION, nv-codec-headers $NVCODEC_VERSION, AMF headers $AMF_VERSION"
  echo
  echo "configure flags:"
  printf '  %s\n' "${CONFIGURE_FLAGS[@]}" | sed "s|$PREFIX|<prefix>|g"
  echo
  echo "Source archives (sha256):"
  (cd "$SRC" && sha256sum ./*)
} > "$DIST/BUILDINFO.txt"

echo "done: $DIST"
ls -l "$DIST"
