# Linux packaging plan

Status: **implemented** for P1 to P7, with the open items listed at the end of
§11. Everything below was measured on the machine described in §0, except the
CI workflow, which has not run yet.

This document replaces the "Linux packaging is still open (TODO)" note in
`README.md` and in `scripts/release.sh`.

Goal: ship the application to Linux users through the channels they already
use — `.deb`, `.rpm`, an AUR `PKGBUILD` and (option) an AppImage — from one
build system, one source tree, reproducibly, and on both Wayland and X11
sessions.

Non-goals:

- **No binary `.tar.gz` release.** Distributions get packages, not archives.
  The Windows zip stays as it is.
- No snap. Flatpak is compared with AppImage in §8 and is **not** part of the
  first release: for this application it costs more than it buys (§8.3).
- No Windows change: `scripts/build-win32.sh` and `scripts/release.sh
  --win-only` keep working untouched. Moving Win32 onto the new CMake build
  is a later, separate phase (see P8).

## 0. Why this is needed (measured 2026-12-06, CachyOS, glibc 2.44)

The current `build-native/` output cannot be shipped to anyone:

| Evidence | Consequence |
| --- | --- |
| `grazraetsel` and `libFOX-2.0.so.2.0.0` need `GLIBC_2.44` | Ubuntu 24.04 is 2.39, Debian 12 is 2.36, Ubuntu 22.04 is 2.35: the binary does not even start |
| `libjxl.so.0.13`, `libtiff.so.6`, `libjpeg.so.8`, `libwebp.so.7` | sonames only Arch ships in these versions; Ubuntu 24.04 has `libjxl.so.0.8` |
| `libGL`, `libEGL`, `libwayland-egl` | GL is only used by `FXGLCanvas`, which this application never creates |
| `FOX_PLATFORM=wayland` (single value per build) | on an X11 session the GUI cannot start at all |

So the plan is, in this order: a real build system → prune the dependency set
→ build two platform variants behind a dispatcher → package.

## 1. Decisions

| # | Decision | Rationale |
| --- | --- | --- |
| D1 | **CMake** at the repository root, `GNUInstallDirs`, full `install()` rules. No autotools. | FOX 2 is CMake and MuPDF is a hand-written `Makefile` with `OUT=`/`have_x11=` variables: `configure.ac` would only be an adapter. debhelper (`--buildsystem=cmake`), rpm (`%cmake`/`%cmake_build`/`%cmake_install`) and `PKGBUILD` all support CMake natively. `DESTDIR`, `--prefix`, `-j`, out-of-tree builds come for free. No `configure` shim wrapper — it confuses debhelper. |
| D2 | **Disable every FOX feature this app does not use.** | Removes `libjxl`, `libtiff`, `libwebp`, `libcups`, `libGL`, `libEGL`, `libwayland-egl` from the dependency set; shrinks build deps in every recipe. |
| D3 | **Two FOX builds (wayland + x11) and a dispatcher** at install time. | `FOX_PLATFORM` is compile-time. One binary cannot serve both session types, and "runs on Linux" must not silently mean "runs on Wayland sessions only". |
| D4 | **No binary tarball.** | Package formats only. The AUR source `PKGBUILD` uses `git+… #tag=vX.Y.Z` with `submodules=1`; GitHub's auto tarballs do not contain submodules, so no archive has to be produced by hand. |
| D9 | **Release tags are `vX.Y.Z`.** | Three things depend on that name: `packaging/arch/PKGBUILD` (`#tag=v$pkgver`), the CI trigger (`tags: v*`) and the precondition check in `scripts/release.sh`. A bare `1.0.0` tag builds locally and reaches neither the AUR package nor CI. The tag has to be pushed - both clone from GitHub. |
| D5 | **In-app "Create Desktop Icon"/"Create Start Menu Entry" stays Windows-only.** On Linux the desktop entry and icons are installed by the package; the application installs nothing. | Under a package (and later under AppImage) an absolute path written by the app is wrong or stale. Deletes `desktopicon.cpp`'s non-Win32 half instead of maintaining it. |
| D6 | Private FOX and the two variants in `<libdir>/grazraetsel/<platform>/`, `RPATH=$ORIGIN`. | FOX 2 is packaged by no distribution (Debian ships FOX 1.6), so every package must carry it. A private dir avoids a clash with a future system FOX, keeps the two platform builds apart (same soname `libFOX-2.0.so.0`), and satisfies LGPL-3 replaceability because it stays a shared object. `<libdir>` and not `/usr/libexec`: Arch's namcap rejects ELF files outside `/usr/bin`, `/usr/lib`, `/usr/share`, while Debian, Fedora and Arch all accept private libraries under `/usr/lib/<package>`. |
| D7 | Build packages inside the oldest supported distro container. | Sets the glibc floor (Ubuntu 22.04 → glibc 2.35) and gives the exact sonames the package will link. This is the only way the `.deb` is installable everywhere current. |
| D8 | **Files the app writes go to XDG locations, not `/tmp`.** Export for "Open in viewer" → `$XDG_CACHE_HOME/grazraetsel/`, log → `$XDG_STATE_HOME/grazraetsel/`. | `/tmp` is private to a Flatpak/snap sandbox, so the host PDF viewer could never open the exported file; `/tmp` is also cleared on boot, which loses the log exactly when it is needed. Doing this in P1 costs a helper file; doing it after the release means changing behaviour users have seen. Windows keeps `%TEMP%` (the zip is a plain directory, no sandbox). |

