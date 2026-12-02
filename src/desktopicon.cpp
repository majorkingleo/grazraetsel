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
#include "desktopicon.h"

#include <cstdio>
#include <cstring>
#include <string>

#ifdef WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <objbase.h>
#include <shlguid.h>
#include <shlobj.h>
#include <shobjidl.h>
#else
#include <cerrno>
#include <cstdlib>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
#endif

namespace {

/// Directory part of a path, without a trailing separator.
std::string dirName(const std::string& path) {
  const std::string::size_type cut = path.find_last_of(
#ifdef WIN32
      "\\/"
#else
      "/"
#endif
  );
  if (cut == std::string::npos) return std::string(".");
  if (cut == 0) return path.substr(0, 1);  // the filesystem root
#ifdef WIN32
  if (cut == 2 && path.size() > 2 && path[1] == ':') return path.substr(0, 3);
#endif
  return path.substr(0, cut);
}

}  // namespace

std::string executableDirectory() { return dirName(executablePath()); }

#ifdef WIN32

namespace {

std::string toUtf8(const std::wstring& text) {
  if (text.empty()) return std::string();
  const int len = WideCharToMultiByte(CP_UTF8, 0, text.c_str(), (int)text.size(),
                                      nullptr, 0, nullptr, nullptr);
  if (len <= 0) return std::string();
  std::string out((size_t)len, '\0');
  WideCharToMultiByte(CP_UTF8, 0, text.c_str(), (int)text.size(), &out[0], len,
                      nullptr, nullptr);
  return out;
}

std::wstring toWide(const std::string& text) {
  if (text.empty()) return std::wstring();
  const int len = MultiByteToWideChar(CP_UTF8, 0, text.c_str(), (int)text.size(),
                                      nullptr, 0);
  if (len <= 0) return std::wstring();
  std::wstring out((size_t)len, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.c_str(), (int)text.size(), &out[0], len);
  return out;
}

std::string hresultText(const char* what, HRESULT hr) {
  char buf[160];
  std::snprintf(buf, sizeof(buf), "%s failed (HRESULT 0x%08lX)", what,
                (unsigned long)hr);
  return buf;
}

/// The shortcut name is part of the user-visible result, keep it in one place.
const wchar_t LINK_NAME[] = L"GRAZWORTR\u00C4TSEL-Ripper.lnk";

std::wstring knownFolder(REFKNOWNFOLDERID id) {
  PWSTR path = nullptr;
  if (SUCCEEDED(SHGetKnownFolderPath(id, KF_FLAG_DEFAULT, nullptr, &path)) &&
      path) {
    std::wstring out(path);
    CoTaskMemFree(path);
    return out;
  }
  return std::wstring();
}

/// RAII for the COM apartment this function needs.
class ComApartment {
public:
  ComApartment()
      : hr(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED |
                                       COINIT_DISABLE_OLE1DDE)),
        owned(SUCCEEDED(hr)) {}
  ~ComApartment() {
    if (owned) CoUninitialize();
  }
  bool usable() const { return SUCCEEDED(hr) || hr == RPC_E_CHANGED_MODE; }
  HRESULT status() const { return hr; }

private:
  HRESULT hr;
  bool owned;
};

