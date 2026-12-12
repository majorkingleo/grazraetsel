#!/bin/bash
#
# Build the Arch package through devtools' clean chroot, which is what an AUR
# user runs (`extra-x86_64-build`): a pristine root with only base-devel, the
# PKGBUILD's makedepends installed by the tool, and no leftovers from another
# build. The container build in build-arch.sh calls makepkg --nodeps, so it
# never checks the build-time dependencies; this one does.
#
# scripts/build-package.sh --target arch --chroot runs this file inside
# packaging/container/arch.Containerfile with --privileged.
#
# It does not work in Docker on this host: mkarchroot assembles the chroot with
# unshare() and bind mounts, which fails with "unshare failed: Operation not
# permitted" under the default profile and, with --privileged, later on
# pacstrap's binds. Run extra-x86_64-build on an Arch machine instead - this
# script is the recipe for that (it only needs /src mounted and a tarball in
# dist/).
#
set -eu

cd /src

tarball=$(ls dist/grazraetsel-*.tar.gz | head -1)
[ -f "$tarball" ] || { echo "error: no source tarball in /src/dist" >&2; exit 1; }

work=/work/chroot
rm -rf "$work"
mkdir -p "$work"
cp "$tarball" "$work/"
cp packaging/arch/PKGBUILD "$work/PKGBUILD"
sum=$(sha256sum "$tarball" | cut -d' ' -f1)
# The tag does not exist in this container, so the checked-in VCS source line
# is replaced by the tarball; everything else is the file we ship.
python3 - "$sum" <<'PY'
import re
import sys
path = "/work/chroot/PKGBUILD"
text = open(path).read()
text = re.sub(r'^source=.*$', 'source=("grazraetsel-$pkgver.tar.gz")',
              text, count=1, flags=re.M)
text = re.sub(r'^sha256sums=.*$', "sha256sums=('%s')" % sys.argv[1],
              text, count=1, flags=re.M)
open(path, "w").write(text)
PY

cd "$work"
echo "== extra-x86_64-build =="
# A fresh chroot: -c creates it, -u updates it. The chroot lives in
# /var/lib/archbuild and survives nothing, it is rebuilt per run.
extra-x86_64-build -- -c --nocheck

echo "== namcap =="
namcap /work/chroot/*.pkg.tar.zst 2>/dev/null || true

mkdir -p /src/dist
cp /work/chroot/*.pkg.tar.zst /src/dist/ 2>/dev/null || true
[ -n "${HOST_UID:-}" ] && chown -R "$HOST_UID:${HOST_GID:-}" /src/dist 2>/dev/null || true
echo "== done =="
ls -l /src/dist/*.pkg.tar.zst 2>/dev/null | tail -2
