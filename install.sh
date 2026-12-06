#!/usr/bin/env bash
#
# Build and install GRAZWORTRÄTSEL-Ripper on this machine.
#
#   ./install.sh --local           install into ~/.local (no root)
#   ./install.sh --system          install into /usr/local (asks for sudo)
#   ./install.sh --prefix /opt/grz explicit prefix
#   ./install.sh --local --dry-run show the commands, change nothing
#
# The build itself is plain CMake behind scripts/build-linux.sh; this
# script only decides where the result goes, does the privilege dance and
# refreshes the desktop and icon caches afterwards.
#
# Options:
#   --local            install into $HOME/.local (default)
#   --system           install into /usr/local; only the install step is run
#                      with sudo, so the build tree stays owned by you
#   --prefix DIR       install into DIR instead
#   --platforms LIST   FOX platforms to build (default: wayland;x11)
#   --deps             build MuPDF and FOX first when they are missing
#   --clean            remove the build directory before building
#   --debug            build without optimisation
#   --dry-run          print the commands instead of running them
#   --no-build         install the existing build without rebuilding
#   -h, --help         show this help
#
# Environment:
#   SUDO               command used for the system install (default: sudo)
#   FOX_BUILD_DIR, MUPDF_BUILD_DIR, MUPDF_SRC   as in the build script
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
BUILD="$ROOT/build/linux-cmake"
SUDO=${SUDO:-sudo}
platforms=

prefix=
prefix_kind=
build_deps=no
clean=no
do_build=yes
dry_run=no
build_type=Release

