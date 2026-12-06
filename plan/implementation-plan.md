# Implementation notes — as built

This file started as a step-by-step plan for a small agent. It is now the
record of what was actually built, with the commands that work and the traps
that cost time. The user-facing overview is `plan/plan.md`; the code is in
`src/`.

Status: **working**. The Win32 GUI and a console driver build on this Linux
host, run under Wine, and produce output that matches `bin/crop_riddle.py`
pixel for pixel (modulo antialiasing).

## What exists

```
src/pdfengine.{h,cpp}      MuPDF wrapper: open, page count, keyword search,
                           crop+scale export, preview render. No FOX types.
src/pdfrip.cpp             console driver (verification, scripting)
src/mainwindow.{h,cpp}     FOX 2 GUI
src/main.cpp               FXApp bootstrap, built-in classic theme
VERSION.txt                    application version, shown in Help > About
scripts/gen-version.sh         VERSION.txt + commit id/date -> build/version.h
scripts/fetch-mupdf.sh         download the MuPDF source when it is missing
scripts/release.sh             Windows release archive (stripped) into dist/
scripts/build-mupdf-mingw.sh   cross-compile MuPDF -> static libs
scripts/build-win32.sh         build both exes + copy FOX runtime DLLs
scripts/build-mupdf-linux.sh   native MuPDF -> static libs (fetches source)
scripts/build-linux-wayland.sh native GUI + pdfrip against FOX 2 Wayland
scripts/make-desktop-icons.sh  SVG -> multi-size .ico and 256 px .png
src/desktopicon.{h,cpp}       desktop/start menu entries: .lnk, .desktop
resources/grazraetsel.rc       Win32 icon resource (windres in the build)
scripts/wine-gui-smoke.sh      headless sway + Wine smoke test + screenshot
resources/screenshot-gui.png   screenshot of the running app
```

Build output (`build-win32/`): `grazraetsel.exe`, `pdfrip.exe`, `libFOX-2.0.dll`,
`libgcc_s_seh-1.dll`, `libstdc++-6.dll`, `libwinpthread-1.dll`, plus
`Uhrturm_Graz.ico` for the shortcuts. `build-native/` carries the matching
`Uhrturm_Graz.png`.

## Constants (from `bin/crop_riddle.py`)

```
crop      x 163.8 .. 585.9   y 62.1 .. 614.7   (points, from the page top-left)
page      606.616 x 819.214 pt
page      46 by default
keyword   "RAZWORT"  (the PDF text has a real Ä, so never search the ASCII form)
```

## Build from scratch

### 1. MuPDF source

`scripts/fetch-mupdf.sh` downloads the official release tarball into
`extern/mupdf` when it is missing; both MuPDF build scripts call it, so a fresh
clone needs no manual step. The GitHub tag tarball is not used: it has **no**
`thirdparty/` sources (they are submodules), and the fetcher rejects an archive
without them. `--force` replaces an existing tree, `MUPDF_VERSION` /
`MUPDF_URL` select another release.

### 2. MuPDF for Windows

```bash
scripts/build-mupdf-mingw.sh          # --clean to start over
```

Produces `extern/mupdf/build/mingw/libmupdf.a` and `libmupdf-third.a`
(243 + 172 objects). Everything MuPDF needs is bundled, so there are no DLL
dependencies on the target. Both platforms build with
`-DTOFU_CJK_EXT -DTOFU_NOTO -DTOFU_SIL`: Base 14 and DroidSansFallback stay,
the per-language CJK set, Noto and Charis SIL are skipped. The embedded font
blobs were 35.9 MB of the old 39.9 MB exe; the executables are now about
10.3 MB and the sample output is byte-identical. Changing the flags requires
`--clean` (ar keeps stale members).

`OUT=build/mingw` keeps these apart from the native build in `build/release`.

Gotcha: MuPDF's `ARCH_HAS_SSE` is keyed on the MSVC macros `_M_X64`/`_M_AMD64`,
and GCC 16 for MinGW-w64 defines those. That switches on the SSE4.1 deskewer,
which then fails to compile without `-msse4.1`. The script therefore passes
`XCFLAGS=-DARCH_HAS_SSE=0`; the portable C core is used instead (deskewing is
only used by OCR, which this app does not do).