DesktopIconResult writeShortcut(REFKNOWNFOLDERID folder, const char* where,
                                const std::string& executable,
                                const std::string& iconPath) {
  DesktopIconResult result{false, std::string(), std::string()};

  const std::wstring exe = toWide(executable);
  if (exe.empty()) {
    result.error = "the executable path is empty";
    return result;
  }

  const std::wstring dir = knownFolder(folder);
  if (dir.empty()) {
    result.error = std::string("cannot find the ") + where + " folder";
    return result;
  }

  // The .ico next to the exe is what a zipped build directory ships. Without
  // it, the icon embedded in the exe is still a correct choice.
  std::wstring icon = toWide(iconPath);
  if (icon.empty() ||
      GetFileAttributesW(icon.c_str()) == INVALID_FILE_ATTRIBUTES)
    icon = exe;

  const std::wstring link = dir + L"\\" + LINK_NAME;

  ComApartment com;
  if (!com.usable()) {
    result.error = hresultText("CoInitializeEx", com.status());
    return result;
  }

  IShellLinkW* shellLink = nullptr;
  HRESULT hr = CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_IShellLinkW, (void**)&shellLink);
  if (FAILED(hr)) {
    result.error = hresultText("CoCreateInstance(CLSID_ShellLink)", hr);
    return result;
  }

  const std::wstring workdir = toWide(executableDirectory());
  hr = shellLink->SetPath(exe.c_str());
  if (SUCCEEDED(hr)) hr = shellLink->SetWorkingDirectory(workdir.c_str());
  if (SUCCEEDED(hr))
    hr = shellLink->SetDescription(
        L"Extract the weekly crossword riddle from a grazer.at PDF");
  if (SUCCEEDED(hr)) hr = shellLink->SetIconLocation(icon.c_str(), 0);

  if (SUCCEEDED(hr)) {
    IPersistFile* persist = nullptr;
    hr = shellLink->QueryInterface(IID_IPersistFile, (void**)&persist);
    if (SUCCEEDED(hr)) {
      hr = persist->Save(link.c_str(), TRUE);
      persist->Release();
    }
  }
  shellLink->Release();

  if (FAILED(hr)) {
    result.error = hresultText("writing the shortcut", hr);
    return result;
  }

  // Tell an already open desktop/menu about the new file; Explorer would
  // usually notice by itself on the next refresh.
  SHChangeNotify(SHCNE_CREATE, SHCNF_PATHW, link.c_str(), nullptr);

  result.ok = true;
  result.path = toUtf8(link);
  return result;
}

}  // namespace

std::string executablePath() {
  std::wstring buf(MAX_PATH, L'\0');
  for (;;) {
    const DWORD len = GetModuleFileNameW(nullptr, &buf[0], (DWORD)buf.size());
    if (len == 0) return std::string();
    if (len < buf.size()) {
      buf.resize(len);
      return toUtf8(buf);
    }
    buf.resize(buf.size() * 2);
  }
}

DesktopIconResult createDesktopIcon(const std::string& executable,
                                    const std::string& iconPath) {
  return writeShortcut(FOLDERID_Desktop, "desktop", executable, iconPath);
}

DesktopIconResult createStartMenuEntry(const std::string& executable,
                                       const std::string& iconPath) {
  return writeShortcut(FOLDERID_Programs, "start menu", executable, iconPath);
}

#else  // !WIN32

