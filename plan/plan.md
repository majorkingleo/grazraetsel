
## Requirements (author's note, verbatim)

I wan't a win32 program that extracts the riddle from an epaper.

* GUI using fox2 (already located in ../extern directory)
* cross compile it to target platform
* ../bin/crop_riddle.py alredy does the job
* but I don't want to install python on the target host
* can this be done, using the image magick library, without any extern tools?

GUI
* drag the origin pdf to the gui, or open the pdf file
* tell the pagenumber where the riddle is.
* you may also can search in the pdf because GRAZWORTRAETSEL is always the keyword.
* create a new PDF with DPY 600 ready for printing
* and open it with default PDF programm.
* or als a save option
* a default builtin FOX theme should be used.


# Plan

Goal: a Win32 program that pulls the riddle out of a grazer.at PDF and writes a
print-ready single-page PDF. No Python, no Ghostscript, no ImageMagick on the
target host. Everything linked into one native executable.

## Decisions (answers to the open questions in the original note)

1. **Not ImageMagick.** ImageMagick does not parse PDF itself. It delegates PDF
   reading to Ghostscript (`gsdll32.dll` on Windows), so "no external tools"
   does not hold with ImageMagick. Use **MuPDF** instead: one small C library
   that reads PDF, extracts text, renders pages, and writes PDF — with no
   delegate processes.
2. **MuPDF license.** MuPDF is AGPL-3.0 (or a paid commercial licence). FOX is
   LGPL. Fine for a personal tool. If you ever distribute binaries, you must
   either provide source under AGPL or buy a MuPDF licence. Flagging this now
   because it is the one real constraint on this approach.
3. **"600 DPI" applies to the preview, not the output PDF.** The existing
   `bin/crop_riddle.py` never rasterises; it rewrites the page geometry (crop
   media box, then scale to full page) so the vector text and the original
   image stay at source quality. The C++ port does the same: crop rectangle →
   full page transform. Only the on-screen preview is a raster (e.g. 150 DPI
   for speed, rendered from the same MuPDF document).
4. **FOX 2 from `extern/` is the GUI toolkit.** Cross-compile it with the
   repo's own script `extern/fox-toolkit-phase2/scripts/build-fox2-mingw-cross.sh`
   (MinGW-w64 on this Linux host). This repo keeps its own `src/` app and
   treats `extern/fox-toolkit-phase2` as a build dependency, not as a fork.
5. **Built-in FOX theme, never the desktop theme.** The requirement "a default
   builtin FOX theme should be used" is met by calling
   `app.setAllowedThemes(THEME_PRESET_CLASSIC)` before `FXApp::init()`. That
   sets `restrictThemes` so a desktop/registry theme cannot override it, and
   falls back to the classic built-in palette. Presets live in `FXTheme.h`:
   `THEME_PRESET_CLASSIC`, `_DARK`, `_BREEZE`, `_BREEZE_DARK`,
   `_BREEZE_DARK_LAYAN`, `_BONAFIDES_DARK`. Classic is the natural default.

## Library layout

```
src/
  pdfengine.{h,cpp}   # MuPDF wrapper, no FOX types: open, page count,
                      # find "GRAZWORTRAETSEL", crop+scale, write PDF,
                      # render preview pixmap
  mainwindow.{h,cpp}  # FOX GUI
  main.cpp            # FXApp bootstrap
```

Keep `pdfengine` free of FOX types so it can be unit-tested and reused from a
console mode later. The GUI is a thin layer over it.

## Core logic (port of `bin/crop_riddle.py`)

Constants taken verbatim from the Python script:

- Crop rectangle (PDF points, top-left origin):
  `x 163.8..585.9`, `y 62.1..614.7`. Source page is `606.616 x 819.214 pt`.
- Keyword: `GRAZWORTRAETSEL` (matches inside the crop rectangle).
- Default page: 46.

Steps in MuPDF:

1. `fz_open_document()` on the source PDF.
2. Page selection: user page number, or scan pages with
   `fz_search_page()` for `GRAZWORTRAETSEL`.
3. Crop: keep `RIDDLE_BOX`, clip to page bounds, apply `--pad`.
4. Output: new document, page size = source page size (or user `WxH`), then
   draw the source page into it with a clip+scale+centre transform
   (`scale = min(tw/cw, th/ch)`), same as `PDFFitPage`.
5. Save the output PDF. No rasterisation in this path.
6. Preview only: `fz_new_pixmap_from_page()` at ~150 DPI, crop to the box, and
   hand the RGBA buffer to an `FXImage` for an `FXImageView`.

## GUI (FOX 2)

- Main window with a drop target (`SEL_DND_DROP`; reference: `fox2/tests/dnd.cpp`):
  drag a PDF onto it, or use an "Open..." `FXFileDialog`.
- Page number spinner, default 46, plus a "Find GRAZWORTRAETSEL" button that
  runs the keyword scan and fills the spinner.
- Crop box override fields (x0,y0,x1,y1) and pad field, defaults from
  `RIDDLE_BOX`.
- Output page size field (`WxH` in points, default = source page size).
- Preview pane: `FXImageView` showing the cropped, scaled page.
- Two actions:
  - **Save as...** — write the output PDF.
  - **Open** — write to a temp file, then open it with the default PDF viewer.
