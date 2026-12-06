/********************************************************************************
*                                                                               *
*   G R A Z R A E T S E L   --   user file locations                            *
*                                                                               *
*   POSIX only: the Win32 build keeps %TEMP% (see src/diag.cpp and             *
*   MainWindow::onOpenViewer), a zipped directory has no sandbox to share with.  *
*   No FOX types here, so the console driver links the same code.               *
*                                                                               *
********************************************************************************/
#include "paths.h"

#ifndef WIN32

#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <ctime>

#include <dirent.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

namespace {

/// "/a/b/c" -> "/a", "/a", "/", ""
std::string dirNameOf(const std::string& path) {
  const std::string::size_type cut = path.find_last_of('/');
  if (cut == std::string::npos) return std::string();
  if (cut == 0) return std::string("/");
  return path.substr(0, cut);
}

/// mkdir -p with mode 0700 for every component we create. Existing directories
/// are left alone, so a pre-created ~/.cache is not turned into 0700.
bool makeDirs(const std::string& path) {
  if (path.empty()) return false;
  struct stat st;
  if (stat(path.c_str(), &st) == 0) return S_ISDIR(st.st_mode);
  if (!makeDirs(dirNameOf(path))) return false;
  if (mkdir(path.c_str(), 0700) == 0) return true;
  return errno == EEXIST && stat(path.c_str(), &st) == 0 && S_ISDIR(st.st_mode);
}

/// The XDG variable wins only when it is an absolute path, as the spec says;
/// otherwise <home>/<fallback> is used.
std::string baseDir(const char* xdgVariable, const char* home,
                    const char* fallback) {
  const char* xdg = std::getenv(xdgVariable);
  std::string base;
  if (xdg && xdg[0] == '/') base = xdg;
  else if (home && *home) base = std::string(home) + "/" + fallback;
  else return std::string();
  while (base.size() > 1 && base.back() == '/') base.erase(base.size() - 1);
  return base + "/grazraetsel";
}

/// An empty string means "no usable directory", never an error.
std::string userDir(const char* xdgVariable, const char* fallback) {
  const std::string dir = baseDir(xdgVariable, std::getenv("HOME"), fallback);
  if (dir.empty() || !makeDirs(dir)) return std::string();
  return dir;
}

bool hasSuffix(const std::string& text, const char* suffix) {
  const size_t len = std::strlen(suffix);
  return text.size() >= len && text.compare(text.size() - len, len, suffix) == 0;
}

}  // namespace

namespace grz {

std::string exportDir() { return userDir("XDG_CACHE_HOME", ".cache"); }

std::string stateDir() { return userDir("XDG_STATE_HOME", ".local/state"); }

void pruneExports(const std::string& dir, int maxAgeHours) {
  if (dir.empty() || maxAgeHours <= 0) return;
  DIR* handle = opendir(dir.c_str());
  if (!handle) return;

  const time_t limit = std::time(nullptr) - (time_t)maxAgeHours * 3600;
  while (const dirent* entry = readdir(handle)) {
    const std::string name = entry->d_name;
    // Only the files onOpenViewer() writes; anything else in the cache
    // directory belongs to somebody else.
    if (name.rfind("grazraetsel-p", 0) != 0 || !hasSuffix(name, ".pdf")) continue;
    const std::string path = dir + "/" + name;
    struct stat st;
    if (stat(path.c_str(), &st) != 0) continue;
    if (!S_ISREG(st.st_mode) || st.st_mtime > limit) continue;
    unlink(path.c_str());  // best effort, no message
  }
  closedir(handle);
}

}  // namespace grz

#else  // WIN32: nothing to do, the callers keep using %TEMP%

namespace grz {

std::string exportDir() { return std::string(); }

std::string stateDir() { return std::string(); }

void pruneExports(const std::string&, int) {}

}  // namespace grz

#endif
