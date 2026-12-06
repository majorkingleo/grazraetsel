#!/usr/bin/env bash
#
# Gate: fail when a shipped binary links against a library that is not in the
# allow-list below.
#
#   scripts/check-deps.sh                       # build/linux-cmake/
#   scripts/check-deps.sh path/to/grazraetsel   # explicit files
#
# Why this exists: the dependency set is the portability contract. libjxl,
# libtiff, libwebp, libGL or libEGL coming back means a FOX option was turned
# on again (see scripts/build-fox2.sh), and a binary that needs one of them
# only runs on the distribution that happened to build it.
#
# Only the *direct* dependencies are checked (DT_NEEDED), not the transitive
# closure of ldd: what FreeType, fontconfig or libwayland-client pull in is a
# property of the distribution's build of them (Arch's FreeType links brotli,
# Debian's does not) and is none of our business.
#
# The list is deliberately by soname prefix, because the version suffix is a
# property of the distribution: libjpeg.so.8 on Arch is libjpeg.so.62 on
# Debian, and both are fine.
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
BUILD=${BUILD_DIR:-$ROOT/build/linux-cmake}

ALLOWED=(
  # the private FOX build, shipped in lib/grazraetsel/
  'libFOX-2\.0\.so\.'
  # C++ and C runtime
  'libstdc\+\+\.so\.' 'libgcc_s\.so\.' 'libc\.so\.' 'libm\.so\.'
  'libmvec\.so\.' 'ld-linux.*\.so\.' 'linux-vdso\.so'
  # FOX platform: Wayland
  'libwayland-client\.so\.' 'libxkbcommon\.so\.'
  # FOX platform: X11 (x11 builds)
  'libX11\.so\.' 'libXext\.so\.' 'libXft\.so\.' 'libXrender\.so\.'
  'libXrandr\.so\.' 'libXcursor\.so\.' 'libXfixes\.so\.' 'libXi\.so\.'
  'libXau\.so\.' 'libXdmcp\.so\.' 'libxcb\.so\.'
  # text and image codecs FOX is built with
  'libfontconfig\.so\.' 'libfreetype\.so\.' 'libexpat\.so\.' 'libffi\.so\.'
  'libjpeg\.so\.' 'libpng16\.so\.' 'libz\.so\.' 'libbz2\.so\.' 'liblzma\.so\.'
)

if [ $# -gt 0 ]; then
  files=("$@")
else
  files=()
  # One binary per FOX platform (build/<platform>/grazraetsel), plus the
  # console driver, which does not link FOX at all.
  for candidate in "$BUILD"/*/grazraetsel "$BUILD/grazraetsel" "$BUILD/pdfrip"; do
    [ -f "$candidate" ] && files+=("$candidate")
  done
  # The vendored FOX library is shipped too, and its dependencies are the
  # application's dependencies. Follow the symlink chain once, not per entry.
  seen=
  for candidate in "${FOX_BUILD_DIR:-$ROOT/extern/fox-toolkit-phase2/tmp/build-fox2-}"*/lib/libFOX-2.0.so.*; do
    [ -e "$candidate" ] || continue
    real=$(realpath -q -- "$candidate")
    case " $seen " in *" $real "*) continue ;; esac
    seen="$seen $real"
    files+=("$real")
  done
  if [ ${#files[@]} -eq 0 ]; then
    echo "error: nothing to check; build first or pass file names" >&2
    exit 2
  fi
fi

pattern=$(printf '%s|' "${ALLOWED[@]}")
pattern=${pattern%|}

# The entries are soname prefixes, so they are anchored at the start only.
anchored="^($pattern)"

status=0
for file in "${files[@]}"; do
  # Both platform binaries are called grazraetsel; name the directory too.
  label=$(basename -- "$file")
  case $file in
    "$BUILD"/*) label="${file#"$BUILD"/}" ;;
  esac
  echo "== $label"
  # The build directory also holds the launcher script and version.h.
  if [ "$(od -An -tx1 -N4 -- "$file" 2>/dev/null | tr -d ' \n')" != \
       "7f454c46" ]; then
    echo "   not an ELF binary, skipped"
    continue
  fi
  # readelf prints " (NEEDED)  Shared library: [libwhatever.so.1]".
  names=$(readelf -d "$file" 2>/dev/null |
          sed -n 's/.*(NEEDED).*\[\(.*\)\].*/\1/p' | sort -u || true)
  bad=$(printf '%s\n' "$names" | grep -vE "$anchored" || true)
  if [ -z "$bad" ]; then
    echo "   ok, $(printf '%s\n' "$names" | wc -l) libraries, all in the allow-list"
  else
    printf '   not allowed: %s\n' $bad
    echo "   $(printf '%s\n' "$bad" | wc -l) outside the allow-list"
    status=1
  fi
done

if [ "$status" -ne 0 ]; then
  echo
  echo "The dependency set is the portability contract; see scripts/build-fox2.sh"
  echo "for the options that keep it narrow. If the new library is intended, add"
  echo "it to ALLOWED in this script and to the table in docs/packaging-plan.md."
fi
exit "$status"
