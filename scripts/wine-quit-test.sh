#!/usr/bin/env bash
# Quit the app through its own quit path (no window manager involved) and
# report whether the process ends cleanly.
#   scripts/wine-quit-test.sh EXE [PDF]
set -uo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
RUN="$ROOT/tmp/sway-wine"
PREFIX="$ROOT/tmp/wineprefix"
LOG="$ROOT/build-logs"
APP="${1:-$ROOT/build-win32/grazraetsel.exe}"
ARG="${2:-}"

export XDG_RUNTIME_DIR="$RUN" WAYLAND_DISPLAY=wayland-1
export SWAYSOCK=$(ls "$RUN"/sway-ipc.*.sock | head -1)
export WINEPREFIX="$PREFIX"
export WINEDEBUG="${WINEDEBUG:--all}"
export WINEDLLOVERRIDES="mscoree,mshtml="
unset DISPLAY

WINEPREFIX="$PREFIX" wineserver -k 2>/dev/null
sleep 1
rm -f "$LOG/quit.log" "$RUN/quit.pid"

cat >"$RUN/launch3.sh" <<EOF
#!/bin/sh
export WINEPREFIX="$PREFIX"
echo \$\$ >"$RUN/quit.pid"
exec wine "$APP" --quit-after-ms 4000 "$ARG" >"$LOG/quit.log" 2>&1
EOF
chmod +x "$RUN/launch3.sh"

timeout 10 swaymsg exec "setsid '$RUN/launch3.sh'" >/dev/null 2>&1
for _ in $(seq 1 80); do
  pid=$(cat "$RUN/quit.pid" 2>/dev/null || echo 0)
  [ "$pid" != 0 ] && ! kill -0 "$pid" 2>/dev/null && break
  sleep 0.5
done

sleep 2
pid=$(cat "$RUN/quit.pid" 2>/dev/null || echo 0)
if [ "$pid" != 0 ] && kill -0 "$pid" 2>/dev/null; then
  echo "STILL RUNNING (pid $pid)"
  kill -- "-$pid" 2>/dev/null
else
  echo "process exited"
fi
WINEPREFIX="$PREFIX" wineserver -k 2>/dev/null

echo "== log =="
grep -vE 'fixme|^0[0-9a-f]{3}:|MESA|pci id' "$LOG/quit.log" | tail -12
echo "== app log =="
sed -n '1,25p' "$PREFIX"/drive_c/users/*/AppData/Local/Temp/grazraetsel.log 2>/dev/null
