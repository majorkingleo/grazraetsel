# Third-party notices

This program bundles the following third-party components and assets.

## MuPDF 1.28 (PDF engine)

Copyright © Artifex Software, Inc.
Licensed under the GNU Affero General Public License, version 3 (AGPL-3.0)
unless a commercial licence is obtained.

- https://mupdf.com/
- https://www.gnu.org/licenses/agpl-3.0.html
- Commercial licensing: https://mupdf.com/licensing/

The AGPL applies to the program as a whole when binaries are distributed:
whoever receives the binary must be able to obtain the corresponding source.
For private use this is not a practical constraint.

## FOX 2.0 toolkit (GUI)

Copyright © Jeroen van der Zijp and contributors.
Licensed under the GNU Lesser General Public License, version 3 (LGPL-3.0).
The FOX runtime is shipped as `libFOX-2.0.dll`, so the LGPL relinking
requirement is satisfied by replacing that DLL.

- https://fox-toolkit.org/

## Application icon — "Uhrturm Graz SVG"

Author: C.Stadler/Bwag
Source: https://commons.wikimedia.org/wiki/File:Uhrturm_Graz_SVG.svg
Licence: Creative Commons Attribution–ShareAlike 4.0 International
(CC BY-SA 4.0), https://creativecommons.org/licenses/by-sa/4.0/legalcode

The SVG is embedded unchanged in `src/appicon.cpp` and rasterised at run time.
`resources/icons/Uhrturm_Graz.ico` is the raster form of the same drawing (16
to 256 px, transparent background) for Windows shortcuts, and
`Uhrturm_Graz.png` is the 256 px form for the Linux launcher. The .ico is
embedded into `grazraetsel.exe` as a Win32 icon resource
(`resources/grazraetsel.rc`), so Explorer, the start menu and default shortcuts
show it. The full
attribution, the note about changes and the ShareAlike statement are in
`resources/icons/Uhrturm_Graz.LICENSE.md`; the original file is
`resources/icons/Uhrturm_Graz.svg`.

## MinGW-w64 runtime (Windows build only)

`libgcc_s_seh-1.dll`, `libstdc++-6.dll` and `libwinpthread-1.dll` are shipped
next to the executable. They come from the MinGW-w64 project and are covered by
the GCC Runtime Library Exception (GPL-3.0 with exception).

- https://www.mingw-w64.org/
