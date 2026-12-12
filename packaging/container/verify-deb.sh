#!/bin/sh
#
# Install the freshly built package into a *clean* container of the same
# distribution and look at what a user would get. Runs from
# scripts/build-package.sh in a plain image, not in the build image, so the
# package has to bring its own dependencies.
#
# The package is mounted read-only at /pkg.
set -eu

deb=$(ls /pkg/*.deb | head -1)
echo "== installing $(basename "$deb") =="

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y --no-install-recommends "$deb" >/tmp/install.log 2>&1 || {
  echo "error: installation failed"; tail -20 /tmp/install.log; exit 1
}
apt-get install -y --no-install-recommends desktop-file-utils >/dev/null 2>&1 || true

fail=0
ok() { printf '   ok   %s\n' "$*"; }
bad() { printf '   FAIL %s\n' "$*"; fail=$((fail + 1)); }

echo "== files =="
dpkg -L grazraetsel | sed '/^\/\.$/d;/^\/usr$/d;/^\/usr\/bin$/d;/^\/usr\/lib$/d;/^\/usr\/share$/d;/^\/usr\/share\/applications$/d;/^\/usr\/share\/icons$/d;/^\/usr\/share\/doc$/d' | sed 's,^,   ,'

echo "== checks =="
[ -x /usr/bin/grazraetsel ] && ok "launcher installed" || bad "no /usr/bin/grazraetsel"
[ -x /usr/bin/pdfrip ] && ok "pdfrip installed" || bad "no /usr/bin/pdfrip"

# The variants live below the library directory debhelper passed as
# CMAKE_INSTALL_LIBDIR, which on Debian is the multiarch one.
variantdir=
for candidate in /usr/lib/*/grazraetsel /usr/lib/grazraetsel; do
  [ -d "$candidate" ] && { variantdir=$candidate; break; }
done
[ -n "$variantdir" ] && ok "variants in $variantdir" || bad "no variant directory"

for variant in wayland x11; do
  binary="$variantdir/$variant/grazraetsel"
  if [ -x "$binary" ]; then
    ok "$variant variant installed"
    missing=$(ldd "$binary" | grep 'not found' || true)
    [ -z "$missing" ] && ok "$variant resolves" || bad "$variant unresolved: $missing"
  else
    bad "$variant variant missing ($binary)"
  fi
done

# pdfrip without arguments prints its usage and exits 1.
if /usr/bin/pdfrip >/tmp/pdfrip.out 2>&1; then
  bad "pdfrip without arguments should not succeed"
else
  grep -q 'usage: pdfrip' /tmp/pdfrip.out && ok "pdfrip runs" ||
    bad "pdfrip printed no usage: $(head -2 /tmp/pdfrip.out)"
fi

# Without a session the launcher has to say so instead of crashing. There is
# no compositor in this container, so this is the one launcher path that can be
# exercised here; the GUI itself is tested by scripts/linux-gui-smoke.sh.
if output=$(env -u WAYLAND_DISPLAY -u DISPLAY /usr/bin/grazraetsel 2>&1); then
  bad "the launcher succeeded without a windowing session"
else
  printf '%s' "$output" | grep -q 'no windowing session' &&
    ok "launcher explains the missing session" ||
    bad "unexpected launcher output: $output"
fi

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate /usr/share/applications/grazraetsel.desktop &&
    ok "desktop entry valid" || bad "desktop entry invalid"
fi
[ -f /usr/share/icons/hicolor/256x256/apps/grazraetsel.png ] &&
  ok "icon installed" || bad "icon missing"
# The documentation is checked in the package, not on disk: the official
# Debian/Ubuntu images ship /etc/dpkg/dpkg.cfg.d/excludes, which drops
# /usr/share/doc/* except copyright and changelog.*, so a container install
# never shows the rest of it.
if dpkg -c "$deb" | grep -q 'usr/share/doc/grazraetsel/README.md.gz' &&
   dpkg -c "$deb" | grep -q 'usr/share/doc/grazraetsel/copyright'; then
  ok "documentation in the package"
else
  bad "documentation missing from the package"
fi
[ -f /usr/share/doc/grazraetsel/copyright ] &&
  ok "copyright installed" || bad "copyright not installed"

echo
if [ "$fail" -eq 0 ]; then
  echo "== package PASS =="
  exit 0
fi
echo "== package FAIL: $fail check(s) =="
exit 1
