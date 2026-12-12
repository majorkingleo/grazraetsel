#!/bin/sh
#
# Check the AppImage in a clean container: it must run without FUSE, and the
# payload must have no missing libraries. Runs from scripts/build-package.sh in
# an image *newer* than the one it was built in, because an AppImage promises to
# work on anything at least as new as its build system.
#
# The package is mounted read-only at /pkg.
set -eu

image=$(ls /pkg/*.AppImage | head -1)
echo "== checking $(basename "$image") =="

fail=0
ok() { printf '   ok   %s\n' "$*"; }
bad() { printf '   FAIL %s\n' "$*"; fail=$((fail + 1)); }

# The AppImage bundles the FOX library, which no distribution packages, but it
# deliberately does not bundle the graphics stack: libwayland-client, libX11,
# fontconfig, FreeType, zlib and friends belong to the host and must match its
# compositor and font setup. A desktop installation has all of them; this bare
# container has none, so install them first.
echo "== runtime libraries =="
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y --no-install-recommends \
  libwayland-client0 libxkbcommon0 libfontconfig1 libfreetype6 \
  libjpeg-turbo8 libx11-6 libxext6 libxft2 libxrender1 libxrandr2 \
  libxcursor1 libxfixes3 libxi6 zlib1g libbz2-1.0 liblzma5 \
  desktop-file-utils >/tmp/deps.log 2>&1 || {
    echo "error: could not install the runtime libraries"; tail -10 /tmp/deps.log; exit 1
  }

work=$(mktemp -d)
cd "$work"

# No FUSE in the container, which is exactly the fallback users need.
if output=$("$image" --appimage-extract-and-run 2>&1); then
  bad "the launcher succeeded without a windowing session"
else
  printf '%s' "$output" | grep -q 'no windowing session' &&
    ok "--appimage-extract-and-run works without FUSE" ||
    bad "unexpected output: $(printf '%s' "$output" | head -2)"
fi

"$image" --appimage-extract >/dev/null
root="$work/squashfs-root"

[ -x "$root/AppRun" ] && ok "AppRun present" || bad "no AppRun"
for variant in wayland x11; do
  binary="$root/usr/lib/grazraetsel/$variant/grazraetsel"
  if [ -x "$binary" ] && [ -e "$root/usr/lib/grazraetsel/$variant/libFOX-2.0.so.0" ]; then
    ok "$variant variant with FOX library"
    missing=$(ldd "$binary" | grep 'not found' || true)
    [ -z "$missing" ] && ok "$variant resolves" || bad "$variant unresolved: $missing"
  else
    bad "$variant variant missing"
  fi
done

# The console driver does real work (MuPDF parsing) and needs nothing else, so
# it is the cheapest proof that the payload is complete.
if "$root/usr/bin/pdfrip" >/tmp/pdfrip.out 2>&1; then
  bad "pdfrip without arguments should not succeed"
else
  grep -q 'usage: pdfrip' /tmp/pdfrip.out && ok "pdfrip runs from the payload" ||
    bad "pdfrip printed no usage: $(head -2 /tmp/pdfrip.out)"
fi

[ -f "$root/grazraetsel.desktop" ] && ok "desktop file at the top level" ||
  bad "no desktop file"
[ -f "$root/.DirIcon" ] && ok ".DirIcon present" || bad "no .DirIcon"
if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "$root/grazraetsel.desktop" &&
    ok "desktop file valid" || bad "desktop file invalid"
fi

echo
if [ "$fail" -eq 0 ]; then
  echo "== appimage PASS =="
  exit 0
fi
echo "== appimage FAIL: $fail check(s) =="
exit 1
