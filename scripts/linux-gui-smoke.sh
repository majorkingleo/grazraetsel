#!/usr/bin/env bash
#
# Smoke-test the Linux GUI on both windowing platforms: a private headless
# sway for the Wayland variant and an Xvfb for the X11 one.
#
#   scripts/linux-gui-smoke.sh                  both platforms
#   scripts/linux-gui-smoke.sh --wayland        one of them
#   scripts/linux-gui-smoke.sh FILE.pdf         start with a PDF already open
#   scripts/linux-gui-smoke.sh --keep           leave the compositor running
#
# Each phase starts the *installed* launcher, so the platform dispatch is
# exercised as well, and checks four things: the process stays up, a window is
# mapped, the screenshot is not blank, and the log carries no error. Unless
# --prefix names an existing installation, the build tree is installed into
# build-logs/linux-smoke/prefix first, which is exactly the file layout a
# package ships. Screenshots land next to it.
#
# Requirements: sway + grim (Wayland), Xvfb + ImageMagick 'import' (X11), and
# the tools from extern/fox-toolkit-phase2/tools (built here when missing).
#
# Options:
#   --wayland | --x11 | --both   which platform(s) to test (default: both)
#   --build DIR                  build tree (default: build/linux-cmake)
#   --prefix DIR                 test this installation instead of installing
#   --out DIR                    where to write screenshots and logs
#   --keep                       do not stop the compositor afterwards
#   -h, --help                   show this help
#
set -uo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
BUILD=${BUILD_DIR:-$ROOT/build/linux-cmake}
OUT=${OUT_DIR:-$ROOT/build-logs/linux-smoke}
TOOLS="$ROOT/extern/fox-toolkit-phase2/tools"
PREFIX=

do_wayland=yes
do_x11=yes
keep=no
pdf=

while [ $# -gt 0 ]; do
  case "$1" in
    --wayland) do_wayland=yes; do_x11=no ;;
    --x11) do_x11=yes; do_wayland=no ;;
    --both) do_wayland=yes; do_x11=yes ;;
    --build) [ $# -gt 1 ] || { echo "error: --build needs a directory" >&2; exit 2; }
             BUILD=$2; LAUNCHER="$BUILD/grazraetsel"; shift ;;
    --prefix) [ $# -gt 1 ] || { echo "error: --prefix needs a directory" >&2; exit 2; }
              PREFIX=$2; shift ;;
    --out) [ $# -gt 1 ] || { echo "error: --out needs a directory" >&2; exit 2; }
           OUT=$2; shift ;;
    --keep) keep=yes ;;
    -h|--help) sed -n '2,27p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "error: unknown option '$1'" >&2; exit 2 ;;
    *) pdf=$1 ;;
  esac
  shift
done

mkdir -p "$OUT"

# Test what is installed, not what happens to lie in the build tree.
if [ -z "$PREFIX" ]; then
  PREFIX="$OUT/prefix"
  [ -f "$BUILD/cmake_install.cmake" ] || {
    echo "error: $BUILD is not a configured build tree" >&2
    echo "       build first (scripts/build-linux.sh) or pass --prefix DIR" >&2
    exit 1
  }
  echo "== installing $BUILD into $PREFIX =="
  rm -rf "$PREFIX"
  cmake --install "$BUILD" --prefix "$PREFIX" > "$OUT/install.log" 2>&1 || {
    echo "error: cmake --install failed, see $OUT/install.log" >&2
    exit 1
  }
fi
LAUNCHER="$PREFIX/bin/grazraetsel"
[ -x "$LAUNCHER" ] || {
  echo "error: $LAUNCHER is missing (no launcher in that prefix)" >&2
  exit 1
}

failures=0
sway_pid=
xvfb_pid=
app_pid=

cleanup() {
  [ -n "$app_pid" ] && kill "$app_pid" 2>/dev/null
  if [ "$keep" = no ]; then
    [ -n "$sway_pid" ] && kill "$sway_pid" 2>/dev/null
    [ -n "$xvfb_pid" ] && kill "$xvfb_pid" 2>/dev/null
  fi
}
trap cleanup EXIT

pass() { printf '   ok   %s\n' "$*"; }
fail() { printf '   FAIL %s\n' "$*"; failures=$((failures + 1)); }

# A screenshot that is one colour means the window never painted.
check_image() {
  local file=$1
  if ! command -v python3 >/dev/null 2>&1 ||
     ! python3 -c 'import PIL' >/dev/null 2>&1; then
    echo "   skip  blank-image check (python3 with Pillow not available)"
    return 0
  fi
  local colours
  colours=$(python3 - "$file" <<'PY'
import sys
from PIL import Image
image = Image.open(sys.argv[1]).convert("RGB")
print(len(image.getcolors(maxcolors=1 << 24) or ()))
PY
)
  if [ "${colours:-0}" -lt 50 ]; then
    fail "$(basename "$file") has $colours distinct colours, the window did not paint"
  else
    pass "$(basename "$file") painted ($colours distinct colours)"
  fi
}

check_log() {
  local log=$1
  if grep -q 'starting' "$log" 2>/dev/null; then
    pass "log written"
  else
    fail "no startup line in $log"
  fi
  if grep -qiE 'unknown theme|error|cannot|failed' "$log" 2>/dev/null; then
    fail "log reports a problem: $(grep -iE 'unknown theme|error|cannot|failed' "$log" | head -1)"
  else
    pass "log clean"
  fi
}

