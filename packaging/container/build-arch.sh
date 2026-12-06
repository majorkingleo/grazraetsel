#!/bin/bash
#
# Build the Arch package. Runs inside packaging/container/arch.Containerfile
# with the repository mounted at /src; scripts/build-package.sh starts it.
#
# makepkg refuses to run as root, so the build happens as the "builder" user in
# a copy under /work. The PKGBUILD's source array is rewritten to point at the
# tarball in /src/dist, so the recipe under test is the checked-in one minus
# the source line.
#
set -eu

cd /src

tarball=$(ls dist/grazraetsel-*.tar.gz | head -1)
[ -f "$tarball" ] || { echo "error: no source tarball in /src/dist" >&2; exit 1; }
echo "== source: $tarball"

# The PKGBUILD expects grazraetsel-$pkgver/ inside the tarball, which is how
# dist/grazraetsel-<version>.tar.gz is written.
mkdir -p /work/pkg
rm -rf /work/pkg/*
cp "$tarball" /work/pkg/
cp packaging/arch/PKGBUILD /work/pkg/PKGBUILD
sum=$(sha256sum "$tarball" | cut -d' ' -f1)
# Replace the VCS source with the local tarball: the AUR package pulls the git
# tag, which does not exist in this container.
python3 - "$sum" <<'PY'
import re
import sys
path = "/work/pkg/PKGBUILD"
text = open(path).read()
text = re.sub(r'^source=.*$',
              'source=("grazraetsel-$pkgver.tar.gz")', text, count=1, flags=re.M)
text = re.sub(r'^sha256sums=.*$',
              "sha256sums=('%s')" % sys.argv[1], text, count=1, flags=re.M)
open(path, "w").write(text)
PY
chown -R builder:builder /work/pkg

echo "== makepkg =="
su builder -c 'cd /work/pkg && makepkg -f --noconfirm --nodeps --nocheck' || {
  echo "error: makepkg failed" >&2; exit 1
}

echo "== namcap =="
# Not fatal: the package ships a private FOX library and a statically linked
# AGPL MuPDF, so namcap has opinions. They are there to be read.
namcap /work/pkg/*.pkg.tar.zst || true

echo "== contents =="
bsdtar -tf /work/pkg/*.pkg.tar.zst | grep -v '/$' | head -40

mkdir -p dist
cp /work/pkg/*.pkg.tar.zst dist/
if [ -n "${HOST_UID:-}" ] && [ -n "${HOST_GID:-}" ]; then
  chown -R "$HOST_UID:$HOST_GID" /src/dist
fi
echo "== done =="
ls -l dist/*.pkg.tar.zst