namespace {

const char LAUNCHER_NAME[] = "GRAZWORTR\xc3\x84TSEL-Ripper.desktop";

/// Erase trailing whitespace and line endings.
std::string trimmed(const std::string& s) {
  const std::string::size_type end = s.find_last_not_of(" \t\r\n");
  return end == std::string::npos ? std::string() : s.substr(0, end + 1);
}

/// Run a tool and return its first line; empty when it cannot be run.
std::string firstLine(const char* command) {
  FILE* pipe = popen(command, "r");
  if (!pipe) return std::string();
  std::string text;
  char buf[512];
  while (std::fgets(buf, sizeof(buf), pipe)) {
    text += buf;
    if (text.find('\n') != std::string::npos) break;
  }
  pclose(pipe);
  return trimmed(text);
}

/// xdg-user-dirs knows about localised folder names ("Schreibtisch").
std::string desktopFolder() {
  std::string dir = firstLine("xdg-user-dir DESKTOP 2>/dev/null");
  if (dir.empty()) {
    const char* env = std::getenv("XDG_DESKTOP_DIR");
    if (env && *env) dir = env;
  }
  if (dir.empty()) {
    const char* home = std::getenv("HOME");
    if (home && *home) dir = std::string(home) + "/Desktop";
  }
  return dir;
}

/// The per-user application menu is the freedesktop "start menu".
std::string applicationsFolder() {
  const char* data = std::getenv("XDG_DATA_HOME");
  if (data && *data) return std::string(data) + "/applications";
  const char* home = std::getenv("HOME");
  if (home && *home) return std::string(home) + "/.local/share/applications";
  return std::string();
}

/// Desktop-entry field codes: a literal percent sign is written as "%%".
std::string execValue(const std::string& executable) {
  std::string quoted;
  for (std::string::const_iterator it = executable.begin();
       it != executable.end(); ++it) {
    const char c = *it;
    if (c == '"' || c == '`' || c == '$' || c == '\\') quoted += '\\';
    else if (c == '%') quoted += '%';
    quoted += c;
  }
  return "\"" + quoted + "\" %f";
}

/// mkdir -p: create every missing component of an absolute path.
bool makeDirectories(const std::string& path) {
  std::string current;
  std::string::size_type pos = 0;
  if (!path.empty() && path[0] == '/') {
    current = "/";
    pos = 1;
  }
  while (pos <= path.size()) {
    const std::string::size_type next = path.find('/', pos);
    const std::string part = path.substr(pos, next == std::string::npos
                                                  ? std::string::npos
                                                  : next - pos);
    if (!part.empty()) {
      if (current.empty() || current[current.size() - 1] != '/') current += '/';
      current += part;
      struct stat st;
      if (stat(current.c_str(), &st) != 0) {
        if (mkdir(current.c_str(), 0755) != 0 && errno != EEXIST) return false;
      } else if (!S_ISDIR(st.st_mode)) {
        return false;
      }
    }
    if (next == std::string::npos) break;
    pos = next + 1;
  }
  return true;
}

/// GNOME only starts a desktop launcher after it is marked trusted. KDE does
/// not need this; failure is fine on both.
void markTrusted(const std::string& path) {
  const pid_t pid = fork();
  if (pid == 0) {
    // gio is chatty on filesystems without gvfs metadata; say nothing.
    const int null = open("/dev/null", O_WRONLY);
    if (null >= 0) {
      dup2(null, STDOUT_FILENO);
      dup2(null, STDERR_FILENO);
      close(null);
    }
    execlp("gio", "gio", "set", path.c_str(), "metadata::trusted", "true",
           (char*)nullptr);
    _exit(127);
  }
  if (pid > 0) {
    int status = 0;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {
    }
  }
}

DesktopIconResult writeLauncher(const std::string& folder, bool executable,
                                const std::string& program,
                                const std::string& iconPath) {
  DesktopIconResult result{false, std::string(), std::string()};

  if (program.empty()) {
    result.error = "the executable path is empty";
    return result;
  }
  if (folder.empty()) {
    result.error = "cannot find the shortcut folder (set HOME)";
    return result;
  }
  if (!makeDirectories(folder)) {
    result.error = "cannot create the folder " + folder;
    return result;
  }

  const std::string path = folder + "/" + LAUNCHER_NAME;
  std::string text;
  text += "[Desktop Entry]\n";
  text += "Type=Application\n";
  text += "Version=1.0\n";
  text += "Name=GRAZWORTR\xc3\x84TSEL-Ripper\n";
  text += "Comment=Extract the weekly crossword riddle from a grazer.at PDF\n";
  text += "Exec=" + execValue(program) + "\n";
  text += "Path=" + executableDirectory() + "\n";
  if (!iconPath.empty() && access(iconPath.c_str(), R_OK) == 0)
    text += "Icon=" + iconPath + "\n";
  text += "Terminal=false\n";
  text += "StartupNotify=true\n";
  text += "Categories=Office;\n";
  text += "MimeType=application/pdf;\n";

  FILE* file = std::fopen(path.c_str(), "wb");
  if (!file) {
    result.error = "cannot write " + path + ": " + std::strerror(errno);
    return result;
  }
  const bool written = std::fwrite(text.data(), 1, text.size(), file) ==
                       text.size();
  const bool closed = std::fclose(file) == 0;
  if (!written || !closed) {
    result.error = "cannot write " + path;
    return result;
  }

  if (executable) {
    // Some file managers refuse to launch a .desktop file on the desktop that
    // is not executable; the copy in the application menu does not need it.
    if (chmod(path.c_str(), 0755) != 0) {
      result.error = "cannot make " + path + " executable: " +
                     std::strerror(errno);
      return result;
    }
    markTrusted(path);
  } else {
    chmod(path.c_str(), 0644);
  }

  result.ok = true;
  result.path = path;
  return result;
}

}  // namespace

std::string executablePath() {
  char buf[4096];
  const ssize_t len = readlink("/proc/self/exe", buf, sizeof(buf) - 1);
  if (len <= 0) return std::string();
  return std::string(buf, (size_t)len);
}

DesktopIconResult createDesktopIcon(const std::string& executable,
                                    const std::string& iconPath) {
  return writeLauncher(desktopFolder(), true, executable, iconPath);
}

DesktopIconResult createStartMenuEntry(const std::string& executable,
                                       const std::string& iconPath) {
  return writeLauncher(applicationsFolder(), false, executable, iconPath);
}

#endif  // WIN32
