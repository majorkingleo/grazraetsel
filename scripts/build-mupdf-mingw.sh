#!/usr/bin/env bash
#
# Cross-compile MuPDF for Windows (MinGW-w64) into static libraries.
#
# The result is what the GUI links against:
#
#   extern/mupdf/build/mingw/libmupdf.a
#   extern/mupdf/build/mingw/libmupdf-third.a
#
# MuPDF bundles its third-party code (freetype, libjpeg, openjpeg, jbig2dec,
# zlib, lcms2, brotli), so the produced libraries have no DLL dependencies on
# the target machine.
#
# The MuPDF source is downloaded into extern/mupdf when it is missing.
#
# Options:
#   --clean   delete the output directory first
#   --jobs=N  parallel jobs (default: all cores)
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
SRC="$ROOT/extern/mupdf"
OUT_REL="build/mingw"
OUT_ABS="$SRC/$OUT_REL"
JOBS=$(nproc 2>/dev/null || echo 4)

while [ $# -gt 0 ]; do
  case "$1" in
    --clean) rm -rf "$OUT_ABS"; shift ;;
    --jobs=*) JOBS="${1#--jobs=}"; shift ;;
    -h|--help) sed -n '2,19p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

"$ROOT/scripts/fetch-mupdf.sh"
[ -f "$SRC/Makefile" ] || { echo "missing MuPDF source at $SRC" >&2; exit 1; }
command -v x86_64-w64-mingw32-gcc >/dev/null || {
  echo "x86_64-w64-mingw32-gcc not found on PATH" >&2; exit 1; }

echo "== MuPDF cross build =========================================="
echo "source : $SRC"
echo "output : $OUT_ABS"
echo "jobs   : $JOBS"
echo "==============================================================="

# Feature switches keep the library small and, more importantly, keep the host
# system's libraries out of it: every USE_SYSTEM_* default already points at
# the bundled copy, and the unused engines are simply not compiled.
#
#   threading=no    no pthread dependency on the target
#   mujs=no         no JavaScript engine (not needed to crop pages)
#   html=no         no HTML/EPUB/FB2/Office engines (drops harfbuzz, gumbo,
#                   cmark-gfm)
#   extract=no      no DOCX/HTML export
#   HAVE_LIBCRYPTO=no  no OpenSSL
#
# XCFLAGS=-DARCH_HAS_SSE=0: GCC 16 for MinGW-w64 defines the MSVC macros
# (_M_X64/_M_AMD64), which makes MuPDF enable its SSE4.1 deskewer. That code
# needs -msse4.1 and is only used for OCR deskewing, so the portable C core is
# used instead and the library keeps a plain SSE2 baseline.
make -C "$SRC" -j"$JOBS" \
  OS=mingw32 \
  OUT="$OUT_REL" \
  build=release \
  XCFLAGS=-DARCH_HAS_SSE=0 \
  CC=x86_64-w64-mingw32-gcc \
  CXX=x86_64-w64-mingw32-g++ \
  AR=x86_64-w64-mingw32-ar \
  RANLIB=x86_64-w64-mingw32-ranlib \
  threading=no \
  HAVE_PTHREAD=no \
  HAVE_X11=no \
  HAVE_GLUT=no \
  HAVE_LIBCRYPTO=no \
  mujs=no \
  html=no \
  extract=no \
  libs

for lib in libmupdf.a libmupdf-third.a; do
  [ -f "$OUT_ABS/$lib" ] || { echo "missing $OUT_ABS/$lib" >&2; exit 1; }
  printf '%s: %s objects\n' "$lib" "$(x86_64-w64-mingw32-ar t "$OUT_ABS/$lib" | wc -l)"
done

echo "== MuPDF cross build done ====================================="
