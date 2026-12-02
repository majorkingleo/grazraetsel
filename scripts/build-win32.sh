#!/usr/bin/env bash
#
# Build the Win32 GUI and the console driver with MinGW-w64.
#
# Run scripts/build-mupdf-mingw.sh and
# extern/fox-toolkit-phase2/scripts/build-fox2-mingw-cross.sh --cmake first.
#
# Output: build-win32/grazraetsel.exe, build-win32/pdfrip.exe, plus the FOX
# runtime DLLs next to them (the MuPDF code is linked statically).
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
OUT="$ROOT/build-win32"

FOX_BUILD="$ROOT/extern/fox-toolkit-phase2/tmp/build-fox2-cross-cmake"
FOX_INC="$ROOT/extern/fox-toolkit-phase2/fox2/include"
FOX_GEN_INC="$FOX_BUILD/include"
FOX_LIB="$FOX_BUILD/lib/libFOX-2.0.dll.a"

MUPDF_INC="$ROOT/extern/mupdf/include"
MUPDF_LIB="$ROOT/extern/mupdf/build/mingw/libmupdf.a"
MUPDF_THIRD="$ROOT/extern/mupdf/build/mingw/libmupdf-third.a"

CXX=${CXX:-x86_64-w64-mingw32-g++}
STRIP=${STRIP:-x86_64-w64-mingw32-strip}
WINDRES=${WINDRES:-x86_64-w64-mingw32-windres}

for f in "$FOX_LIB" "$MUPDF_LIB" "$MUPDF_THIRD"; do
  [ -f "$f" ] || { echo "missing $f (build the dependencies first)" >&2; exit 1; }
done

CXXFLAGS=(-std=c++17 -O2 -Wall -Wextra -D WIN32
          -I "$ROOT/src" -I "$OUT" -I "$FOX_INC" -I "$FOX_GEN_INC" -I "$MUPDF_INC")

# The C++ runtime is linked *dynamically*, on purpose: libFOX-2.0.dll imports
# libstdc++-6.dll, and a statically linked second C++ runtime inside the exe
# makes the process crash on exit (the shutdown path of the two runtimes gets
# mixed up). Both must use the same DLL.
LDFLAGS_COMMON=(-Wl,--gc-sections)

# FOX's own platform libraries, from the generated fox-config.
FOX_PLATFORM_LIBS=(-lcomctl32 -lwsock32 -lwinspool -lmpr -lgdi32 -limm32
                   -lmsimg32 -lgdiplus -lshell32 -luser32)

mkdir -p "$OUT"
"$ROOT/scripts/gen-version.sh" "$OUT/version.h"

# Explorer's icon for the exe (and for shortcuts that use the exe's icon).
# The console driver does not need it.
echo "== resources =="
RES_O="$OUT/grazraetsel-res.o"
"$WINDRES" --include-dir "$ROOT/resources" -i "$ROOT/resources/grazraetsel.rc" \
  -o "$RES_O"

echo "== console driver =="
"$CXX" "${CXXFLAGS[@]}" "${LDFLAGS_COMMON[@]}" -o "$OUT/pdfrip.exe" \
  "$ROOT/src/pdfengine.cpp" "$ROOT/src/pdfrip.cpp" "$ROOT/src/diag.cpp" \
  "$MUPDF_LIB" "$MUPDF_THIRD" -lm

echo "== GUI =="
"$CXX" "${CXXFLAGS[@]}" "${LDFLAGS_COMMON[@]}" -mwindows -o "$OUT/grazraetsel.exe" \
  "$ROOT/src/main.cpp" "$ROOT/src/mainwindow.cpp" "$ROOT/src/pdfengine.cpp" \
  "$ROOT/src/diag.cpp" "$ROOT/src/appicon.cpp" "$ROOT/src/desktopicon.cpp" \
  "$RES_O" \
  "$FOX_LIB" "$MUPDF_LIB" "$MUPDF_THIRD" "${FOX_PLATFORM_LIBS[@]}" \
  -lole32 -luuid -lm

echo "== runtime files =="
# "Create Desktop Icon" writes a .lnk that points at this icon; keep it next
# to the exe so the zipped build directory stays self-contained.
cp -f "$ROOT/resources/icons/Uhrturm_Graz.ico" "$OUT/"
cp -f "$FOX_BUILD/bin/libFOX-2.0.dll" \
      "$FOX_BUILD/bin/libgcc_s_seh-1.dll" \
      "$FOX_BUILD/bin/libstdc++-6.dll" \
      "$FOX_BUILD/bin/libwinpthread-1.dll" \
      "$OUT/"

"$STRIP" --strip-unneeded "$OUT"/*.exe || true

echo "== done =="
ls -l "$OUT"