## 2. Build system

Root `CMakeLists.txt`, plus `cmake/FindMuPDF.cmake`.

```bash
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX=/usr -DGRZ_DEPS=system
cmake --build build -j"$(nproc)"
DESTDIR="$pkgdir" cmake --install build
```

Options:

| Option | Default | Meaning |
| --- | --- | --- |
| `GRZ_DEPS` | `auto` | `auto`: use the distribution's MuPDF when it is installed **and links** (configure compiles a probe against it), FOX 2 via `pkg-config fox-2.0` when present, vendored otherwise; `system`: the same, but a missing or unlinkable dependency is an error (the packaging setting); `vendored`: consume the two build trees only, no search. |
| `GRZ_PLATFORM` | `wayland` | The single FOX platform this configure run builds. P3 turns it into the list `GRZ_PLATFORMS=wayland;x11`. |
| `GRZ_PORTABLE` | `OFF` | `ON` sets `RPATH=$ORIGIN` and skips the dispatcher (self-contained directory, used for AppImage). |
| `GRZ_STRIP` | `ON` | strip the binaries in `Release` builds. |
| `MUPDF_SRC`, `MUPDF_BUILD_DIR`, `FOX_BUILD_DIR` | `extern/…` | vendor tree locations; the same variables the shell scripts already use. |

Notes:

- FOX installs `fox-2.0.pc` and `fox-config`, but **no CMake package config**,
  so `find_package(FOX)` is not possible — use `pkg_check_modules(FOX fox-2.0)`.
- **MuPDF ships no CMake config either**, hence `cmake/FindMuPDF.cmake`:
  pkg-config first, then `find_path mupdf/fitz.h` + `find_library mupdf`, with
  the version read from `mupdf/fitz/version.h` when pkg-config is silent.
  Vendored builds preset `MuPDF_LIBRARY`/`MuPDF_THIRD_LIBRARY` to the static
  archives, exactly like `scripts/build-mupdf-linux.sh` produces them.
