/********************************************************************************
*                                                                               *
*   D E S K T O P   I C O N                                                     *
*                                                                               *
*   Put a shortcut for this program on the user's desktop or in the start menu: *
*   a .lnk written with IShellLink on Windows, a freedesktop.org .desktop file  *
*   on Linux.                                                                   *
*                                                                               *
*   The icon comes from a file next to the executable (Uhrturm_Graz.ico on      *
*   Windows, Uhrturm_Graz.png on Linux), so the zipped build directory can be   *
*   copied as a whole. On Windows a missing .ico falls back to the icon         *
*   embedded in the executable itself.                                          *
********************************************************************************/
#ifndef DESKTOPICON_H
#define DESKTOPICON_H

#include <string>

/// Absolute path of the running executable (UTF-8, platform separators).
std::string executablePath();

/// Directory part of executablePath(), without a trailing separator.
std::string executableDirectory();

/// Outcome of createDesktopIcon().
struct DesktopIconResult {
  bool ok;            ///< true when the shortcut/launcher was written
  std::string path;   ///< absolute path of the created file
  std::string error;  ///< human readable reason when ok is false
};

/**
* Create a shortcut for `executable` on the current user's desktop.
*
* `iconPath` is an .ico on Windows and a .png on Linux. If the file does not
* exist, Windows uses the icon embedded in `executable` and Linux writes a
* launcher without an icon; creating the shortcut still succeeds.
*/
DesktopIconResult createDesktopIcon(const std::string& executable,
                                    const std::string& iconPath);

/**
* Add a shortcut for `executable` to the current user's start menu.
*
* Windows writes the .lnk into FOLDERID_Programs, Linux the same .desktop file
* into $XDG_DATA_HOME/applications. Same icon rules as createDesktopIcon().
*/
DesktopIconResult createStartMenuEntry(const std::string& executable,
                                       const std::string& iconPath);

#endif
