# Build image for the Arch package (PKGBUILD).
#
# Arch is where the toolchain is newest, so it doubles as the "does it still
# build at the other end of the range" check next to Ubuntu 22.04. makepkg
# refuses to run as root, so the image carries a builder user and the recipe
# uses it; the container itself still starts as root to install packages.
FROM archlinux:latest

RUN pacman -Syu --noconfirm --needed \
      base-devel \
      git \
      cmake \
      ninja \
      curl \
      xz \
      wayland \
      wayland-protocols \
      libxkbcommon \
      fontconfig \
      freetype2 \
      libjpeg-turbo \
      zlib \
      bzip2 \
      xz \
      libx11 \
      libxext \
      libxft \
      libxrender \
      libxrandr \
      libxcursor \
      libxfixes \
      libxi \
      pacman-contrib \
      namcap \
    && pacman -Scc --noconfirm

# makepkg must not run as root; everything under /work belongs to the builder.
RUN useradd --create-home --shell /bin/bash builder \
    && mkdir -p /work \
    && chown builder:builder /work

WORKDIR /src