- The dependency scripts stay authoritative: CMake **consumes** their output
  and reports the exact command when something is missing. No
  `ExternalProject`, no download, no configure-time sub-build — the two
  chicken-and-egg problems (FOX's `fox-config` is generated during its own
  configure, MuPDF's `OUT=` layout is not a CMake tree) simply do not arise.
- `version.h`: `scripts/gen-version.sh` stays the single generator, wired as
  `add_custom_command(OUTPUT ${CMAKE_BINARY_DIR}/version.h …)`. Add
  `SOURCE_DATE_EPOCH` support for `APP_GIT_DATE` so `.deb`/`.rpm` builds stay
  reproducible when built from a VCS checkout.

Trap found while implementing (2026-12-06): on Arch, `libmupdf.so.28.7` is
installed and unusable — a `libcmark-gfm` upgrade left `cmark_*` undefined, so
every link against it fails. A plain `find_package` cannot see that, only the
link can. `GRZ_DEPS=auto` therefore runs
`check_cxx_source_compiles()` against the found MuPDF (the probe creates and
drops a `fz_context`, so the real symbols have to resolve) and falls back to
the vendored archives with a warning when the probe fails; `GRZ_DEPS=system`
makes the same condition a fatal error. The probe is re-run on every configure
instead of being cached, because its answer belongs to one particular library:
a repaired package, or a switch to the vendored archives, would otherwise keep
the old verdict.

## 3. Dependency pruning (D2)

FOX side, passed to every FOX build:

```
-DFOX_BUILD_TESTS=OFF
-DFOX_WITH_OPENGL=OFF     # GL is only used by FXGLCanvas (HAVE_EGL_H guards)
-DFOX_WITH_JXL=OFF
-DFOX_WITH_TIFF=OFF
-DFOX_WITH_WEBP=OFF
-DFOX_WITH_JP2=OFF        # already OFF upstream
-DFOX_WITH_CUPS=OFF
-DFOX_STRIP=ON
```

Kept on purpose: `JPEG`, `ZLIB`, `BZ2LIB`, `LZMA` (image/stream codecs FOX
expects to have), and FreeType + fontconfig — the Wayland backend has no
server-side fonts and X11 uses Xft, so glyph rendering depends on them.

MuPDF side: unchanged, the existing flags in `scripts/build-mupdf-linux.sh`
are already minimal (`mujs=no html=no extract=no HAVE_LIBCRYPTO=no
HAVE_X11=no HAVE_GLUT=no`, `TOFU_*` font trimming).

The contract is the set of **direct** dependencies (`DT_NEEDED`), not the
transitive `ldd` closure: what FreeType, fontconfig or `libwayland-client`
pull in is a property of the distribution's build of them (Arch's FreeType
links brotli, Debian's does not) and is not ours to control. Measured after
the change (2026-12-06):

```
grazraetsel        libFOX-2.0.so.0 libstdc++ libm libgcc_s libc
libFOX-2.0.so      libwayland-client libxkbcommon libfontconfig libfreetype
                   libjpeg libz libbz2 liblzma libstdc++ libm libmvec
                   libgcc_s libc
pdfrip             libstdc++ libm libgcc_s libc            (MuPDF is static)
[+ libX11 libXext libXft libXrender libXrandr libXcursor libXfixes libXi
   for the x11 FOX build]
```

`libpng` is not needed: FOX reads PNG itself through zlib. Anything else — in
particular `libjxl`, `libtiff`, `libwebp`, `libGL*`, `libEGL`,
`libwayland-egl` — is a regression, and `scripts/check-deps.sh` fails the
build for it (it runs at the end of `scripts/build-linux.sh`).

## 4. Two platform variants + dispatcher (D3)

Install layout:

```
/usr/bin/grazraetsel                        POSIX sh dispatcher
/usr/bin/pdfrip                             console driver, platform independent
/usr/lib/grazraetsel/wayland/grazraetsel       RPATH=$ORIGIN
/usr/lib/grazraetsel/wayland/libFOX-2.0.so.0*
/usr/lib/grazraetsel/x11/grazraetsel           RPATH=$ORIGIN
/usr/lib/grazraetsel/x11/libFOX-2.0.so.0*
/usr/share/applications/grazraetsel.desktop  Exec=grazraetsel %f
/usr/share/icons/hicolor/{16,22,24,32,48,64,128,256}x*/apps/grazraetsel.png
/usr/share/doc/grazraetsel/{README.md,LICENCE.txt,NOTICE.md}
```

Each platform directory is fully self-contained (binary + FOX), so `$ORIGIN`
alone resolves everything, no `RPATH` to any system path, and the same tree
is directly usable as an AppImage payload.

Dispatcher behaviour (`/usr/bin/grazraetsel`):

1. `GRZ_PLATFORM=wayland|x11` forces a variant; anything else means auto.
2. Auto: use `wayland` when `WAYLAND_DISPLAY` names an existing socket
   (`$WAYLAND_DISPLAY` absolute, or `$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY`
   tested with `-S` — the variable alone is often stale), else `x11` when
   `DISPLAY` is set.
3. If the selected variant is missing but the other exists, run the other and
   print one line to stderr naming the missing package.
4. If neither applies, exit 1 with a message listing both variables — no
   silent no-op.
5. `exec` with `"$@"`: no extra process, argv and signals unchanged, drag and
   drop and terminal use are unaffected.

Packaging: one `grazraetsel` package containing both variants first (simple,
works everywhere). If the size hurts, split into `grazraetsel` +
`grazraetsel-wayland` / `grazraetsel-x11` with `Recommends:`/`Suggests:` — the
dispatcher already copes with a missing variant, so the split is a
packaging-only change.

Alternative rejected: one binary `dlopen`ing both FOX libraries — identical
soname, duplicate global symbols, no gain over a 20-line shell script.

## 5. Desktop entry and the in-app shortcut feature (D5)

- The package installs `packaging/grazraetsel.desktop` with
  `Exec=grazraetsel %f`, `Icon=grazraetsel`, `MimeType=application/pdf;`,
  `Categories=Graphics;`, `Terminal=false`.
- **`Icon`, the desktop file name and the window's app_id must agree.**
  FOX passes `FXApp::getAppName()` to `xdg_toplevel_set_app_id()`
  (`lib/FXTopWindow_wayland.cpp`) and uses it for the X11 `WM_CLASS`, so
  `APP_NAME` in `src/main.cpp` is the technical identity: it is now
  `grazraetsel`, the stem of `grazraetsel.desktop`, with `StartupWMClass` as
  the second half of the same rule. This is what made KDE show a generic icon:
  the app_id used to be `RiddleRipper` while the launcher was
  `grazraetsel.desktop`, and Plasma has no way to pair the two.
- The icon ships as the whole `resources/icons/hicolor/` tree (16, 24, 32, 48,
  64, 128, 256 px, generated by `scripts/make-desktop-icons.sh`), not as a
  single 256 px PNG: a menu that asks for 32 px should not have to rescale.
- `src/desktopicon.cpp`: keep only the `#ifdef WIN32` half; drop the
  `xdg-user-dir`, XDG-desktop and `gio set … trusted` code. Same for the
  File-menu items in `src/mainwindow.cpp` (`#ifdef WIN32`).
- Consequence to document: on Linux the menu entry comes with the package,
  and there is no "put an icon on my desktop" action. `README.md` says so.
- `Uhrturm_Graz.png` stays in `resources/icons/` as the icon source for the
  hicolor sizes; the binary no longer needs a file next to itself on Linux.

## 6. Runtime file locations (D8)

Everything the application writes today is either in `%TEMP%`/`/tmp`
(`src/mainwindow.cpp:onOpenViewer` exports `grazraetsel-pN-SERIAL.pdf`,
`src/diag.cpp` writes `/tmp/grazraetsel.log`) or, on the Windows side, next to
the executable. For packaged deployments the POSIX half moves to the
directories the freedesktop spec defines for exactly this purpose:

| Purpose | Path | Notes |
| --- | --- | --- |
| Exported PDF for "Open in viewer" | `$XDG_CACHE_HOME/grazraetsel/grazraetsel-p<page>-<pid>-<serial>.pdf`, default `~/.cache/grazraetsel/` | Cache is disposable by definition, so a stale file is not a bug. Must stay **inside `$HOME`** so a sandboxed app and the host viewer both see it. |
| Diagnostic log | `$XDG_STATE_HOME/grazraetsel/grazraetsel.log`, default `~/.local/state/grazraetsel/` | Survives a reboot, which `/tmp` does not — the log exists to explain a crash after the fact. |
| Theme selection | unchanged: FOX `FXRegistry` → `$XDG_CONFIG_HOME/fox.rc` (verified in `lib/FXRegistry.cpp`) | already correct for packaging, nothing to do |

Rules for the helper (`src/paths.{h,cpp}`, POSIX only, no FOX types so the
console driver can use it):

- Honour `XDG_CACHE_HOME` / `XDG_STATE_HOME` only when the value is an
  absolute path, as the spec requires; otherwise fall back to the `$HOME`
  default.
- Create the directory on demand with mode `0700`; if that fails, fall back to
  `FXSystem::getTempDirectory()` instead of failing the export.
- If `$HOME` is unset and no XDG variable is usable, keep the temp fallback
  and do not treat it as an error.
- Prune `grazraetsel-p*.pdf` older than 24 h once per run, best effort, errors
  ignored: a cache nobody empties becomes a leak.
- Windows (`#ifdef WIN32`): unchanged, `%TEMP%` via `FXSystem::getTempDirectory()`;
  `paths.cpp` is not compiled into the Win32 build.

Nothing else changes: the exported PDF is still handed to `xdg-open`, still
written fresh on every click (the `serial` counter and its comment in
`onOpenViewer` stay — the Windows reason for it is joined by a POSIX one: the
previous export may still be open in the viewer and gets replaced, not
truncated in place).

## 7. Packaging recipes

```
packaging/grazraetsel.desktop
packaging/debian/{control,rules,install,copyright,changelog,source/format}
packaging/rpm/grazraetsel.spec
packaging/arch/PKGBUILD
```

| Target | Recipe |
| --- | --- |
| `.deb` | `%:  dh $@ --buildsystem=cmake --builddirectory=build`; `Build-Depends: cmake, debhelper-compat (= 13), libwayland-dev, libxkbcommon-dev, wayland-protocols, libx11-dev, libxext-dev, libxft-dev, libxrender-dev, libxrandr-dev, libxcursor-dev, libxfixes-dev, libxi-dev, libfontconfig1-dev, libfreetype-dev, libjpeg-dev, libpng-dev, zlib1g-dev, libbz2-dev, liblzma-dev, libmupdf-dev` |
| `.rpm` | `%build %cmake -DGRZ_DEPS=system …` / `%cmake_build` / `%install %cmake_install` / `%files …`; `BuildRequires:` same set, rpm names (`wayland-devel`, `libxkbcommon-devel`, `mupdf-devel`, …) |
| AUR | `source=('grazraetsel-::git+https://github.com/<user>/grazraetsel.git#tag=v$pkgver' 'submodules=1')`, `makedepends=(cmake git wayland-protocols …)`, `build()` = the three CMake lines, `package()` with `DESTDIR="$pkgdir"` |

Cross-cutting rules for all three:

- `GRZ_DEPS=system` and **no network in `build()`** (except AUR, which builds
  FOX from the submodule; there `network` is allowed but the FOX build must be
  pinned to the tagged submodule commit).
- Respect `DESTDIR`, `CMAKE_BUILD_TYPE`, `CFLAGS`/`CXXFLAGS`/`LDFLAGS` from
  the environment, `-j` and `SOURCE_DATE_EPOCH`.
- `License:` is **AGPL-3.0-or-later**, not BSD-3 (see §10). The Debian
  `copyright` file separates: app source BSD-3, MuPDF AGPL-3.0, FOX LGPL-3.0,
  icon CC-BY-SA-4.0.

## 8. AppImage vs Flatpak (the "download it and run" formats)

Both solve the same problem — a user who does not want to care about their
package manager — but they solve it in opposite ways: AppImage bundles the
*application*, Flatpak bundles the *runtime* and downloads the application
into it.

### 8.1 AppImage

One file on the release page: download, `chmod +x`, run. No install step, no
root, no package manager, no runtime to fetch, nothing registered in the
system. Closest to the current Windows zip: the release asset *is* the
application.

Costs: no menu entry (unless the user has `appimaged`), no updates, no
sandbox, no discovery, and the glibc floor plus every library is our problem —
which we already accepted in D7 (`ubuntu:22.04` container, glibc 2.35).

### 8.2 Flatpak

`flatpak install` (Flathub, or our own repo via a `.flatpakref` hosted on the
GitHub release), menu entry exported automatically, `flatpak update`, AppStream
metadata in the store, and the runtime (`org.freedesktop.Platform`) supplies
**glibc, libwayland, libxkbcommon, fontconfig, libX11** — which removes the
entire portability problem of §0 and the D7 container dance. On immutable
distros (Fedora Silverblue, openSUSE MicroOS, Endless) it is the only channel
that works at all.

Costs for *this* application:

| Cost | Detail |
| --- | --- |
| The sandbox vs FOX's own file dialog | FOX draws `FXFileDialog` itself and knows nothing about XDG Desktop Portals. Without `--filesystem=home;/media` the user sees only the app's own directories, so the sandbox has to be opened up anyway: the isolation becomes partial, the file access keeps working exactly as today. |
| "Open in viewer" | The cropped PDF is written to a temp file and handed to `xdg-open`. Inside the sandbox that file must be reachable by the *host* viewer, so the temp location has to move to a shared path (`$HOME/.cache/grazraetsel/`, covered by the `home` permission) or go through the document portal. Code change, must be tested — the detail that breaks silently if forgotten. |
| Drag and drop | Dropping a PDF from the host file manager into a sandboxed window is restricted to visible paths; needs testing, unlike AppImage where it is unchanged. |
| Build | Flathub builds on their infrastructure with pinned sources and no network: the MuPDF tarball needs a `sha256`, FOX comes from the tagged submodule. One `archive` source plus one `git` source, `GRZ_DEPS=vendored`. Plus AppStream metainfo XML, screenshots, a 256 px icon and a reverse-DNS app ID (`io.github.<user>.Grazraetsel` avoids owning a domain). |
| Size | Installed ~110 MB (runtime shared with other apps); AppImage is a single file of that order too, so no real difference. |
| Review | Flathub review takes days per release; a self-hosted `.flatpakref` on the GitHub release avoids that, but the user must already have Flatpak. |

### 8.3 Recommendation

**Ship AppImage first, keep Flatpak as an optional later phase.** Reasons:

1. deb + rpm + AUR + AppImage already covers install-on-every-distro *and*
   download-and-run; Flatpak's unique additions are updates, sandboxing and
   store discovery, none of which this application needs badly (it opens local
   PDFs and writes local PDFs, no network, no accounts).
2. AppImage reuses §4 unchanged — `AppRun` *is* the dispatcher — so it is
   nearly free once P3 exists. Flatpak needs a source-pinned recipe, AppStream
   metadata and the two code changes above.
3. The one real argument for Flatpak is immutable distros. Revisit it (as P9)
   if release downloads show users there, or if AppImage users ask for a menu
   entry and updates.

### 8.4 AppImage variants (P5)

Options considered:

| Option | Result |
| --- | --- |
| **X11-only AppImage** | Bad: on a pure Wayland session with no Xwayland the app cannot start; the majority of current desktops are Wayland. |
| **Wayland-only AppImage** | Correct on the target platforms, breaks X11 sessions (XFCE/MATE/Cinnamon, GNOME on Xorg). |
| **Two AppImages** (`…-wayland.AppImage`, `…-x11.AppImage`) | Works, but the user has to know their session type — a support burden. |
| **One AppImage with both variants + the dispatcher as `AppRun`** | **Recommended.** Reuses §4 unchanged: `AppRun` *is* the dispatcher, `$APPDIR/usr/lib/grazraetsel/{wayland,x11}/`. |

Measured size decides: if both variants fit in ~40–50 MB (after
`GRZ_STRIP=ON`), ship one AppImage; otherwise ship two and name them for the
session type. `GRZ_PORTABLE=ON` produces the payload without the `/usr`
dispatcher, and `appimagetool` packages it; no `linuxdeploy` needed since we
control both dependencies.

## 9. CI (GitHub Actions)

`.github/workflows/release.yml`, triggered on `v*` tags, matrix over
containers — jobs run in the container so the glibc floor is explicit:

| Job | Container | Artifact |
| --- | --- | --- |
| `deb` | `ubuntu:22.04` | `grazraetsel-1.0.0-amd64.deb` |
| `rpm` | `fedora:41` | `grazraetsel-1.0.0-1.x86_64.rpm` |
| `appimage` | `ubuntu:22.04` | `GRAZWORTRÄTSEL-Ripper-1.0.0-x86_64.AppImage` |
| `win64` | existing `scripts/release.sh --win-only` on Wine | `grazraetsel-1.0.0-win64.zip` (unchanged) |
| `check` | `ubuntu:22.04`, `debian:12`, `fedora:41`, `archlinux` | `cmake --build` + `pdfrip` smoke test in the oldest and newest supported distro |

All jobs upload to the GitHub Release with `softprops/action-gh-release` plus
`sha256sum` files. AUR is maintained outside CI (AUR is a git repo per
package); the workflow prints the `pkgver` bump reminder instead.

## 10. Licence

Static MuPDF makes the **distributed binary AGPL-3.0**: that is now package
metadata (`License: AGPL-3.0-or-later`), not just a README footnote. Each
package carries `LICENCE.txt`, `NOTICE.md` and the MuPDF source offer;
`NOTICE.md` gains the exact corresponding-source URL for the released version.
FOX stays a shared object in a private dir (LGPL-3, replaceable). This does
not change the app's own BSD-3 source licence.

## 11. Phases and acceptance criteria

**P1 — CMake build + install, and XDG file locations**
- [x] `cmake -S . -B build/linux-cmake -G Ninja -DCMAKE_BUILD_TYPE=Release` builds `grazraetsel` and `pdfrip` (`GRZ_DEPS=vendored`, the default)
- [x] `DESTDIR=… cmake --install` and `--prefix` produce the layout below; the rpath is `$ORIGIN/../lib/grazraetsel`, so a staging tree, a scratch prefix and the packager's `/usr` all run unchanged
- [x] `/tmp/stage/usr/bin/pdfrip` runs from the staged tree, the GUI starts from an installed `~/.local` tree on headless sway
- [x] `src/paths.{h,cpp}` added; `onOpenViewer` writes to `$XDG_CACHE_HOME/grazraetsel/`, `diagPath()` reports the log under `$XDG_STATE_HOME/grazraetsel/`
- [x] verified with `XDG_CACHE_HOME`/`XDG_STATE_HOME` set to a scratch dir (dirs created `0700`), with them unset (→ `~/.cache`, `~/.local/state`), with a relative value (→ ignored, spec-conformant) and with `$HOME` unset (→ empty, callers fall back to the temp directory); `pruneExports()` checked against old/fresh/foreign files and against a missing and an unreadable directory
- [x] GUI started on headless sway writes `$XDG_STATE_HOME/grazraetsel/grazraetsel.log`, nothing in `/tmp`
- [ ] "Open in viewer" clicked once against a real PDF (needs `sample_data/`, which is not in the repository) and a file left open in the viewer
- [x] `scripts/build-linux.sh` and `scripts/build-win32.sh` still build (Win32 must not compile `paths.cpp`)
- [x] `scripts/build-linux.sh` is a thin wrapper around CMake (`--install [PREFIX]` added); `README.md` build and install sections updated
- [x] `./install.sh` with `--local` (`~/.local`), `--system` (`/usr/local`, sudo for the copy step only), `--prefix DIR`, `--deps`, `--clean`, `--debug`, `--no-build`, `--dry-run` and `--help`; verified by a real `--local` and `--prefix` install plus dry runs of every target
- [x] `GRZ_DEPS=auto` prefers a usable system MuPDF and refuses one that does not link (verified both ways on this host)

**P2 — dependency pruning**
- [x] `scripts/build-fox2.sh` owns the option set (`--platform wayland|x11`, `--clean`, `--debug`, `--check`); the FOX submodule stays untouched, CMake consumes its build tree
- [x] `scripts/check-deps.sh` gates the direct dependency list, runs at the end of `scripts/build-linux.sh`, and was verified to fail on the unpruned build (12 violations) and on a foreign binary (`/usr/bin/kate`)
- [x] `libFOX-2.0.so` 25,346,224 → 4,753,440 bytes; `libjxl`, `libtiff`, `libwebp`, `libhwy`, `libbrotli*`, `libdeflate`, `libjbig`, `libzstd`, `libGL`, `libEGL`, `libwayland-egl` gone
- [x] GUI starts on headless sway, all six theme presets apply without an `unknown theme` line, and the running process has `/usr/share/fonts/noto/NotoSans-Regular.ttf` open — fontconfig and FreeType still resolve `Sans`, so the glyph cache survived `FOX_WITH_OPENGL=OFF`
- [x] pixel-level check on headless sway (`WLR_BACKENDS=headless`, 1280x720) with grim, for `--theme breeze` and `--theme bonafides-dark`: the window, its client-side title bar, menu bar, buttons, spin boxes, entry fields and text all render, so `FOX_WITH_OPENGL=OFF` cost nothing visible. Saved as `docs/screenshots/linux-wayland-breeze.png` and `…-bonafides-dark.png`. (`tools/build/screencopy` crashes against sway's headless output and needs `grim`/`wtype` instead; the P3 smoke script uses grim for the same reason.)
- [x] documented in `README.md` under "Binary size"

**P3 — x11 variant + dispatcher**
- [x] both variants built in one `cmake --build` (`GRZ_PLATFORMS=wayland;x11`), each linked against its own FOX tree and installed as `<libdir>/grazraetsel/<platform>/` with `$ORIGIN`
- [x] launcher generated by CMake with the relative path to the variant directories, so the tree stays relocatable; it follows symlinks and honours `GRZ_PLATFORM=wayland|x11`
- [x] dispatcher tested with 14 cases against stub binaries: socket only, `DISPLAY` only, both (prefers Wayland), stale `WAYLAND_DISPLAY`, neither (exit 1 with both variables named), forced platform, bogus platform, and each variant missing (falls back with a message)
- [x] `scripts/linux-gui-smoke.sh` installs into a scratch prefix and starts the launcher on a headless sway (grim) and on an Xvfb (`tools/xlist` + ImageMagick `import`); both phases pass, screenshots in `build-logs/linux-smoke/`
- [x] both variants verified visually: the Wayland window with FOX client-side decorations, the X11 window under Xvfb without a window manager; the launcher picked the right binary in each run

**P4 — packaging**
- [x] container definitions and recipes checked in: `packaging/container/{debian,fedora,arch}.Dockerfile|Containerfile` plus `build-<target>.sh` and `verify-<target>.sh`; `scripts/build-package.sh --target deb|rpm|arch|all` mounts the tree at `/src` and a per-target dependency volume at `/deps`
- [x] verification installs the package into the *plain* image the build image starts from, so the package has to bring its own dependencies
- [x] **.deb**: builds in `ubuntu:22.04`, lintian silent (overrides for MuPDF's embedded FreeType, lcms2, libjpeg, OpenJPEG and the missing man pages), installed and checked in a clean `ubuntu:22.04`
- [x] **.rpm**: builds in `fedora:41`, rpmlint silent (filters in `packaging/rpm/rpmlintrc`), installed and checked in a clean `fedora:41`
- [x] **Arch**: `PKGBUILD` checked in; `namcap` reports no errors (only the warnings about implicitly satisfied glibc/libstdc++ deps and the bzip2/xz dependencies it cannot attribute to the private libFOX). `makepkg` runs as a build user because it refuses root
- [x] moved the variants from `/usr/libexec/grazraetsel/<platform>/` to `<libdir>/grazraetsel/<platform>/`: namcap rejects ELF files outside `/usr/bin`, `/usr/lib`, `/usr/share`, and `<libdir>` satisfies Arch, Debian and Fedora at once
- [x] re-ran both after the `<libdir>` move: `.deb` installs to `/usr/lib/x86_64-linux-gnu/grazraetsel/` (debhelper's multiarch libdir, lintian silent) and `.rpm` to `/usr/lib64/grazraetsel/` (`%{_libdir}`); each verification now discovers the directory instead of assuming a path, and only runs `ldd` on a binary that exists
- [x] Arch end-to-end: `makepkg` + `pacman -U` in a clean container, namcap without errors, no `-debug` sub-package (`options=('!strip' '!debug')`)
- [ ] the PKGBUILD sources `git+… #tag=v$pkgver`, but the repository currently carries the tag `1.0.0` while `scripts/release.sh` looks for `v$VERSION`: one of the two has to change before the AUR package can fetch its source
- [x] `--chroot` exists (`packaging/container/build-arch-chroot.sh`, devtools' `extra-x86_64-build`) because `makepkg --nodeps` never checks the *build-time* dependencies; the runtime ones are checked by `verify-arch.sh`, which installs them first and then runs a normal `pacman -U` transaction
- [ ] the chroot build cannot run in this Docker setup: `mkarchroot` fails with `unshare: unshare failed: Operation not permitted` under the default profile, and with `--privileged` it gets past that and then dies on `pacstrap`'s bind mounts. It has to run on an Arch host (`extra-x86_64-build` in a checkout with `dist/` mounted); the script is written for exactly that

**P5 — AppImage**
- [x] one AppImage (`GRAZWORTRÄTSEL-Ripper-1.0.0-x86_64.AppImage`, 18 MB) with both variants and the launcher as `AppRun`: `AppRun` is a symlink to `usr/bin/grazraetsel`, and the launcher resolves its own location, so the AppDir reuses the install tree unchanged - no second dispatcher
- [x] built in `ubuntu:22.04` (`packaging/container/appimage.Dockerfile`, appimagetool downloaded there and pinned by URL), payload checked by `scripts/check-deps.sh` before packaging
- [x] `--appimage-extract-and-run` works without FUSE, verified in a clean `ubuntu:24.04`: the launcher reports the missing session instead of crashing, both variants resolve, `pdfrip` runs from the payload, desktop file and `.DirIcon` are in place
- [x] GUI verified end to end on this host: headless sway (Wayland, 1594 distinct colours) and Xvfb (X11, 755 distinct colours, window 940x720 mapped), both started through `AppRun`
- [x] the AppImage bundles the FOX library but not the graphics stack (libwayland-client, libX11, fontconfig, FreeType, zlib, bzip2, liblzma, libjpeg are the host's): a bundle must match the host compositor and font setup. `verify-appimage.sh` installs them into the bare container first, and a desktop installation has them anyway
- [ ] "Open in viewer" from the AppImage reaches the host viewer (the export lands in `~/.cache/grazraetsel/`, which the host can read) - needs a real PDF and a viewer, like the open P1 item

**P6 — CI**
- [x] `.github/workflows/release.yml` on `v*` tags (and manual dispatch): a matrix job builds and verifies `deb`, `rpm`, `arch` and `appimage` by calling `scripts/build-package.sh` - the same script the maintainer runs, so the package lists in `packaging/container/` stay the only copy - plus a `win64` job that runs the repository's MinGW and Wine-free build (`build-mupdf-mingw.sh`, `build-fox2-mingw-cross.sh`, `release.sh --win-only --skip-test`)
- [x] checksums are written per target (`SHA256SUMS.<target>`): the artifacts are merged into one directory for the release, where a shared file name would overwrite the others
- [x] the release is created as a draft by `softprops/action-gh-release` with generated notes, so a broken job cannot publish anything (`publish` needs all builds)
- [ ] the workflow has not run yet: it is the one thing in this plan that cannot be executed here (YAML parses, the commands are the same ones verified by hand). The first tag push is the test, and `win64` in particular has never run in CI - the local Wine smoke test covers the binary, not this job

**P7 — documentation**
- [x] `README.md`: "Releasing (Windows)" → "Releasing", with the three ways to call `scripts/release.sh`, the list of artifacts, the dispatcher and `GRZ_PLATFORM`, and the two platform variants in the build and install tables
- [x] `scripts/release.sh`: `--linux` and `--all` build through `scripts/build-package.sh`; the "not implemented" stub and the `.tar.gz` paragraph are gone, and no-argument runs still mean "Windows only" but now say so
- [x] this document marked implemented, with the numbers measured along the way

**P8 — the Windows build joins the same CMake**
- [x] `cmake/toolchain-mingw-w64.cmake` (Arch/Ubuntu sysroot at
      `/usr/x86_64-w64-mingw32`, Fedora at `…/sys-root/mingw`, both detected)
- [x] `scripts/build-fox2.sh --platform win32`: builds FOX with the toolchain,
      and generates the library's icon table with a **host** `reswrap` -
      `reswrap.cpp` compiles standalone, so it needs no FOX build, no Wine and
      no emulator. FOX's own rule would run its cross-compiled `reswrap.exe`;
      that target is built (never executed), the table is generated with the
      host tool, and only then is the library built. Verified on this host:
      `libFOX-2.0.dll` (3.9 MB) plus its import library, no Wine involved
- [x] `GRZ_PLATFORMS=win32` in the application's CMake: `grazraetsel.exe`
      (GUI subsystem, `.rc` with the Explorer icon via `windres`), `pdfrip.exe`,
      and a flat install layout whose file list is exactly what the zip holds.
      Two portability bugs surfaced and are fixed: the MuPDF default build
      directory followed the host (`build/linux`) instead of the target
      (`build/mingw`), and MinGW defines `_WIN32` but **not** `WIN32` in C++,
      which the whole code base (and FOX) tests - `scripts/build-win32.sh`
      passed `-D WIN32` by hand for that reason. GCC 16's MinGW also no longer
      declares `::exp10`/`::exp10f`, so the Windows target uses FOX's
      `NO_EXP10`/`NO_EXP10F` fallbacks
- [x] verified under Wine on headless sway: the window comes up with the Breeze
      theme, `dpi: 96, awareness 4, window: 940x720 shown=yes` in the log, and
      `pdfrip.exe` prints its usage
- [x] `scripts/build-win32.sh` is a CMake wrapper (`--deps`, `--clean`,
      `--check`, `--debug`); `build-win32/` is the install tree, so it *is* the
      portable directory, and `scripts/release.sh --win-only` copies it whole
      instead of keeping its own file list - a DLL added to the install rules
      now reaches the zip without a second edit
- [x] verified: `--win-only --skip-test` produced
      `grazraetsel-1.0.0-win64.zip` (13 MB) with the eleven expected files, and
      `pdfrip.exe` extracted from that zip prints its usage under Wine
- [x] the Windows zip is built by its own container target
      (`packaging/container/fedora-win64.Dockerfile`, `--target win64`): Fedora
      is the only one of the three distributions that packages MinGW zlib and
      libjpeg, and it keeps the runtime DLLs in separate packages, so the image
      lists `mingw64-libstdc++`, `mingw64-libgcc`, `mingw64-zlib` and
      `mingw64-libjpeg-turbo` explicitly
- [x] HPCON is settled in `cmake/toolchain-mingw-w64.cmake`
      (`NTDDI_VERSION=0x0A000006`), so Fedora 42's headers 12.0.0 work and the
      CI base image can stay a stable release
- [x] **the DLL question, answered by measurement**: which MinGW runtime DLLs a
      build needs is not a fixed list. Arch links `libstdc++`/`libgcc`
      dynamically and has no MinGW zlib/libjpeg at all; Ubuntu links them
      statically; Fedora links dynamically, ships the DLLs in separate packages,
      and its FOX build *does* import `zlib1.dll` and `libjpeg-62.dll`.
      `scripts/check-win32-dlls.sh` therefore reads the imports of the built
      binaries, resolves them transitively (`libstdc++-6.dll` imports
      `libwinpthread-1.dll`), copies what it finds in the MinGW sysroot and
      fails the build when something is missing — a zip that would not start is
      a build error, not a user report
- [x] verified: `scripts/build-package.sh --target win64` produces a 20.6 MB zip
      with 13 files and a complete DLL closure; the same directory built on this
      host (Arch) needs `libwinpthread-1.dll` too, which the first single-pass
      version of the check missed

**P9 — optional later: Flatpak**
- [ ] `packaging/flatpak/io.github.<user>.Grazraetsel.yml` (sources pinned: MuPDF `archive` + FOX `git`), AppStream metainfo, 256 px icon
- [ ] `--filesystem=home;/media`, temp PDF for "Open in viewer" in `$HOME/.cache/grazraetsel/`
- [ ] verified: file open from home and from removable media, drag and drop from the host, "Open in viewer" reaching the host viewer, both sessions
- [ ] decide Flathub submission vs a self-hosted `.flatpakref` on the GitHub release

## 12. Open questions

1. **`libmupdf-dev` availability.** If a target distro has no MuPDF package
   (or only a version with the wrong API), that recipe falls back to
   `GRZ_DEPS=vendored` and builds MuPDF from source — slower but identical
   output. Decide per target in P4.
2. **FOX in distributions.** If FOX 2 ever gets packaged, switch that target to
   `GRZ_DEPS=system` and drop the private dir; nothing else changes.
3. **Split packages** (`grazraetsel-wayland`/`-x11`) only if the single package
   is too large.
4. **`GRZ_PLATFORM` name** — three letters of polish are cheap now and
   expensive after the first release; confirm before P3.
5. **Flatpak: Flathub or self-hosted?** A `.flatpakref` on the GitHub release
   needs no review and no app ID beyond `io.github.<user>.Grazraetsel`, but
   only reaches users who already have Flatpak. Flathub reaches everyone and
   takes a review cycle per release.

## 13. What is still open

Everything else in this plan is done and verified on this host. These are the
items that need something this machine does not have:

1. **"Open in viewer" against a real PDF** (P1, P5). `sample_data/` is not in
   the repository, so the export-to-cache-directory path has never been
   exercised end to end; everything up to the export call is covered by the
   GUI smoke test.
2. ~~**The `v` tag** (P4).~~ Done: `v1.0.0` is created (annotated, on the release
   commit) and D9 records the convention. The old bare `1.0.0` tag still exists
   on the remote and should be deleted to avoid two names for one release.
3. **The clean-chroot AUR build** (P4). `packaging/container/build-arch-chroot.sh`
   is written and documented, but devtools' `mkarchroot` cannot assemble its
   chroot inside Docker here (`unshare` and `pacstrap`'s bind mounts). It needs
   an Arch host.
4. **The CI workflow** (P6). YAML parses, the commands are the ones verified by
   hand, but no job has run; `win64` in particular has never run in CI.
5. **Windows packaging as a package** (not planned). The zip stays, and the
   Win32 build still ships FOX with every codec until P8 moves it onto CMake.
