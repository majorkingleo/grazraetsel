#!/bin/sh
#
# Build the .deb. Runs inside packaging/container/debian.Dockerfile with the
# repository mounted at /src; scripts/build-package.sh starts it.
#
# The tree keeps its Debian files under packaging/debian so the repository
# stays a normal CMake project; debhelper requires a debian/ directory at the
# source root, so this makes one for the duration of the build.
#
set -eu

cd /src

# Dependencies are built into /deps (a named volume), never into the mounted
# tree: a CMake cache records absolute paths and would break the host build.
export MUPDF_SRC=${MUPDF_SRC:-/deps/mupdf-src}
export MUPDF_BUILD_DIR=${MUPDF_BUILD_DIR:-/deps/mupdf-build}
export FOX_BUILD_ROOT=${FOX_BUILD_ROOT:-/deps}

cleanup() {
  rm -rf /src/debian
  # The container runs as root; hand the files we created back to the user so
  # the working tree does not end up with a root-owned build directory.
  if [ -n "${HOST_UID:-}" ] && [ -n "${HOST_GID:-}" ]; then
    for dir in /src/build /src/dist; do
      [ -e "$dir" ] && chown -R "$HOST_UID:$HOST_GID" "$dir"
    done
  fi
}
trap cleanup EXIT INT TERM

echo "== deb version =="
dpkg-parsechangelog -SVersion -l packaging/debian/changelog

echo "== dependencies (in $FOX_BUILD_ROOT) =="
scripts/fetch-mupdf.sh
scripts/build-mupdf-linux.sh
for platform in wayland x11; do
  FOX_BUILD_DIR="$FOX_BUILD_ROOT/build-fox2-$platform" \
    scripts/build-fox2.sh --platform "$platform"
done

echo "== dpkg-buildpackage =="
rm -rf debian
cp -a packaging/debian debian
dpkg-buildpackage -us -uc -b

mkdir -p dist
# dpkg-buildpackage puts the results next to the source tree, which is / here.
mv ../grazraetsel_*_*.deb ../grazraetsel_*.buildinfo dist/ 2>/dev/null || true
mv ../grazraetsel_*.changes dist/ 2>/dev/null || true

echo "== contents =="
dpkg -c dist/grazraetsel_*_*.deb | awk '{print $6}' | sed '/^$/d'

echo "== lintian =="
# Not fatal: the package ships a private FOX library and a statically linked
# AGPL MuPDF, both of which lintian has opinions about. The tags are there to
# be read, not to block a release build.
lintian --no-tag-display-limit dist/grazraetsel_*_*.deb || true

echo "== done =="
ls -l dist/*.deb