usage() { sed -n '2,29p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    --local)
      prefix="$HOME/.local"; prefix_kind=local ;;
    --system)
      prefix="/usr/local"; prefix_kind=system ;;
    --prefix)
      [ $# -gt 1 ] || { echo "error: --prefix needs a directory" >&2; exit 2; }
      prefix=$2; prefix_kind=explicit
      case "$prefix" in
        /*) ;;
        *) echo "error: --prefix needs an absolute path, got '$prefix'" >&2; exit 2 ;;
      esac
      shift ;;
    --platforms)
      [ $# -gt 1 ] || { echo "error: --platforms needs a list" >&2; exit 2; }
      platforms=$2; shift ;;
    --deps) build_deps=yes ;;
    --clean) clean=yes ;;
    --debug) build_type=Debug ;;
    --dry-run) dry_run=yes ;;
    --no-build) do_build=no ;;
    -h|--help) usage; exit 0 ;;
    *) echo "error: unknown option '$1'" >&2; echo "       ./install.sh --help" >&2; exit 2 ;;
  esac
  shift
done

if [ -z "$prefix" ]; then
  prefix="$HOME/.local"
  prefix_kind=local
  echo "==> no target given, installing into $prefix (--system for /usr/local)"
fi

# ---- what we are going to do ------------------------------------------------
VERSION=$("$ROOT/scripts/gen-version.sh" --print 2>/dev/null || echo unknown)
echo "== GRAZWORTRÄTSEL-Ripper $VERSION ============================"
echo "   build  : $BUILD"
echo "   prefix : $prefix"
[ "$dry_run" = yes ] && echo "   mode   : dry run, nothing is executed"

run() {
  printf '   +'
  printf ' %q' "$@"
  printf '\n'
  [ "$dry_run" = yes ] || "$@"
}

# ---- privilege ---------------------------------------------------------------
# A system install needs root, but only for the copy step: running the whole
# script under sudo would leave root-owned files in the user's build tree.
install_cmd=(cmake --install "$BUILD" --prefix "$prefix")
need_sudo=no
if [ -w "$prefix" ] || { [ ! -e "$prefix" ] && [ -w "$(dirname -- "$prefix")" ]; }; then
  need_sudo=no
elif [ "$(id -u)" -eq 0 ]; then
  need_sudo=no
elif command -v "$SUDO" >/dev/null 2>&1; then
  need_sudo=yes
else
  echo "error: $prefix is not writable and '$SUDO' was not found" >&2
  echo "       rerun as root or choose --local / --prefix DIR" >&2
  exit 1
fi
[ "$need_sudo" = yes ] && echo "   sudo   : $SUDO (install step only)"

# ---- build ------------------------------------------------------------------
if [ "$do_build" = yes ]; then
  build_args=()
  [ -n "$platforms" ] && build_args+=(--platforms "$platforms")
  [ "$build_deps" = yes ] && build_args+=(--deps)
  [ "$clean" = yes ] && build_args+=(--clean)
  [ "$build_type" = Debug ] && build_args+=(--debug)
  echo "== build =="
  run "$ROOT/scripts/build-linux.sh" "${build_args[@]}"
else
  echo "== build skipped (--no-build) =="
  if [ ! -x "$BUILD/grazraetsel" ]; then
    echo "error: $BUILD/grazraetsel (the launcher) is missing; drop --no-build" >&2
    exit 1
  fi
fi

# ---- install ----------------------------------------------------------------
echo "== install =="
if [ "$need_sudo" = yes ]; then
  run "$SUDO" "${install_cmd[@]}"
else
  run "${install_cmd[@]}"
fi

# ---- desktop and icon cache -------------------------------------------------
# Best effort: the caches only matter for the menu entry, and every desktop
# environment rebuilds them anyway. XDG_DATA_HOME is not consulted on purpose -
# the files were installed under the prefix, so the prefix is what to refresh.
# A system prefix is written by root, so the refresh needs the same privilege.
data_dir="$prefix/share"
kde_tool=
for kde in kbuildsycoca6 kbuildsycoca5; do
  if command -v "$kde" >/dev/null 2>&1; then kde_tool=$kde; break; fi
done
have_update_desktop=
if command -v update-desktop-database >/dev/null 2>&1 &&
   { [ -d "$data_dir/applications" ] || [ "$dry_run" = yes ]; }; then
  have_update_desktop=yes
fi
# Only when the prefix owns the theme index: for ~/.local and /usr/local the
# hicolor theme lives in /usr/share, and its cache must not be touched here.
have_icon_cache=
if command -v gtk-update-icon-cache >/dev/null 2>&1 &&
   [ -f "$data_dir/icons/hicolor/index.theme" ]; then
  have_icon_cache=yes
fi

refresh() {
  if [ "$need_sudo" = yes ]; then run "$SUDO" "$@"; else run "$@"; fi
}

# The KDE database lives in the calling user's cache, so it must never be
# rebuilt through sudo - that would update root's cache instead.
refresh_user() { run "$@"; }

if [ -n "$have_update_desktop" ] || [ -n "$kde_tool" ] || [ -n "$have_icon_cache" ]; then
  echo "== refreshing caches =="
  [ -n "$have_update_desktop" ] && refresh update-desktop-database "$data_dir/applications"
  # KDE keeps a compiled service database; without rebuilding it the menu entry
  # (and with it the icon) stays what it was before the install.
  if [ -n "$kde_tool" ]; then
    if [ "$need_sudo" = yes ] && [ -n "${SUDO_USER-}" ]; then
      # Under sudo the session's user owns the database.
      refresh_user "$SUDO" -u "$SUDO_USER" "$kde_tool" --noincremental
    else
      refresh_user "$kde_tool" --noincremental
    fi
  fi
  [ -n "$have_icon_cache" ] && refresh gtk-update-icon-cache -q -t "$data_dir/icons/hicolor"
fi

# ---- what now ---------------------------------------------------------------
echo "== done =="
echo "   program : $prefix/bin/grazraetsel (launcher)"
echo "             $prefix/lib/grazraetsel/{wayland,x11}/grazraetsel"
echo "   console : $prefix/bin/pdfrip"
echo "   menu    : $data_dir/applications/grazraetsel.desktop"
if [ "$prefix_kind" = local ]; then
  case ":$PATH:" in
    *":$prefix/bin:"*) ;;
    *) echo "   note    : $prefix/bin is not on your PATH" ;;
  esac
fi
# The variant directories used to live in <prefix>/libexec/grazraetsel/ and
# moved to <prefix>/lib/grazraetsel/<platform>/ (Arch rejects ELF in libexec).
if [ -d "$prefix/libexec/grazraetsel" ]; then
  echo "   note    : $prefix/libexec/grazraetsel is from an older layout and is"
  echo "             not used any more: rm -rf $prefix/libexec/grazraetsel"
fi
if [ -n "$(pgrep -x plasmashell 2>/dev/null)" ]; then
  echo "   note    : Plasma is running; restart it (or log in again) if the"
  echo "             menu still shows the old icon: systemctl --user restart"
  echo "             plasma-plasmashell"
fi
echo "   remove  : rm -rf $prefix/bin/grazraetsel $prefix/bin/pdfrip"
echo "                    $prefix/lib/grazraetsel"
echo "                    $data_dir/applications/grazraetsel.desktop"
echo "                    $data_dir/icons/hicolor/*/apps/grazraetsel.png"
echo "                    $data_dir/doc/grazraetsel"
