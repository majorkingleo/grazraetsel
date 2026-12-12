#!/usr/bin/env bash
#
# Build a distribution package in the container that matches it.
#
#   scripts/build-package.sh --target deb        # Ubuntu 22.04 -> .deb
#   scripts/build-package.sh --target rpm        # Fedora       -> .rpm
#   scripts/build-package.sh --target arch       # Arch         -> .pkg.tar.zst
#   scripts/build-package.sh --target appimage   # Ubuntu 22.04 -> .AppImage
#   scripts/build-package.sh --target win64      # Fedora       -> .zip
#   scripts/build-package.sh --target all
#
# The container definitions and the recipes they run are checked in under
# packaging/container/ and packaging/<distro>/. The repository is mounted at
# /src, so the dependency builds (MuPDF, FOX) are reused between runs, and the
# finished packages land in dist/.
#
# Options:
#   --target NAME    deb, rpm, arch or all (default: all)
#   --engine NAME    docker or podman (default: whatever is installed)
#   --no-cache       build the image without the Docker layer cache
#   --rebuild-image  rebuild the image even if it exists
#   --chroot         Arch only: build through devtools' clean chroot instead of
#                    makepkg in the container (what an AUR user runs)
#   --shell          start a shell in the container instead of building
#   -h, --help       show this help
#
# Environment:
#   ENGINE           same as --engine
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
DIST="$ROOT/dist"
CONTAINERS="$ROOT/packaging/container"
VERSION=$("$ROOT/scripts/gen-version.sh" --print)

targets=all
engine=${ENGINE:-}
no_cache=no
rebuild_image=no
shell_only=no
use_chroot=no

while [ $# -gt 0 ]; do
  case "$1" in
    --target)
      [ $# -gt 1 ] || { echo "error: --target needs a name" >&2; exit 2; }
      targets=$2; shift ;;
    --engine)
      [ $# -gt 1 ] || { echo "error: --engine needs a name" >&2; exit 2; }
      engine=$2; shift ;;
    --no-cache) no_cache=yes ;;
    --rebuild-image) rebuild_image=yes ;;
    --chroot) use_chroot=yes ;;
    --shell) shell_only=yes ;;
    -h|--help) sed -n '2,25p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown option '$1'" >&2; exit 2 ;;
  esac
  shift
done

case "$targets" in
  deb|rpm|arch|appimage|win64) target_list=("$targets") ;;
  all) target_list=(deb rpm arch appimage) ;;
  *) echo "error: --target must be deb, rpm, arch, appimage, win64 or all" >&2; exit 2 ;;
esac

if [ -z "$engine" ]; then
  for candidate in docker podman; do
    command -v "$candidate" >/dev/null 2>&1 && { engine=$candidate; break; }
  done
fi
[ -n "$engine" ] || { echo "error: neither docker nor podman found" >&2; exit 1; }
command -v "$engine" >/dev/null 2>&1 ||
  { echo "error: $engine is not on PATH" >&2; exit 1; }

echo "== GRAZWORTRÄTSEL-Ripper $VERSION ============================"
echo "   engine : $engine"
echo "   targets: ${target_list[*]}"
mkdir -p "$DIST"

# The Debian and RPM recipes want a source tarball; the AUR package is built
# from it too, so it is produced once here. git archive would skip the
# submodule, which is part of the build, hence plain tar.
make_tarball() {
  local tarball="$DIST/grazraetsel-$VERSION.tar.gz"
  # Always rewritten: a stale tarball silently builds the previous tree, which
  # is exactly the mistake this script exists to prevent.
  echo "==> writing $tarball"
  # No extern/mupdf: the recipes fetch that tarball themselves (68 MB of
  # source that no source package should carry). The FOX submodule is part of
  # the tree, so it stays in; only its build directory is dropped.
  tar -C "$ROOT" -czf "$tarball" \
      --exclude=.git --exclude=build --exclude=build-win32 \
      --exclude=build-native --exclude=build-logs --exclude=dist --exclude=tmp \
      --exclude=.pi --exclude=sample_data --exclude='extern/mupdf' \
      --exclude='extern/fox-toolkit-phase2/tmp' \
      --transform "s,^\.,grazraetsel-$VERSION," \
      -S .
}

image_name() { printf 'grazraetsel-build-%s:latest' "$1"; }

