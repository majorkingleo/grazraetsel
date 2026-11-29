#!/usr/bin/env bash
#
# Smoke-test the cross-built Win32 GUI on this host:
# a private headless sway (Wayland + Xwayland) plus Wine.
#
#   scripts/wine-gui-smoke.sh                  start the app, capture a screenshot
#   scripts/wine-gui-smoke.sh FILE.pdf         start it with a PDF already open
#   scripts/wine-gui-smoke.sh --stop           stop sway and the app
#
# Output: tmp/sway-wine/shot-*.png, build-logs/gui.log
#
set -uo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
RUN="$ROOT/tmp/sway-wine"
PREFIX="$ROOT/tmp/wineprefix"
LOG="$ROOT/build-logs"
APP="$ROOT/build-win32/grazraetsel.exe"

export XDG_RUNTIME_DIR="$RUN"
export WAYLAND_DISPLAY=wayland-1
export WINEPREFIX="$PREFIX"
export WINEDEBUG=-all
export WINEDLLOVERRIDES="mscoree,mshtml="
unset DISPLAY
export WLR_BACKENDS=headless
export WLR_RENDERER=pixman
export WLR_LIBINPUT_NO_DEVICES=1
export WLR_HEADLESS_OUTPUTS=1

mkdir -p "$LOG"

sway_pid() { pgrep -f "sway --unsupported-gpu -c $RUN/config" || true; }
window_up() { swaymsg -t get_tree | grep -q 'GRAZWORTR'; }

stop_all() {
  local pid
  pid=$(sway_pid)
  [ -n "$pid" ] && kill "$pid" 2>/dev/null
  pkill -f "$APP" 2>/dev/null
  sleep 1
}

if [ "${1:-}" = "--stop" ]; then
  stop_all
  echo "stopped"
  exit 0
fi

APPARG=""
if [ -n "${1:-}" ] && [ -f "$1" ]; then
  APPARG=$(winepath -w "$1")
fi

[ -f "$APP" ] || { echo "missing $APP" >&2; exit 1; }

# ---- compositor ------------------------------------------------------------
if [ -z "$(sway_pid)" ]; then
  rm -rf "$RUN"
  mkdir -p "$RUN/home"
  chmod 700 "$RUN"
  cat >"$RUN/config" <<'EOF'
output HEADLESS-1 resolution 1280x900 bg #202020 solid_color
default_border pixel 0
xwayland enable
EOF
  nohup sway --unsupported-gpu -c "$RUN/config" >"$RUN/sway.log" 2>&1 &
  for _ in $(seq 1 50); do
    [ -S "$RUN/wayland-1" ] && break
    sleep 0.2
  done
fi

[ -S "$RUN/wayland-1" ] || { echo "sway did not start" >&2; tail -5 "$RUN/sway.log"; exit 1; }
SWAYSOCK=$(ls "$RUN"/sway-ipc.*.sock 2>/dev/null | head -1)
export SWAYSOCK

# ---- wine prefix -----------------------------------------------------------
if [ ! -d "$PREFIX/drive_c" ]; then
  echo "== wineboot (first run, takes a moment) =="
  wineboot -i >"$LOG/wineboot.log" 2>&1
fi

# ---- application -----------------------------------------------------------
swaymsg '[title="GRAZWORTRÄTSEL-Ripper"] kill' >/dev/null 2>&1
sleep 1
echo "== starting $APP =="
# Launch through sway so the child inherits sway's Xwayland DISPLAY.
rm -f "$LOG/gui.log"
swaymsg exec "wine '$APP' '$APPARG' >'$LOG/gui.log' 2>&1" >/dev/null 2>&1

for _ in $(seq 1 60); do
  pgrep -f "$APP" >/dev/null && break
  sleep 0.5
done

sleep 12
if ! pgrep -f "$APP" >/dev/null; then
  echo "FAIL: the GUI is not running"
  sed -n '1,20p' "$LOG/gui.log"
  exit 1
fi

echo "== windows =="
swaymsg -t get_tree | grep -E '"(name|app_id)"' | head -20

grim "$RUN/shot-gui.png" && echo "screenshot: $RUN/shot-gui.png"
