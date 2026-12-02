#!/usr/bin/env bash
#
# Smoke-test the cross-built Win32 GUI on this host:
# a private headless sway (Wayland + Xwayland) plus Wine.
#
#   scripts/wine-gui-smoke.sh                  start the app, capture a screenshot
#   scripts/wine-gui-smoke.sh FILE.pdf         start it with a PDF already open
#   scripts/wine-gui-smoke.sh --stop           stop sway and the app
#
# Output: tmp/sway-wine/shot-gui.png, build-logs/gui.log, and the application
# log in %TEMP% of the Wine prefix.
#
set -uo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
RUN="$ROOT/tmp/sway-wine"
PREFIX="$ROOT/tmp/wineprefix"
LOG="$ROOT/build-logs"
APP="$ROOT/build-win32/grazraetsel.exe"
PIDFILE="$ROOT/tmp/gui.pid"

export XDG_RUNTIME_DIR="$RUN"
export WAYLAND_DISPLAY=wayland-1
export WINEPREFIX="$PREFIX"
export WINEDEBUG=-all
export WINEDLLOVERRIDES="mscoree,mshtml="
export WLR_BACKENDS=headless
export WLR_RENDERER=pixman
export WLR_LIBINPUT_NO_DEVICES=1
export WLR_HEADLESS_OUTPUTS=1
# DISPLAY is inherited from sway (see the launch below), so it always matches
# whatever display number Xwayland picked.

mkdir -p "$LOG"

sway_pid() { pgrep -f "sway --unsupported-gpu -c $RUN/config" || true; }
window_up() { timeout 10 swaymsg -t get_tree 2>/dev/null | grep -q 'GRAZWORTR'; }

stop_all() {
  if [ -f "$PIDFILE" ]; then
    local pid
    pid=$(cat "$PIDFILE")
    kill -- "-$pid" 2>/dev/null || kill "$pid" 2>/dev/null
    rm -f "$PIDFILE"
  fi
  WINEPREFIX="$PREFIX" wineserver -k 2>/dev/null
  local sp
  sp=$(sway_pid)
  [ -n "$sp" ] && kill "$sp" 2>/dev/null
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
if [ -f "$PIDFILE" ]; then
  old=$(cat "$PIDFILE")
  kill -- "-$old" 2>/dev/null
  rm -f "$PIDFILE"
fi
WINEPREFIX="$PREFIX" wineserver -k 2>/dev/null
sleep 1

echo "== starting $APP $APPARG =="
rm -f "$LOG/gui.log" "$PIDFILE"

# The launcher runs as a child of sway, so it inherits the DISPLAY of sway's
# Xwayland no matter which display number it picked. setsid makes the whole
# Wine process group stoppable as a unit; killing the *window* through the
# compositor instead leaves Wine with a dangling X window and aborts it.
cat >"$RUN/launch.sh" <<EOF
#!/bin/sh
export WINEPREFIX="$PREFIX"
echo \$\$ >"$PIDFILE"
exec wine "$APP" "$APPARG" >"$LOG/gui.log" 2>&1
EOF
chmod +x "$RUN/launch.sh"
timeout 10 swaymsg exec "setsid '$RUN/launch.sh'" >/dev/null 2>&1

for _ in $(seq 1 60); do
  window_up && break
  sleep 0.5
done

sleep 8
if ! window_up; then
  echo "FAIL: no window"
  sed -n '1,20p' "$LOG/gui.log"
  exit 1
fi

echo "== windows =="
timeout 10 swaymsg -t get_tree 2>/dev/null | grep -E '"(name|app_id)"' | head -20

timeout 20 grim "$RUN/shot-gui.png" && echo "screenshot: $RUN/shot-gui.png" || echo "FAIL: grim"
echo "application log:"
sed -n '1,20p' "$PREFIX"/drive_c/users/*/AppData/Local/Temp/grazraetsel.log 2>/dev/null
