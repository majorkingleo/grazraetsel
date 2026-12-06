# Build image for the Fedora package.
#
# The point of a Fedora container (rather than the Ubuntu one) is the rpm
# macros: %cmake, %cmake_build and %cmake_install define the file layout for
# this distribution, including /usr/lib64. The dependencies are built from
# the source tree for the same reason as in the Debian recipe - MuPDF 1.28
# and FOX 2 are not available as RPMs here.
FROM fedora:41

RUN dnf -y install \
      @development-tools \
      gcc-c++ \
      cmake \
      ninja-build \
      rpm-build \
      rpmdevtools \
      rpmlint \
      git \
      curl \
      xz \
      which \
      wayland-devel \
      libxkbcommon-devel \
      wayland-protocols-devel \
      libX11-devel \
      libXext-devel \
      libXft-devel \
      libXrender-devel \
      libXrandr-devel \
      libXcursor-devel \
      libXfixes-devel \
      libXi-devel \
      libjpeg-turbo-devel \
      zlib-devel \
      bzip2-devel \
      xz-devel \
      freetype-devel \
      fontconfig-devel \
    && dnf clean all

WORKDIR /src

RUN cmake --version && ninja --version && g++ --version | head -1
