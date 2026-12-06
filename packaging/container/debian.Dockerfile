# Build image for the Debian/Ubuntu package.
#
# Ubuntu 22.04 on purpose: it fixes the glibc floor (2.35) and the soname set
# the .deb links against, so the package installs on anything from 22.04
# onwards. Its cmake is 3.22 (the build needs 3.20) and debhelper is 13.
#
# The dependencies (MuPDF, FOX) are *not* installed here: this application
# needs MuPDF 1.28 and distributes FOX 2, which no distribution packages, so
# packaging/container/build-deb.sh builds both from the source tree. That is
# why curl and xz-utils are part of the image.
FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential \
      cmake \
      ninja-build \
      pkg-config \
      git \
      curl \
      xz-utils \
      ca-certificates \
      debhelper \
      dpkg-dev \
      devscripts \
      fakeroot \
      lintian \
      binutils \
      file \
      libwayland-dev \
      libxkbcommon-dev \
      wayland-protocols \
      libx11-dev \
      libxext-dev \
      libxft-dev \
      libxrender-dev \
      libxrandr-dev \
      libxcursor-dev \
      libxfixes-dev \
      libxi-dev \
      libjpeg-dev \
      zlib1g-dev \
      libbz2-dev \
      liblzma-dev \
      libfreetype-dev \
      libfontconfig1-dev \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /src

# Fail early and with a clear message instead of a cmake error deep inside.
RUN cmake --version && ninja --version && g++ --version | head -1
