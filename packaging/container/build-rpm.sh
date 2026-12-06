#!/bin/sh
#
# Build the .rpm. Runs inside packaging/container/fedora.Dockerfile with the
# repository mounted at /src and the source tarball in /src/dist;
# scripts/build-package.sh starts it.
#
set -eu

cd /src

# Dependencies go to /deps (a named volume), never into the mounted tree: a
# CMake cache records absolute paths and would break the host build.
export MUPDF_SRC=${MUPDF_SRC:-/deps/mupdf-src}
export MUPDF_BUILD_DIR=${MUPDF_BUILD_DIR:-/deps/mupdf-build}
export FOX_BUILD_ROOT=${FOX_BUILD_ROOT:-/deps}

cleanup() {
  if [ -n "${HOST_UID:-}" ] && [ -n "${HOST_GID:-}" ]; then
    for dir in /src/build /src/dist; do
      [ -e "$dir" ] && chown -R "$HOST_UID:$HOST_GID" "$dir"
    done
  fi
}
trap cleanup EXIT INT TERM

tarball=$(ls dist/grazraetsel-*.tar.gz | head -1)
[ -f "$tarball" ] || { echo "error: no source tarball in /src/dist" >&2; exit 1; }
echo "== source: $tarball"

# rpmbuild wants its own directory layout; keep it out of the mounted tree.
top=${RPMBUILD:-/tmp/rpmbuild}
rm -rf "$top"
mkdir -p "$top"/{BUILD,RPMS,SOURCES,SPECS,SRPMS,BUILDROOT}
cp "$tarball" "$top/SOURCES/"

echo "== rpmbuild =="
rpmbuild -ba \
  --define "_topdir $top" \
  --define "_sourcedir $top/SOURCES" \
  --define "version $VERSION" \
  packaging/rpm/grazraetsel.spec

echo "== rpmlint =="
# Not fatal: the package ships a private FOX library and a statically linked
# AGPL MuPDF, so rpmlint has opinions. They are there to be read.
rpmlint -r packaging/rpm/rpmlintrc "$top"/RPMS/*/*.rpm || true

echo "== contents =="
rpm -qlp "$top"/RPMS/*/*.rpm

mkdir -p dist
cp "$top"/RPMS/*/*.rpm dist/
echo "== done =="
ls -l dist/*.rpm
