#!/usr/bin/env bash
# Try to reproduce "window appears but nothing is drawn" under Wine.
# Runs the GUI several times with different drivers / DPI settings and reports
# how much of the window area is non-background.
set -uo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
RUN="$ROOT/tmp/sway-wine"
export XDG_RUNTIME_DIR="$RUN" WAYLAND_DISPLAY=wayland-1
export WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 WLR_HEADLESS_OUTPUTS=1
unset DISPLAY
mkdir -p "$ROOT/build-logs"
if ! pgrep -f "sway --unsupported-gpu -c $RUN/config" >/dev/null; then
  [ -d "$RUN" ] || mkdir -p "$RUN/home"
  chmod 700 "$RUN"
  cat >"$RUN/config" <<'EOF'
output HEADLESS-1 resolution 1280x900 bg #202020 solid_color
default_border pixel 0
xwayland enable
EOF
  nohup sway --unsupported-gpu -c "$RUN/config" >"$RUN/sway.log" 2>&1 &
  for _ in $(seq 1 50); do [ -S "$RUN/wayland-1" ] && break; sleep 0.2; done
fi
export SWAYSOCK=$(ls "$RUN"/sway-ipc.*.sock | head -1)

trial() {
  local name="$1" overrides="$2" extra="$3"
  pkill -f "grazraetsel.exe" 2>/dev/null; sleep 1
  rm -f "$ROOT/build-logs/gui.log"
  swaymsg exec "WINEDLLOVERRIDES='mscoree,mshtml,$overrides' WINEPREFIX='$ROOT/tmp/wineprefix' WINEDEBUG=-all $extra wine '$ROOT/build-win32/grazraetsel.exe' >'$ROOT/build-logs/gui.log' 2>&1" >/dev/null 2>&1
  for _ in $(seq 1 40); do pgrep -f grazraetsel.exe >/dev/null && break; sleep 0.5; done
  sleep 8
  if ! pgrep -f grazraetsel.exe >/dev/null; then
    echo "$name: NOT RUNNING"
    sed -n '1,5p' "$ROOT/build-logs/gui.log"
    return
  fi
  grim "$RUN/shot-$name.png"
  local stats
  stats=$(magick "$RUN/shot-$name.png" -format '%[fx:mean]' info: 2>/dev/null)
  echo "$name: running, window-screenshot mean=$stats -> $RUN/shot-$name.png"
}

trial default "" ""
trial x11 "winewayland.drv=d" ""
trial wayland "winex11.drv=d" "WAYLAND_DISPLAY=wayland-1"
trial dpi144 "" "WINEDPI=144"
