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
| `libgcc_s_seh-1.dll`, `libstdc++-6.dll`, `libwinpthread-1.dll` | MinGW-w64 runtime |
| `Uhrturm_Graz.ico` | icon for the desktop/start menu shortcuts |

MuPDF is linked statically. Copy the whole directory to the Windows machine
and run `grazraetsel.exe`. The executable embeds the Uhrturm icon
(`resources/grazraetsel.rc`, built with windres), so Explorer and shortcuts
show it without any setup; `resources/icons/Uhrturm_Graz.ico` is the same icon
at 16 to 256 px on a transparent background, for shortcut properties,
"Change Icon" or other tools.

`scripts/build-linux-wayland.sh` produces the native Linux build in
`build-native/`:

| File | Purpose |
| --- | --- |
| `grazraetsel` | the GUI, on FOX 2's **Wayland** platform |
| `pdfrip` | console driver, same as on Windows |
| `libFOX-2.0.so*` | FOX 2 runtime (LGPL); found through `$ORIGIN` in the rpath |
| `Uhrturm_Graz.png` | icon for the `.desktop` launchers |

MuPDF is linked statically here as well. The directory is relocatable within
a machine; "Open in viewer" hands the PDF to `xdg-open`.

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

Cross-compiled from Linux with MinGW-w64. Two vendored dependencies are built
once, in place and never committed (see `.gitignore`):

```bash
# 1. MuPDF for Windows, statically; the source tarball is downloaded into
#    extern/mupdf automatically when it is missing
scripts/build-mupdf-mingw.sh

# 2. FOX 2 DLL + import library
extern/fox-toolkit-phase2/scripts/build-fox2-mingw-cross.sh --cmake --release

# 3. The application
scripts/build-win32.sh
```

`scripts/fetch-mupdf.sh` does the download on its own (`--force` replaces an
existing tree, `MUPDF_VERSION`/`MUPDF_URL` pick another release). It is called
by both MuPDF build scripts; no manual `curl` step is needed.

Requirements: `x86_64-w64-mingw32-g++`, plus `curl` or `wget`, `tar` and the
usual build tools. Ghostscript and Poppler are only used to verify the output,
never shipped.

### Native Linux (Wayland)

The same sources build against FOX 2's Wayland platform. The dependencies are
vendored and built once, in place:

```bash
scripts/build-mupdf-linux.sh          # static MuPDF, downloads the source
extern/fox-toolkit-phase2/scripts/build-fox2-wayland.sh --release  # FOX 2 Wayland
scripts/build-linux-wayland.sh                                     # the application
```

`scripts/build-linux-wayland.sh --deps` runs the first two only when their
output is missing.

Requirements: `g++`, CMake, Ninja, `wayland-client` and `xkbcommon`
development files, `wayland-protocols`, `wayland-scanner`, and XKB data
(`xkeyboard-config`). `scripts/build-linux-wayland.sh --check` verifies them
without building. Options are `--clean`, `--debug`, `--deps`, `--check` and
`--run`; `FOX_BUILD_DIR` and `MUPDF_BUILD_DIR` override the dependency
locations.

### Binary size

The MuPDF libraries are built with `-DTOFU_CJK_EXT -DTOFU_NOTO -DTOFU_SIL`
(see the headers of `scripts/build-mupdf-*.sh`): the Base 14 PDF fonts and
DroidSansFallback stay, the per-language CJK fonts, the Noto script fonts and
Charis SIL are skipped. That takes each executable from about 40 MB to about
10 MB. Only PDFs that reference non-embedded exotic fonts are affected (they
render with fallback glyphs); grazer.at embeds its fonts. Changing the flags
needs `--clean`, because `ar` keeps members that are no longer in the object
list.

## Releasing (Windows)

```bash
scripts/release.sh --win-only --skip-test
```

The script refuses a dirty working tree, initializes nothing by itself but
stops with the right command if the FOX submodule is missing, and warns when
`VERSION.txt` has no matching `vX.Y.Z` tag. It then builds with
`scripts/build-win32.sh`, runs the Wine smoke test unless `--skip-test`, and
packages

```
dist/grazraetsel-<version>-win64/
  grazraetsel.exe, pdfrip.exe, libFOX-2.0.dll,
  libgcc_s_seh-1.dll, libstdc++-6.dll, libwinpthread-1.dll,
  Uhrturm_Graz.ico, README.md, LICENCE.txt, NOTICE.md, VERSION.txt
dist/grazraetsel-<version>-win64.zip
dist/grazraetsel-<version>-win64.zip.sha256
```

The staged executables and the FOX DLL are stripped (the DLL keeps
debug info from FOX's CMake build otherwise). Linux packaging is still open (TODO): it
needs a `.tar.gz` that keeps the `libFOX-2.0.so` symlink chain, the executable
bits and `Uhrturm_Graz.png`. MuPDF is AGPL-3.0, so publish the corresponding
source (or a written offer) with the binaries.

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
scripts/gen-version.sh  VERSION.txt + git commit -> build/version.h
src/pdfengine.{h,cpp}   MuPDF wrapper — no FOX types: open, page count,
                        keyword search, crop+scale export, preview render
src/pdfrip.cpp          console driver
src/mainwindow.{h,cpp}  FOX 2 GUI
src/main.cpp            FXApp bootstrap, theme selection
src/appicon.{h,cpp}     embedded SVG window icon (generated by reswrap)
src/desktopicon.{h,cpp} desktop/start menu shortcuts (.lnk, .desktop)
src/diag.{h,cpp}        Win32 crash handler with a symbolised stack trace
scripts/                dependency and application builds, Wine smoke tests
resources/              icon sources (SVG, ICO, .rc), screenshot
plan/                   design notes and the as-built implementation record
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
