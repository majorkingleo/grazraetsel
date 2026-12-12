# Build image for the Windows zip.
#
# Fedora and not Ubuntu/Arch: it is the only one of the three that packages the
# MinGW libraries this build wants. Arch ships five mingw packages in total (no
# zlib, no libjpeg), Ubuntu has zlib but no jpeg, Fedora has both *and* keeps
# the runtime DLLs in separate packages, which is why they are listed here
# explicitly - mingw64-gcc-c++ alone does not install libstdc++-6.dll, and
# without it the zip starts and immediately fails to load the DLLs.
#
# The mingw64 headers are 12.0.0 here, so FOX's use of the pseudo-console API
# needs the NTDDI_VERSION that cmake/toolchain-mingw-w64.cmake sets.
FROM fedora:42

RUN dnf -y install \
      git \
      cmake \
      ninja-build \
      gcc-c++ \
      zip \
      unzip \
      tar \
      xz \
      curl \
      mingw64-filesystem \
      mingw64-gcc-c++ \
      mingw64-libstdc++ \
      mingw64-libgcc \
      mingw64-zlib \
      mingw64-libjpeg-turbo \
    && dnf clean all

WORKDIR /src

RUN cmake --version && ninja --version && x86_64-w64-mingw32-g++ --version | head -1 \
    && ls /usr/x86_64-w64-mingw32/sys-root/mingw/bin/*.dll
