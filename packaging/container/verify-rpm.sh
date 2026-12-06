#!/bin/sh
#
# Install the freshly built .rpm into a clean Fedora container and look at what
# a user would get. Runs from scripts/build-package.sh in the plain image, so
# the package has to bring its own dependencies.
#
# The package is mounted read-only at /pkg.
set -eu

rpm_file=$(ls /pkg/*.rpm | head -1)
echo "== installing $(basename "$rpm_file") =="

dnf -y install "$rpm_file" >/tmp/install.log 2>&1 || {
  echo "error: installation failed"; tail -20 /tmp/install.log; exit 1
}
dnf -y install desktop-file-utils >/dev/null 2>&1 || true

fail=0
ok() { printf '   ok   %s\n' "$*"; }
bad() { printf '   FAIL %s\n' "$*"; fail=$((fail + 1)); }

echo "== files =="
rpm -ql grazraetsel | sed 's,^,   ,'

echo "== checks =="
[ -x /usr/bin/grazraetsel ] && ok "launcher installed" || bad "no /usr/bin/grazraetsel"
[ -x /usr/bin/pdfrip ] && ok "pdfrip installed" || bad "no /usr/bin/pdfrip"
for variant in wayland x11; do
  [ -x "/usr/libexec/grazraetsel/$variant/grazraetsel" ] &&
    ok "$variant variant installed" || bad "$variant variant missing"
  [ -e "/usr/libexec/grazraetsel/$variant/libFOX-2.0.so.0" ] &&
    ok "$variant FOX library installed" || bad "$variant FOX library missing"
done

for variant in wayland x11; do
  missing=$(ldd "/usr/libexec/grazraetsel/$variant/grazraetsel" |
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

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate /usr/share/applications/grazraetsel.desktop &&
    ok "desktop entry valid" || bad "desktop entry invalid"
fi
[ -f /usr/share/icons/hicolor/256x256/apps/grazraetsel.png ] &&
  ok "icon installed" || bad "icon missing"
# Checked in the package manifest, not on disk: the Fedora image sets
# tsflags=nodocs, so the %doc files are skipped by the installer while the
# %license file is not.
if rpm -ql grazraetsel | grep -q '/usr/share/doc/grazraetsel/README.md' &&
   rpm -ql grazraetsel | grep -q '/usr/share/doc/grazraetsel/LICENCE.txt'; then
  ok "documentation in the package"
else
  bad "documentation missing from the package"
fi
[ -f /usr/share/doc/grazraetsel/LICENCE.txt ] &&
  ok "licence installed" || bad "licence not installed"

echo
if [ "$fail" -eq 0 ]; then
  echo "== package PASS =="
  exit 0
fi
echo "== package FAIL: $fail check(s) =="
exit 1
