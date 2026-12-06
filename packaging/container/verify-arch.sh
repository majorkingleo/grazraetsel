#!/bin/sh
#
# Install the freshly built Arch package into a clean container and look at
# what a user would get. Runs from scripts/build-package.sh in the plain image,
# so the package has to bring its own dependencies.
#
# The package is mounted read-only at /pkg.
set -eu

pkg=$(ls /pkg/*.pkg.tar.zst | head -1)
echo "== installing $(basename "$pkg") =="

# The base image is a bare Arch: install what the package depends on first, so
# the dependency list in the PKGBUILD is tested too.
pacman -Sy --noconfirm >/dev/null 2>&1
pacman -S --noconfirm --needed \
  wayland libxkbcommon fontconfig freetype2 libjpeg-turbo zlib bzip2 xz \
  libx11 libxext libxft libxrender libxrandr libxcursor libxfixes libxi \
  hicolor-icon-theme >/tmp/deps.log 2>&1 || {
    echo "error: could not install the dependencies"; tail -10 /tmp/deps.log; exit 1
  }

pacman -U --noconfirm --needed "$pkg" >/tmp/install.log 2>&1 || {
  echo "error: installation failed"; tail -20 /tmp/install.log; exit 1
}

fail=0
ok() { printf '   ok   %s\n' "$*"; }
bad() { printf '   FAIL %s\n' "$*"; fail=$((fail + 1)); }

echo "== files =="
pacman -Ql grazraetsel | sed 's,^,   ,'

echo "== checks =="
[ -x /usr/bin/grazraetsel ] && ok "launcher installed" || bad "no /usr/bin/grazraetsel"
[ -x /usr/bin/pdfrip ] && ok "pdfrip installed" || bad "no /usr/bin/pdfrip"
for variant in wayland x11; do
  [ -x "/usr/lib/grazraetsel/$variant/grazraetsel" ] &&
    ok "$variant variant installed" || bad "$variant variant missing"
  [ -e "/usr/lib/grazraetsel/$variant/libFOX-2.0.so.0" ] &&
    ok "$variant FOX library installed" || bad "$variant FOX library missing"
  missing=$(ldd "/usr/lib/grazraetsel/$variant/grazraetsel" |
            grep 'not found' || true)
  [ -z "$missing" ] && ok "$variant resolves" || bad "$variant unresolved: $missing"
done

if /usr/bin/pdfrip >/tmp/pdfrip.out 2>&1; then
  bad "pdfrip without arguments should not succeed"
else
  grep -q 'usage: pdfrip' /tmp/pdfrip.out && ok "pdfrip runs" ||
    bad "pdfrip printed no usage: $(head -2 /tmp/pdfrip.out)"
fi

if output=$(env -u WAYLAND_DISPLAY -u DISPLAY /usr/bin/grazraetsel 2>&1); then
  bad "the launcher succeeded without a windowing session"
else
  printf '%s' "$output" | grep -q 'no windowing session' &&
    ok "launcher explains the missing session" ||
    bad "unexpected launcher output: $output"
fi

[ -f /usr/share/applications/grazraetsel.desktop ] &&
  ok "desktop entry installed" || bad "desktop entry missing"
[ -f /usr/share/icons/hicolor/256x256/apps/grazraetsel.png ] &&
  ok "icon installed" || bad "icon missing"
# Arch's /etc/pacman.conf carries "NoExtract = usr/share/doc/*", so the
# documentation is checked in the package manifest rather than on disk.
if pacman -Ql grazraetsel | grep -q '/usr/share/doc/grazraetsel/README.md' &&
   pacman -Ql grazraetsel | grep -q '/usr/share/licenses/grazraetsel/LICENCE.txt'; then
  ok "documentation and licence in the package"
else
  bad "documentation or licence missing from the package"
fi

echo
if [ "$fail" -eq 0 ]; then
  echo "== package PASS =="
  exit 0
fi
echo "== package FAIL: $fail check(s) =="
exit 1
