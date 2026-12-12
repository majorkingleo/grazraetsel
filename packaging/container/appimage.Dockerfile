# Build image for the AppImage.
#
# Ubuntu 22.04 for the same reason as the .deb: it fixes the glibc floor, and an
# AppImage is expected to run on anything newer. appimagetool is a tool, not a
# dependency, so it is fetched here and pinned by checksum.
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
      file \
      zsync \
      desktop-file-utils \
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

# The AppImage tooling. It is itself an AppImage, so it needs FUSE or the
# --appimage-extract trick; the build script extracts it instead.
ARG APPIMAGETOOL_URL=https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage
RUN curl -fsSL -o /opt/appimagetool.AppImage "$APPIMAGETOOL_URL" \
    && chmod +x /opt/appimagetool.AppImage \
    && cd /opt && /opt/appimagetool.AppImage --appimage-extract >/dev/null \
    && rm -f /opt/appimagetool.AppImage \
    && mv /opt/squashfs-root /opt/appimagetool

WORKDIR /src
