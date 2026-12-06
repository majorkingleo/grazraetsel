/********************************************************************************
*                                                                               *
*   G R A Z R A E T S E L   --   user file locations                            *
*                                                                               *
*   Where the application writes the things it generates: the PDF that "Open in *
*   viewer" hands to xdg-open, and the diagnostic log.                           *
*                                                                               *
*   $XDG_CACHE_HOME and $XDG_STATE_HOME are used when they are absolute (the     *
*   spec's rule), otherwise the $HOME defaults. Both paths stay inside $HOME so  *
*   that a sandboxed package (Flatpak, snap) and the host application it hands a *
*   PDF to see the same file; /tmp is private to such a sandbox.                 *
*                                                                               *
********************************************************************************/
#ifndef PATHS_H
#define PATHS_H

#include <string>

namespace grz {

/// Directory for generated, throw-away files:
/// $XDG_CACHE_HOME/grazraetsel (default ~/.cache/grazraetsel), created mode
/// 0700 when missing. Returns an empty string when it cannot be created or
/// when $HOME is unknown; callers then fall back to the temp directory.
std::string exportDir();

/// Directory for the diagnostic log:
/// $XDG_STATE_HOME/grazraetsel (default ~/.local/state/grazraetsel).
/// Returns an empty string under the same conditions as exportDir().
std::string stateDir();

/// Remove grazraetsel-p*.pdf older than maxAgeHours from dir. Best effort:
/// a cache that nobody empties would grow without bound, but a failure to
/// clean up is never worth an error message.
void pruneExports(const std::string& dir, int maxAgeHours);

}  // namespace grz

#endif
