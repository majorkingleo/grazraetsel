# GRAZWORTRÄTSEL Ripper

A native Win32 tool that extracts the weekly crossword riddle from a
*grazer.at* epaper PDF and writes a print-ready single-page PDF.

No Python, Ghostscript or ImageMagick on the target machine: PDF parsing,
text search, page cropping and PDF writing are all linked into the executable
through [MuPDF](https://mupdf.com/), with a [FOX 2](https://fox-toolkit.org/)
GUI on top.

![The application window](resources/screenshot-gui.png)

## What it does

- Open a grazer.at PDF (file dialog, command line or drag and drop).
- Pick the riddle page by number, or search for `GRAZWORTRÄTSEL`.
- Preview the cropped riddle, with adjustable crop box, padding and output
  page size (default: the source page geometry).
- Save the result as a PDF, or write it to a temp file and hand it to the
  default PDF viewer.
- Six built-in FOX themes, with Breeze Light as the default.
- **File > Create Desktop Icon** and **File > Create Start Menu Entry** write a
  shortcut to the current user's desktop or start menu. The icon is the
  `Uhrturm_Graz.ico` / `Uhrturm_Graz.png` next to the executable, so the zipped
  build directory can be used as a binary distribution.

The output stays vector: the crop is a page-geometry rewrite (clip + scale +
centre), the same operation as the original `bin/crop_riddle.py`. Pages whose
fonts MuPDF cannot re-embed are written as a 600 dpi JPEG instead of failing,
and the status line says so.

Defaults come from `bin/crop_riddle.py`:

| | |
| --- | --- |
| Crop box | x `163.8 .. 585.9`, y `62.1 .. 614.7` pt |
| Source page | `606.616 × 819.214` pt |
| Default page | 46 |
| Keyword | `GRAZWORTRAETSEL` (the PDF text uses a real `Ä`) |

## Binaries

`scripts/build-win32.sh` produces, in `build-win32/`:

| File | Purpose |
| --- | --- |
| `grazraetsel.exe` | the GUI |
| `pdfrip.exe` | console driver, useful for scripting and verification |
| `libFOX-2.0.dll` | FOX 2 runtime (LGPL) |
| the MinGW-w64 runtime DLLs the binaries import (`libgcc_s_seh-1.dll`, `libstdc++-6.dll`, `libwinpthread-1.dll`, plus `zlib1.dll`/`libjpeg-62.dll` when the MinGW sysroot provides them) | MinGW-w64 runtime |
| `Uhrturm_Graz.ico` | icon for the desktop/start menu shortcuts |

MuPDF is linked statically. Copy the whole directory to the Windows machine
and run `grazraetsel.exe`. The executable embeds the Uhrturm icon
(`resources/grazraetsel.rc`, built with windres), so Explorer and shortcuts
show it without any setup; `resources/icons/Uhrturm_Graz.ico` is the same icon
at 16 to 256 px on a transparent background, for shortcut properties,
"Change Icon" or other tools.

`scripts/build-linux.sh` builds the native Linux version through
CMake into `build/linux-cmake/`:

| Target | Purpose |
| --- | --- |
| `wayland/grazraetsel` | the GUI, on FOX 2's **Wayland** platform |
| `x11/grazraetsel` | the same GUI, on FOX 2's **X11** platform |
| `pdfrip` | console driver, same as on Windows |

MuPDF is linked statically here as well, and FOX 2 comes from the vendored
build in `extern/`. The build tree is *not* the distribution: installed files
come from the install rules, which follow the freedesktop layout:

```bash
scripts/build-linux.sh --install            # into ~/.local
scripts/build-linux.sh --install /usr/local # needs write access
./install.sh --local                        # the same, plus cache refresh
```

| Installed path | Content |
| --- | --- |
| `bin/grazraetsel` | launcher: picks the variant for the session (`GRZ_PLATFORM=wayland\|x11` overrides) |
| `lib/grazraetsel/{wayland,x11}/grazraetsel` | the two binaries, each with the FOX 2 runtime (LGPL) beside it, found through `$ORIGIN` |
| `bin/pdfrip` | console driver, platform independent |
| `share/applications/grazraetsel.desktop` | menu entry, `Exec=grazraetsel %f` |
| `share/icons/hicolor/<size>/apps/grazraetsel.png` | launcher icons, 16 to 256 px |
| `share/doc/grazraetsel/` | README, licences, version |

`scripts/linux-gui-smoke.sh` installs into a scratch prefix and starts the
launcher once on a headless sway and once on an Xvfb, capturing
`build-logs/linux-smoke/{wayland,x11}.png`.

Nothing else is written outside that prefix: "Open in viewer" exports to
`$XDG_CACHE_HOME/grazraetsel/` and the diagnostic log goes to
`$XDG_STATE_HOME/grazraetsel/`, both defaulting to `~/.cache` and
`~/.local/state`.

## Command line

```
grazraetsel.exe [file.pdf] [--theme NAME] [--quit-after-ms N]

pdfrip.exe in.pdf [page] --out out.pdf
           [--find] [--pad PT] [--size WxH] [--preview WxH] [--ppm FILE]
```

`--theme` accepts `classic`, `dark`, `breeze` (default), `breeze-dark`,
`breeze-dark-layan` or `bonafides-dark`. The choice made in the Theme menu is
remembered; `--theme` only overrides it for that run.

`pdfrip.exe --find` scans for the keyword instead of taking a page number,
`--size 595x842` gives A4, and `--ppm` writes the preview as a binary PPM.

## Building

Cross-compiled from Linux with MinGW-w64, by the same CMake build that
produces the Linux binaries — the only difference is the toolchain file and
`GRZ_PLATFORMS=win32`. Two vendored dependencies are built once, in place and
never committed (see `.gitignore`):

```bash
scripts/build-win32.sh --deps     # MuPDF, FOX 2 and the application
scripts/build-win32.sh            # rebuild the application only
scripts/build-win32.sh --check    # toolchain and dependencies only
```

`--deps` runs `scripts/build-mupdf-mingw.sh` (which downloads the MuPDF source
when it is missing; `scripts/fetch-mupdf.sh` does the download on its own,
`--force` replaces an existing tree) and `scripts/build-fox2.sh --platform
win32`. The FOX cross build generates its icon table with a `reswrap` compiled
for the build host, so no Wine and no emulator are involved.

`build-win32/` is the result of `cmake --install`: the exes, the DLLs they
import, the icon and the documentation — the portable directory that the zip
contains. Which DLLs that is depends on the MinGW installation
(`scripts/check-win32-dlls.sh` reads it from the binaries and fails the build
if something is missing).

Requirements: `x86_64-w64-mingw32-g++`, `cmake`, `ninja`, a C++ compiler for
the host, plus `curl` or `wget`, `tar` and the usual build tools. Ghostscript
and Poppler are only used to verify the output, never shipped.

### Native Linux (Wayland)

`./install.sh` builds and installs in one step:

```bash
./install.sh --local              # into ~/.local, no root
./install.sh --system             # into /usr/local, sudo for the copy only
./install.sh --prefix /opt/graz   # anywhere else
./install.sh --local --dry-run    # just print the commands
```

Options besides the target are `--deps` (build MuPDF and FOX first when they
are missing), `--clean`, `--debug`, `--no-build` and `--dry-run`;
`./install.sh --help` lists them. The build tree stays owned by the calling
user even for `--system`, only `cmake --install` is run through sudo.

The dependencies are vendored and built once, in place:

```bash
scripts/build-mupdf-linux.sh   # static MuPDF, downloads the source
scripts/build-fox2.sh          # FOX 2 Wayland, with the options below
scripts/build-fox2.sh --platform x11
scripts/build-linux.sh         # the application, both variants
```

`scripts/build-linux.sh --deps` builds whichever of the three is missing.
The script is a thin wrapper around the CMake build; the long form is

```bash
cmake -S . -B build/linux-cmake -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build/linux-cmake
cmake --install build/linux-cmake --prefix ~/.local
```

`-DGRZ_PLATFORMS` selects the FOX platforms to build (`wayland;x11` by
default, `wayland` alone for a quick iteration). `-DGRZ_DEPS` decides where
MuPDF and FOX come from. The default `auto` uses the
distribution's MuPDF when one is installed **and links** — a package can be
present and unusable, so configure compiles a two-line probe against it and
falls back to the vendored archives with a warning. `system` turns that
fallback into an error (the packaging setting), `vendored` skips the search.
FOX 2 is packaged by no distribution yet, so `auto` normally ends up vendored
for FOX. `FOX_BUILD_DIR`, `MUPDF_SRC` and `MUPDF_BUILD_DIR` point elsewhere.

Requirements: `g++`, CMake, Ninja, `wayland-client` and `xkbcommon`
development files, `wayland-protocols`, `wayland-scanner`, and XKB data
(`xkeyboard-config`). The Windows build keeps the full FOX feature set until
it is moved onto this CMake build (P8 in `docs/packaging-plan.md`). `scripts/build-linux.sh --check` verifies them
without building. Its options are `--clean`, `--debug`, `--deps`, `--check`,
`--install [PREFIX]` and `--run`.

### Binary size

FOX is built with everything this application does not use switched off
(`scripts/build-fox2.sh`): no OpenGL canvases, no JXL, TIFF, WebP or JPEG-2000
codecs, no CUPS, no test programs. That takes `libFOX-2.0.so` from 25 MB with
the optional codecs to 4.6 MB stripped, and it removes `libjxl`,
`libtiff`, `libwebp`, `libhwy`, `libbrotli*`, `libdeflate`, `libjbig`,
`libzstd`, `libGL` and `libEGL` from the dependency list. What is left is
checked after every build by `scripts/check-deps.sh`, which fails on any
direct dependency that is not in its allow-list — a library that comes back
is the thing that makes a binary run only on the distribution that built it.

Measured on this host (2026-12-06), direct dependencies:

| File | `DT_NEEDED` |
| --- | --- |
| `grazraetsel` (both variants) | 5: `libFOX-2.0`, `libstdc++`, `libm`, `libgcc_s`, `libc` |
| `libFOX-2.0.so`, Wayland | 13: `libwayland-client`, `libxkbcommon`, `libfontconfig`, `libfreetype`, `libjpeg`, `libz`, `libbz2`, `liblzma`, the C/C++ runtime |
| `libFOX-2.0.so`, X11 | 19: the same plus `libX11`, `libXext`, `libXft`, `libXrender`, `libXrandr`, `libXcursor`, `libXfixes`, `libXi` |
| `pdfrip` | 4: the C/C++ runtime only (MuPDF is static) |

`libpng` is not in that list on purpose: FOX reads PNG itself through zlib.

The MuPDF libraries are built with `-DTOFU_CJK_EXT -DTOFU_NOTO -DTOFU_SIL`
(see the headers of `scripts/build-mupdf-*.sh`): the Base 14 PDF fonts and
DroidSansFallback stay, the per-language CJK fonts, the Noto script fonts and
Charis SIL are skipped. That takes each executable from about 40 MB to about
10 MB. Only PDFs that reference non-embedded exotic fonts are affected (they
render with fallback glyphs); grazer.at embeds its fonts. Changing the flags
needs `--clean`, because `ar` keeps members that are no longer in the object
list.

## Releasing

One script, three ways to use it:

```bash
scripts/release.sh --win-only --skip-test   # the Windows zip
scripts/release.sh --linux                  # .deb, .rpm, Arch package, AppImage
scripts/release.sh --all                    # both
```

`--linux` only calls `scripts/build-package.sh --target all`: each package is
built in the container that matches it and verified by installing it there, so
there is nothing to stage by hand. Everything lands in `dist/`:

```
dist/grazraetsel-<version>-win64.zip      + .sha256
dist/grazraetsel_<version>_amd64.deb
dist/grazraetsel-<version>-1.fc41.x86_64.rpm
dist/grazraetsel-<version>-1-x86_64.pkg.tar.zst
dist/GRAZWORTRÄTSEL-Ripper-<version>-x86_64.AppImage
dist/SHA256SUMS.*
```

There is no Linux binary tarball on purpose: the packages are for installing,
the AppImage for running without installing it.

The Windows half refuses a dirty working tree, stops with the right command if
the FOX submodule is missing, and warns when `VERSION.txt` has no matching
`vX.Y.Z` tag. It builds with `scripts/build-win32.sh`, runs the Wine smoke test
unless `--skip-test`, and strips the staged executables and the FOX DLL (the
DLL keeps debug info from FOX's CMake build otherwise).

Pushing a `v*` tag makes `.github/workflows/release.yml` do the same in CI and
open a draft release with all artifacts and checksums. The packaging plan, the
open items and the traps found along the way are in
`docs/packaging-plan.md`.

MuPDF is AGPL-3.0, so publish the corresponding source (or a written offer)
with the binaries; the application source stays BSD-3-Clause and FOX stays a
replaceable shared object.

## Testing under Wine

`scripts/wine-gui-smoke.sh` starts a private headless sway (Wayland +
Xwayland), runs the GUI under Wine and captures a screenshot:

```bash
scripts/wine-gui-smoke.sh                                  # empty window
scripts/wine-gui-smoke.sh "sample_data/29. November 2026.pdf"
scripts/wine-gui-smoke.sh --stop
scripts/wine-theme-shots.sh                                # all six themes
```

The output was compared against `bin/crop_riddle.py` on
`sample_data/29. November 2026.pdf`, page 46: identical page geometry and
0.056 % differing pixels at 150 dpi (antialiasing only). Details, numbers and
the traps encountered are in `plan/implementation-plan.md`.

Known gaps on this host: drag and drop and "Open in viewer"
(`ShellExecuteW`) are implemented but could not be exercised under Wine.

## Source layout

```
VERSION.txt             application version, shown in Help > About
CMakeLists.txt          the application build (dependencies are consumed)
cmake/FindMuPDF.cmake   MuPDF finder: pkg-config, then plain search
packaging/              desktop entry, later the deb/rpm/AUR recipes
scripts/gen-version.sh  VERSION.txt + git commit -> version.h
src/pdfengine.{h,cpp}   MuPDF wrapper — no FOX types: open, page count,
                        keyword search, crop+scale export, preview render
src/pdfrip.cpp          console driver
src/mainwindow.{h,cpp}  FOX 2 GUI
src/main.cpp            FXApp bootstrap, theme selection
src/appicon.{h,cpp}     embedded SVG window icon (generated by reswrap)
src/desktopicon.{h,cpp} desktop/start menu shortcuts (.lnk; on Linux the
                        package installs the .desktop file instead)
src/diag.{h,cpp}        crash handler, log in $XDG_STATE_HOME (Win32: %TEMP%)
src/paths.{h,cpp}       XDG cache/state directories, POSIX only
scripts/                dependency builds, build wrapper, Wine smoke tests
resources/              icon sources (SVG, ICO, .rc), screenshot
plan/                   design notes and the as-built implementation record
docs/                   packaging plan
```

## Licence

The application source is licensed under the **BSD 3-Clause License**; see
`LICENCE.txt`. Bundled components have their own terms, documented in
`NOTICE.md`:

- **MuPDF 1.28** — AGPL-3.0 (or commercial). Distributing binaries under the
  AGPL means the corresponding source must be available.
- **FOX 2.0** — LGPL-3.0, shipped as a replaceable DLL.
- **Application icon** "Uhrturm Graz SVG" by C.Stadler/Bwag — CC BY-SA 4.0,
  attribution in `NOTICE.md` and `resources/icons/Uhrturm_Graz.LICENSE.md`.
- **MinGW-w64 runtime DLLs** — GCC Runtime Library Exception.
