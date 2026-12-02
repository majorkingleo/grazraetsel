# Uhrturm Graz SVG — licence and attribution

`Uhrturm_Graz.svg` in this directory is the application icon, embedded into the
program through `src/appicon.cpp`.

| | |
| --- | --- |
| Title | Uhrturm Graz SVG |
| Author | C.Stadler/Bwag |
| Source | https://commons.wikimedia.org/wiki/File:Uhrturm_Graz_SVG.svg |
| Licence | Creative Commons Attribution–ShareAlike 4.0 International (CC BY-SA 4.0) |
| Licence text | https://creativecommons.org/licenses/by-sa/4.0/legalcode |
| Based on | https://commons.wikimedia.org/wiki/File:Graz_-_Uhrturm_(c).JPG |

## Attribution

"Uhrturm Graz SVG" by C.Stadler/Bwag, licensed under CC BY-SA 4.0, via
Wikimedia Commons — https://commons.wikimedia.org/wiki/File:Uhrturm_Graz_SVG.svg

## Changes

The file is stored here unchanged and embedded into the binary unchanged. FOX
rasterises it at run time for the title bar, the task bar and the About box;
that scaling is a technical reproduction, not a change to the artwork.

`Uhrturm_Graz.ico` is the same drawing rasterised and centred on a transparent
square canvas, and `Uhrturm_Graz.png` is the same raster at 256 px for the
Linux `.desktop` launchers written by File > Create Desktop Icon / Create Start
Menu Entry. The .ico is linked into `grazraetsel.exe` through
`resources/grazraetsel.rc` (windres), so Explorer and shortcuts show it; the
file itself can also be picked in a shortcut's Properties, Change Icon. It is
not stretched: the tower keeps its aspect ratio and gets a 6 % margin.
Regenerate both with `scripts/make-desktop-icons.sh`.

## ShareAlike

CC BY-SA 4.0 requires derivative works of the *icon* to be distributed under the
same licence. Any modified version of the icon must therefore stay CC BY-SA 4.0
and keep the attribution above. The rest of this program is a separate work and
is not affected.