Feature switches used: `mujs=no html=no extract=no threading=no
HAVE_LIBCRYPTO=no HAVE_X11=no HAVE_GLUT=no`. Drops the JS engine, the
HTML/EPUB engine and its fonts dependencies, keeps freetype/jbig2dec/openjpeg/
zlib/lcms2/libjpeg/brotli.

### 3. FOX 2 for Windows

```bash
extern/fox-toolkit-phase2/scripts/build-fox2-mingw-cross.sh --cmake --release
```

Produces `extern/fox-toolkit-phase2/tmp/build-fox2-cross-cmake/`:

```
bin/libFOX-2.0.dll          the DLL the app needs at runtime
lib/libFOX-2.0.dll.a        the import library it links against
include/fxver.h             generated header, needed on the include path
```

### 4. The application

```bash
scripts/build-win32.sh
```

Links `-static-libgcc -static-libstdc++`, so the exes need only the FOX DLL
(plus the MinGW runtime DLLs that FOX itself pulls in) on the target.

### 5. Native Linux (Wayland)

```bash
scripts/build-mupdf-linux.sh                                  # build/linux/*.a
extern/fox-toolkit-phase2/scripts/build-fox2-wayland.sh --release
scripts/build-linux-wayland.sh                                # build-native/
```

`build-linux-wayland.sh --deps` builds the two missing dependencies itself,
`--check` verifies the toolchain, `--clean` starts over. The platform libraries
come from the build's `fox-config` (which FOX writes without the executable
bit, so the script calls it through `sh`). `libFOX-2.0.so*` is copied next to
the binaries and found through `-Wl,-rpath,'$ORIGIN'`, so `build-native/` can
be moved as a whole.

The only source seam is "Open in viewer": `shellOpen()` now runs `xdg-open`
in a double fork on non-Win32 (the Windows branch keeps `ShellExecuteW`). The
crash handler in `diag.cpp` already had `#ifdef WIN32` around everything
Win32-specific and prints to stderr otherwise.

Verified on this host (FOX 2 Wayland, headless weston):

- `build-native/pdfrip … --find --out` produces the same page geometry as
  the Win32 build (606.616 × 819.214 pt, page 46).
- `build-native/grazraetsel "sample_data/29. November 2026.pdf"
  --quit-after-ms 2500` in headless weston dumps a frame with the preview,
  the crop fields and Breeze Light applied (screenshot seen, not committed).

## Desktop and start menu entries

File > Create Desktop Icon and File > Create Start Menu Entry call
`src/desktopicon.cpp`. Windows writes a `.lnk` with `IShellLinkW` +
`IPersistFile::Save` into `FOLDERID_Desktop` / `FOLDERID_Programs`; Linux writes
the same `.desktop` body into `xdg-user-dir DESKTOP` (mode 0755, gio
`metadata::trusted`) or `$XDG_DATA_HOME/applications` (mode 0644).

