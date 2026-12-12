#
# RPM spec for GRAZWORTRÄTSEL-Ripper.
#
# Build with scripts/build-package.sh --target rpm, which unpacks the source
# tarball that scripts/build-package.sh --target rpm writes into dist/ and sets
# _sourcedir accordingly. Building by hand:
#
#   rpmbuild -ba --define "_sourcedir $PWD/dist" packaging/rpm/grazraetsel.spec
#
# The two dependencies are not available as RPMs: Fedora ships MuPDF 1.24 and
# this application needs 1.28, and FOX 2 is packaged by nobody. %build builds
# both from the source tree, so the build needs network access for the MuPDF
# tarball. That makes this a release recipe for our own container, not
# something for Fedora's repositories.
#
# The binaries are AGPL-3.0-or-later because MuPDF is linked statically, even
# though the application source is BSD-3-Clause.

%global debug_package %{nil}

Name:           grazraetsel
Version:        1.1.0
Release:        1%{?dist}
Summary:        Extract the weekly crossword riddle from a grazer.at epaper PDF

License:        AGPL-3.0-or-later AND BSD-3-Clause AND LGPL-3.0-or-later AND CC-BY-SA-4.0
URL:            https://github.com/majorkingleo/grazraetsel
Source0:        %{name}-%{version}.tar.gz

BuildRequires:  gcc-c++
BuildRequires:  cmake
BuildRequires:  ninja-build
BuildRequires:  git
BuildRequires:  curl
BuildRequires:  xz
BuildRequires:  wayland-devel
BuildRequires:  libxkbcommon-devel
BuildRequires:  wayland-protocols-devel
BuildRequires:  libX11-devel
BuildRequires:  libXext-devel
BuildRequires:  libXft-devel
BuildRequires:  libXrender-devel
BuildRequires:  libXrandr-devel
BuildRequires:  libXcursor-devel
BuildRequires:  libXfixes-devel
BuildRequires:  libXi-devel
BuildRequires:  libjpeg-turbo-devel
BuildRequires:  zlib-devel
BuildRequires:  bzip2-devel
BuildRequires:  xz-devel
BuildRequires:  freetype-devel
BuildRequires:  fontconfig-devel

%description
Writes a print-ready single page PDF with the Grazworträtsel cropped out of
the weekly grazer.at epaper issue. The page is picked by number or found by
searching the text for the keyword, the crop box, padding and output page size
can be adjusted, and the result stays vector because the crop is a page
geometry rewrite rather than a rasterisation.

PDF parsing, text search and PDF writing are linked in through MuPDF, so no
Python, Ghostscript or ImageMagick is needed at run time. The GUI is a FOX 2
application; both variants (Wayland and X11) are shipped and picked by the
session type.

%prep
%setup -q

%build
# Dependencies into the build root, never into the tree: a CMake cache records
# absolute source paths, so the mounted source must stay untouched. The paths
# can be preset from the environment (scripts/build-package.sh points them at a
# volume that survives between builds); fetch-mupdf.sh creates the source
# directory itself, so it must not exist yet.
export MUPDF_SRC="${MUPDF_SRC:-%{_builddir}/%{name}-%{version}-deps/mupdf-src}"
export MUPDF_BUILD_DIR="${MUPDF_BUILD_DIR:-%{_builddir}/%{name}-%{version}-deps/mupdf-build}"
export FOX_BUILD_ROOT="${FOX_BUILD_ROOT:-%{_builddir}/%{name}-%{version}-deps}"
%{__mkdir_p} "$FOX_BUILD_ROOT"
scripts/fetch-mupdf.sh
scripts/build-mupdf-linux.sh
for platform in wayland x11; do
  FOX_BUILD_DIR="$FOX_BUILD_ROOT/build-fox2-$platform" \
    scripts/build-fox2.sh --platform "$platform"
done

%cmake \
  -DGRZ_DEPS=vendored \
  -DGRZ_PLATFORMS="wayland;x11" \
  -DGRZ_STRIP=ON \
  -DMUPDF_SRC="$MUPDF_SRC" \
  -DMUPDF_BUILD_DIR="$MUPDF_BUILD_DIR" \
  -DFOX_BUILD_ROOT="$FOX_BUILD_ROOT"
%cmake_build

# The dependency list is part of what makes the binary portable.
BUILD_DIR=%{_vpath_builddir} scripts/check-deps.sh

%install
%cmake_install

%files
# The CMake install rules put README.md, LICENCE.txt, NOTICE.md and
# VERSION.txt into /usr/share/doc/grazraetsel; list them as they are installed
# instead of letting %doc copy them a second time.
%doc /usr/share/doc/grazraetsel/README.md
%doc /usr/share/doc/grazraetsel/NOTICE.md
%doc /usr/share/doc/grazraetsel/VERSION.txt
%license /usr/share/doc/grazraetsel/LICENCE.txt
%{_bindir}/grazraetsel
%{_bindir}/pdfrip
%{_libdir}/grazraetsel
%{_datadir}/applications/grazraetsel.desktop
%{_datadir}/icons/hicolor/*/apps/grazraetsel.png

%changelog
* Sun Dec 13 2026 Martin Oberzalek <kingleo@gmx.at> - 1.1.0-1
- Packaging for deb, rpm, Arch and AppImage, CI release pipeline
- Windows build moved to the shared CMake build
- Wayland and X11 variants behind a launcher
- FOX built without OpenGL, JXL/TIFF/WebP/JP2 and CUPS

* Sun Dec 06 2026 Martin Oberzalek <kingleo@gmx.at> - 1.0.0-1
- Initial package