- "Open with default program": FOX has no built-in helper, call
  `ShellExecuteW(nullptr, L"open", path, ...)` in a small `_win32` source file.
  Target is Windows-only, so no X11/Wayland fallback is needed.
- Theme: a **Theme** menu with the six built-in presets, same set and same
  mechanism as `fox2/apps/chart/chartdemo.cpp` (FOX default/classic, FOX dark,
  FOX Breeze Light, FOX Breeze Dark, FOX Breeze Dark Layan, FOX BonaFides
  Dark). `app.setAllowedThemes(THEME_PRESET_ALL, THEME_PRESET_BREEZE)` keeps
  the choice on built-in presets only; **Breeze Light is the default** for a
  fresh start, the menu selection is remembered in the FOX registry.
  `--theme NAME` overrides it for one run.

## Icon and licences

The window icon is `Uhrturm_Graz.svg` from Wikimedia Commons
("Uhrturm Graz SVG", C.Stadler/Bwag, CC BY-SA 4.0). The original, the flattened
copy the program embeds, and the attribution are in `resources/icons/`; the
full third-party notice (MuPDF AGPL, FOX LGPL, icon CC BY-SA, MinGW runtime) is
in `NOTICE.md`.

## Build

As built. Toolchain on this host: `x86_64-w64-mingw32-g++`, Ghostscript and
Poppler utils (the latter two only for verification, never shipped).

1. **FOX 2 DLL + import lib**
   `extern/fox-toolkit-phase2/scripts/build-fox2-mingw-cross.sh --cmake --release`
   → `extern/fox-toolkit-phase2/tmp/build-fox2-cross-cmake/{bin/libFOX-2.0.dll,
   lib/libFOX-2.0.dll.a,include/fxver.h}`.
2. **MuPDF**, statically, via `scripts/build-mupdf-mingw.sh`. No
   `mingw-w64-x86_64-mupdf` package exists, so it is compiled here from the
   official source tarball (the GitHub tag tarball has no `thirdparty/`).
   MuPDF bundles freetype, jbig2dec, openjpeg, zlib, lcms2, libjpeg and
   brotli, so the result has no DLL dependencies: `libmupdf.a` +
   `libmupdf-third.a` in `extern/mupdf/build/mingw/`.
3. **App**: `scripts/build-win32.sh` compiles `src/` against FOX 2 and MuPDF
   and copies the FOX runtime DLLs into `build-win32/`. No CMake — two
   g++ command lines are all this needs.
4. **Smoke test**: `scripts/wine-gui-smoke.sh` starts a private headless sway
   (Wayland + Xwayland) and runs the exe under Wine, capturing a screenshot.

See `plan/implementation-plan.md` for the exact commands, the verified
numbers and the traps encountered (page-space orientation, PDF writer flip,
clipping, `fz_search_page` semantics, FOX status line and image ownership).

## Verification

Done on the fixture `sample_data/29. November 2026.pdf`, page 46:

- Output page size `606.616 x 819.214 pt`, one page, same as
  `crop_riddle.py`.
- Raster comparison at 150 dpi: 1201 of 2 159 768 pixels differ (0.056 %,
  antialiasing only) — the crop, the scale and the centring match.
- With `--pad 3 --size 595x842` (A4): 426 pixels differ.
- Keyword search finds page 46 in about 0.7 s.
- GUI: opens the fixture from the command line, shows the cropped preview,
  fills in the page size, and the built-in classic FOX theme is active
  (`resources/screenshot-gui.png`).
- Pages whose fonts MuPDF cannot re-embed (1 and 44 in this issue) are written
  as a 600 dpi JPEG page instead of failing: 1.98 MB / 3.70 MB, visually
  identical to the Ghostscript result. The GUI reports this in the status line.

## Order of work actually followed

1. `pdfengine` + console driver, verified against `crop_riddle.py`. Two bugs
   found this way (page-space orientation, missing clip) before any GUI code
   existed.
2. Cross build of MuPDF and FOX, then `pdfrip.exe` under Wine.
3. GUI shell: open dialog, drop target, page spinner, keyword search.
4. Preview pane with fit-to-pane re-render, crop override, pad, output size.
5. Save-as, ShellExecute open, Wine smoke test, screenshot.

Closing the window is safe as well: the app stops the event loop itself
instead of using FOX's quit action, because both of FOX's own quit paths fault
on Win32 (see `plan/implementation-plan.md`, traps 9 and 10).

Still to do on the real Windows host: exercise drag and drop and
"Open in viewer" (both implemented, but not testable under Wine here).

## Notes on the linked skills

The FOX skills live in `extern/fox-toolkit-phase2/.github/skills/` and are
linked into this project via `.pi/settings.json`. Their instructions use
repo-root-relative paths (`fox2/`, `fox-1.7.95/`, `docs/`, `scripts/`,
`tools/`); when working in this repo, resolve those as
`extern/fox-toolkit-phase2/<path>`. Run `/reload` in Pi after creating
`.pi/settings.json` so the skills load.

Relevant skills here: `fox-toolkit` (FOX API and conventions), `build-win32`
(MinGW target background; its `D:\msys64` note is for the Windows box, this
host uses the `-cross` script), `test-app-widgets` (widget reference patterns),
`app-port` (only if the app is later moved into `fox2/apps/`).