# The clean image for the install test is the one the build image starts from,
# so a package is verified against the release it was built for.
base_image() {
  local stem dockerfile
  stem=$(container_stem "$1")
  dockerfile="$CONTAINERS/$stem.Dockerfile"
  [ -f "$dockerfile" ] || dockerfile="$CONTAINERS/$stem.Containerfile"
  sed -n 's/^FROM[[:space:]]\{1,\}\([^[:space:]]*\).*/\1/p' "$dockerfile" | head -1
}

# Which container definition belongs to a target. The file is named after the
# distribution, the target after the package format.
container_stem() {
  case "$1" in
    deb) echo debian ;;
    rpm) echo fedora ;;
    arch) echo arch ;;
    appimage) echo appimage ;;
    win64) echo fedora-win64 ;;
    *) echo "$1" ;;
  esac
}

build_image() {
  local name=$1 stem dockerfile
  stem=$(container_stem "$name")
  dockerfile="$CONTAINERS/$stem.Dockerfile"
  [ -f "$dockerfile" ] || dockerfile="$CONTAINERS/$stem.Containerfile"
  [ -f "$dockerfile" ] || { echo "error: no container file for $stem" >&2; exit 1; }
  local image
  image=$(image_name "$name")
  if [ "$rebuild_image" = no ] && [ "$no_cache" = no ] &&
     "$engine" image inspect "$image" >/dev/null 2>&1; then
    echo "==> reusing image $image"
    return
  fi
  echo "==> building image $image from $(basename "$dockerfile")"
  local args=(build -t "$image" -f "$dockerfile")
  [ "$no_cache" = yes ] && args+=(--no-cache)
  "$engine" "${args[@]}" "$CONTAINERS"
}

for target in "${target_list[@]}"; do
  echo
  build_image "$target"
  # One tarball for every recipe that needs one (rpm, AUR); the Debian package
  # is native and builds from the tree.
  make_tarball
  script="$CONTAINERS/build-$target.sh"
  if [ "$use_chroot" = yes ]; then
    [ "$target" = arch ] ||
      { echo "error: --chroot only exists for Arch (devtools)" >&2; exit 1; }
    script="$CONTAINERS/build-arch-chroot.sh"
  fi
  [ -f "$script" ] || { echo "error: missing $script" >&2; exit 1; }
  if [ "$shell_only" = yes ]; then
    echo "==> shell in $(image_name "$target")"
    "$engine" run --rm -it -v "$ROOT:/src" -w /src \
      -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" -e VERSION="$VERSION" \
      --entrypoint /bin/bash "$(image_name "$target")"
    continue
  fi
  echo "==> $target"
  # The dependencies live in a named volume: the container must not write into
  # the mounted tree (absolute paths in a CMake cache would be wrong outside),
  # and rebuilding MuPDF on every package is wasted time. One volume per
  # target, because each recipe unpacks the source somewhere else and a CMake
  # cache is bound to one source path.
  "$engine" run --rm \
    -v "$ROOT:/src" -v "grazraetsel-deps-$target:/deps" -w /src \
    -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" -e VERSION="$VERSION" \
    -e MUPDF_SRC=/deps/mupdf-src -e MUPDF_BUILD_DIR=/deps/mupdf-build \
    -e FOX_BUILD_ROOT=/deps \
    "$(image_name "$target")" /bin/sh \
    "/src/packaging/container/$(basename "$script")"

  # Install the result into the plain image the build started from: the package
  # has to bring its own dependencies, which the build image would hide.
  verify="$CONTAINERS/verify-$target.sh"
  if [ -f "$verify" ]; then
    # An AppImage must also work on a distribution newer than the one it was
    # built on, so it is checked in the current LTS.
    case "$target" in
      appimage) base="ubuntu:24.04" ;;
      win64) base="" ;;   # nothing to install into; the closure script inspects the zip
      *) base=$(base_image "$target") ;;
    esac
    if [ -n "$base" ]; then
      echo "==> verifying $target in $base"
      "$engine" run --rm \
        -v "$ROOT:/src:ro" -v "$DIST:/pkg:ro" \
        "$base" /bin/sh "/src/packaging/container/verify-$target.sh" ||
        { echo "error: $target package verification failed" >&2; exit 1; }
    fi
  fi
done

echo
echo "== packages =="
ls -l "$DIST"/*.deb "$DIST"/*.rpm "$DIST"/*.pkg.tar.* 2>/dev/null || true