The icon is looked up next to the executable: `Uhrturm_Graz.ico` on Windows
(falling back to the exe's embedded resource), `Uhrturm_Graz.png` on Linux. Both
build scripts copy the file into their output directory, which is what makes a
zipped `build-win32/` or `build-native/` work as a binary distribution. The
launcher gets `Exec="<absolute exe>" %f`, so dropping a PDF onto it opens that
file.

Verified end to end: native GUI under headless sway with `wlxinject` created
`~/Desktop/GRAZWORTRÄTSEL-Ripper.desktop` (0755) and
`~/.local/share/applications/GRAZWORTRÄTSEL-Ripper.desktop` (0644), both passing
`desktop-file-validate`; the Win32 build under Wine (fresh prefix, `.ico` next
to the exe) created both `.lnk` files with the right working directory, icon
path and icon index.

## Verification

Reference output:

```bash
python3 bin/crop_riddle.py "sample_data/29. November 2026.pdf" -p 46 -o /tmp/py.pdf
wine build-win32/pdfrip.exe "Z:\\...\\29. November 2026.pdf" 46 --out 'Z:\tmp\cpp.pdf'
pdftoppm -r 150 -png -singlefile /tmp/py.pdf  /tmp/py
pdftoppm -r 150 -png -singlefile /tmp/cpp.pdf /tmp/cpp
compare -metric AE /tmp/py.png /tmp/cpp.png null:
```

Results on the fixture (`sample_data/29. November 2026.pdf`):

| check | result |
| --- | --- |
| page geometry | both `606.616 x 819.214 pt`, 1 page |
| raster difference | `1201` of 2 159 768 pixels (0.056 %, antialiasing only) |
| `--find` | `found "GRAZWORTRÄTSEL" on page 46`, 0.7 s |
| `--pad 3 --size 595x842` | 426 pixels differ from the Python run |
| page 44 (font fallback) | 600 dpi raster, 1.98 MB, RMSE 0.15 vs Ghostscript |
| page 1 (font fallback) | 600 dpi raster, 3.70 MB |
| page 46 output size | 628 KB, vector |
| Wine GUI | window opens, classic FOX look, preview correct |

GUI smoke test (private headless sway + Wine, screenshot into
`tmp/sway-wine/shot-gui.png`):

```bash
scripts/wine-gui-smoke.sh                              # empty window
scripts/wine-gui-smoke.sh "sample_data/29. November 2026.pdf"
scripts/wine-gui-smoke.sh --stop
```

## Traps that cost time (do not repeat)

1. **MuPDF page space is y-down with the origin at the displayed top-left.**
   The crop rectangle from the Python script can be used unchanged; do *not*
   convert `y` to a bottom-left origin. The only adjustment is adding
   `fz_bound_page()`'s origin.
2. **The PDF writer flips the page.** `pdf_page_write()` uses
   `{1,0,0,-1,-x0,y1}`, so a matrix handed to `fz_run_page()` is composed *after*
   that flip. Verify with the emitted content stream (`/Contents` object), not
   by guessing.
3. **`fz_concat(a,b)` applies `a` first, then `b`** (row-vector convention), so
   the order for "move crop corner to origin, scale, place on page" is
   `concat(translate(-x0,-y0), concat(scale, translate(ox,oy)))`.
4. **Content is not clipped by the page box.** Clipping needs an explicit
   `fz_clip_path()` around the placed crop rectangle, followed by
   `fz_pop_clip()`; otherwise neighbouring page content shows up next to the
   crop.
5. **`fz_new_pixmap_from_page()` sizes the pixmap to the whole page**, so a
   preview needs `fz_new_pixmap_with_bbox()` plus `fz_new_draw_device()`; the
   pixmap bounds then clip the render.
6. **`fz_fill_image()` maps the image's *unit square*, not its pixel grid.**
   The matrix has to scale `(0,0)-(1,1)` onto the placed rectangle
   (`fz_scale(w_pt, h_pt)`), otherwise a 3518 px wide image is drawn 0.17 pt
   wide and the page looks empty. This cost the most time in the raster
   fallback; the symptom is a blank page with a perfectly correct looking
   content stream.
6. **`fz_search_page()` returns the number of quads written**, which is 0 when
   `hit_max` is 0 — it looks like "not found". Use `fz_search_page_cb()` and
   return 1 from the callback (search stops at the first hit).
7. **MuPDF cannot re-embed every font.** Some epaper pages (1 and 44 in the
   fixture) contain fonts that `pdf_font_writing_supported()` rejects, and
   `pdf_add_substitute_font()` is unimplemented in 1.28.6, so the vector
   export throws. `PdfEngine::exportPdf()` therefore falls back to a 600 dpi
   JPEG (quality 90) of the crop; `ExportInfo::rasterised` reports it and the
   GUI writes it into the status line. Page 46 (the riddle) stays vector.
8. **MuPDF's exceptions use `longjmp`.** No C++ objects may live across
   `fz_try()`; declare every pointer/float before it and mark it `fz_var()`.
   GCC's `-Wclobbered` finds most of these.
9. **The theme choice has to be flushed by hand.** This program stops the
   event loop itself and never destroys `FXApp`, so the registry write that
   `FXApp::exit()` would perform never happens: `reg().write()` after
   `writeStringEntry()`. On Wine the "registry" is
   `AppData/Roaming/<vendor>/<app>.ini`.
10. **Closing the window crashed the app.** Two separate FOX/Win32 traps:
   - `FXApp::onCmdQuit()` (what `FXApp::ID_QUIT` reaches) calls the C runtime's
     `exit()`, skipping every destructor while objects are still alive.
     `FXApp::exit()` instead closes the display and then the `FXApp`
     destructor closes it a second time. Both fault. The app now handles
     `SEL_CLOSE`/its own Quit menu entry and calls `FXApp::stop()`, which only
     leaves the event loop.
   - `FXApp::~FXApp()` closes the display *before* destroying the remaining
     windows; the window destruction then dereferences the null display
     (`FXHash` lookup, fault address 0xF) and dies. The `FXApp` object is
     therefore heap-allocated and intentionally leaked; the process exit
     reclaims it. FOX's own examples never hit the destructor for the same
     reason.
   Diagnosing this needed `SetUnhandledExceptionFilter` + `RtlCaptureStackBackTrace`
   in `src/diag.cpp`: the log then names the module and offset of every frame.
11. **One C++ runtime, not two.** Linking the exe with `-static-libstdc++`
   while `libFOX-2.0.dll` imports `libstdc++-6.dll` puts two C++ runtimes in
   one process. Link dynamically (the build script ships the DLLs).
12. **FOX specifics that bite:**
   - `FXStatusLine::onUpdate()` resets the visible text to the "normal" text on
     every GUI update: use `setNormalText()`, not just `setText()`.
   - `FXImageView` does **not** own its image; delete the previous `FXImage`
     yourself.
   - `FXSplitter` sizes panes from the children's creation-time widths, which
     collapsed the preview to zero width here; a plain `FXHorizontalFrame` with
     `LAYOUT_FIX_WIDTH` on the side panel is predictable.
   - `FXIMPLEMENT` instantiates a default constructor: it must exist (even if
     empty) or the link fails.
   - `FXString::mid()` takes two arguments in FOX 2.
   - FOX throws `FXWindowException` on resource errors, and the Windows runtime
     prints only the type name; catch `FXException` in `main()` and print
     `what()`.

## Application icon

`resources/icons/Uhrturm_Graz.svg` is the original Commons file, kept unchanged
for the licence; `Uhrturm_Graz-plain.svg` is the same drawing flattened by
`rsvg-convert` into a single `<path>`. `scripts/make-appicon.sh` embeds the
flattened file through FOX `reswrap` into `src/appicon.cpp`, and the window
creates two `FXSVGIcon`s (64 px window icon, 32 px mini icon) from it.

Why the extra flattened file: FOX's FXSVGIcon uses nanosvg, which could not
parse the Inkscape original (all its `sodipodi:`/`inkscape:` elements), so the
icon silently stayed empty. The flattened copy loads fine and, because it stays
vector, FOX rasterises a sharp copy at any DPI.

Two related findings while wiring this up:

- this FOX build has **no zlib**, so `FXPNGImage`/`FXJPEGImage::supported` are
  false: a PNG icon cannot be loaded and `savePixels` writes nothing. The SVG
  path avoids the codecs entirely.
- `FXImage::create()` drops the client-side pixels unless `IMAGE_KEEP` is set,
  so anything that inspects an icon's pixels has to run before `create()`.

Attribution and licence (CC BY-SA 4.0, attribution required) are in `NOTICE.md`
and `resources/icons/Uhrturm_Graz.LICENSE.md`, and in the About box.

## Command line

```
grazraetsel.exe [file.pdf] [--theme NAME] [--quit-after-ms N]
pdfrip.exe in.pdf [page] --out out.pdf
           [--find] [--pad PT] [--size WxH] [--preview WxH] [--ppm FILE]
```

`--theme` takes `classic`, `dark`, `breeze` (default), `breeze-dark`,
`breeze-dark-layan` or `bonafides-dark`; `scripts/wine-theme-shots.sh`
screenshots all six.

## Still open

- Drag and drop is implemented (`SEL_DND_DROP`, uri-list) and verified on
  Linux/Wayland against an external uri-list source; it could not be
  exercised under Wine, test it on the real Windows host.
- "Open in viewer" uses `ShellExecuteW(nullptr, L"open", ...)`; also untested on
  a real Windows installation.
- Saving keeps the output vector. If a rasterised 600 DPI page is ever wanted,
  `PdfEngine` needs an option to render instead of embedding.