# ---- Wayland ---------------------------------------------------------------
smoke_wayland() {
  [ "$do_wayland" = yes ] || return 0
  echo "== Wayland (headless sway) =="
  if ! command -v sway >/dev/null || ! command -v grim >/dev/null; then
    fail "sway and grim are needed for the Wayland phase"
    return 0
  fi

  local run="$OUT/wayland-run"
  rm -rf "$run"
  mkdir -p "$run"
  cat > "$run/sway.conf" <<EOF
output HEADLESS-1 resolution 1280x720
bar {
  mode invisible
}
EOF

  export XDG_RUNTIME_DIR="$run"
  export WLR_BACKENDS=headless
  export WLR_RENDERER=pixman
  export WLR_LIBINPUT_NO_DEVICES=1
  export WLR_HEADLESS_OUTPUTS=1
  unset DISPLAY
  sway --unsupported-gpu -c "$run/sway.conf" > "$run/sway.log" 2>&1 &
  sway_pid=$!
  export SWAYSOCK=
  for _ in $(seq 50); do
    SWAYSOCK=$(ls "$run"/sway-ipc.*.sock 2>/dev/null | head -1)
    [ -n "$SWAYSOCK" ] && break
    sleep 0.1
  done
  export WAYLAND_DISPLAY=$(ls "$run" | grep -m1 '^wayland-')
  if [ -z "${WAYLAND_DISPLAY-}" ]; then
    fail "the compositor socket did not appear (see $run/sway.log)"
    return 0
  fi

  XDG_STATE_HOME="$run/state" "$LAUNCHER" ${pdf:+"$pdf"} > "$run/app.log" 2>&1 &
  app_pid=$!
  local up=no
  for _ in $(seq 50); do
    if swaymsg -t get_tree 2>/dev/null | grep -q 'GRAZWORT'; then up=yes; break; fi
    sleep 0.1
  done
  [ "$up" = yes ] && pass "window mapped (launcher chose wayland)" \
                  || fail "no window appeared"

  grim -o HEADLESS-1 "$OUT/wayland.png" 2> "$run/grim.log" || true
  if [ -f "$OUT/wayland.png" ]; then check_image "$OUT/wayland.png"
  else fail "grim wrote no screenshot (see $run/grim.log)"; fi
  check_log "$run/state/grazraetsel/grazraetsel.log"

  kill "$app_pid" 2>/dev/null; app_pid=
  [ "$keep" = no ] && kill "$sway_pid" 2>/dev/null
  sway_pid=
}

# ---- X11 -------------------------------------------------------------------
smoke_x11() {
  [ "$do_x11" = yes ] || return 0
  echo "== X11 (Xvfb) =="
  if ! command -v Xvfb >/dev/null || ! command -v import >/dev/null; then
    fail "Xvfb and ImageMagick 'import' are needed for the X11 phase"
    return 0
  fi
  if [ ! -x "$TOOLS/build/xlist" ]; then
    make -C "$TOOLS" x11 >/dev/null 2>&1 ||
      { fail "could not build $TOOLS/build/xlist"; return 0; }
  fi

  local run="$OUT/x11-run" display= number
  rm -rf "$run"; mkdir -p "$run"
  for number in $(seq 90 120); do
    [ -e "/tmp/.X11-unix/X$number" ] && continue
    display=":$number"
    break
  done
  [ -n "$display" ] || { fail "no free X display"; return 0; }

  Xvfb "$display" -screen 0 1280x800x24 > "$run/xvfb.log" 2>&1 &
  xvfb_pid=$!
  for _ in $(seq 50); do
    [ -e "/tmp/.X11-unix/X${display#:}" ] && break
    sleep 0.1
  done

  unset WAYLAND_DISPLAY
  export DISPLAY="$display"

  XDG_STATE_HOME="$run/state" "$LAUNCHER" ${pdf:+"$pdf"} \
    > "$run/app.log" 2>&1 &
  app_pid=$!

  local up=no geometry
  for _ in $(seq 50); do
    # Skip the root window; any mapped window of usable size will do.
    geometry=$("$TOOLS/build/xlist" 2>/dev/null |
               awk 'NR > 1 && $2 ~ /^[0-9]+x[0-9]+\+/ {
                      split($2, a, /[x+]/);
                      if (a[1] >= 200 && a[2] >= 200) { print $2; exit }
                    }')
    [ -n "$geometry" ] && { up=yes; break; }
    sleep 0.1
  done
  [ "$up" = yes ] && pass "window mapped (launcher chose x11, $geometry)" \
                  || fail "no window appeared"

  import -window root "$OUT/x11.png" 2> "$run/import.log" || true
  if [ -f "$OUT/x11.png" ]; then check_image "$OUT/x11.png"
  else fail "import wrote no screenshot (see $run/import.log)"; fi
  check_log "$run/state/grazraetsel/grazraetsel.log"

  kill "$app_pid" 2>/dev/null; app_pid=
  [ "$keep" = no ] && kill "$xvfb_pid" 2>/dev/null
  xvfb_pid=
}

smoke_wayland
smoke_x11

echo
if [ "$failures" -eq 0 ]; then
  echo "== PASS =="
  ls -l "$OUT"/*.png 2>/dev/null
  exit 0
fi
echo "== FAIL: $failures check(s) =="
exit 1
