/*
 * create-shortcut.cc - create a Windows desktop or start menu shortcut (.lnk).
 *
 * Build with MinGW-w64, from Linux or Windows:
 *
 *   x86_64-w64-mingw32-g++ -std=c++17 -municode -O2 -o create-shortcut.exe \
 *     create-shortcut.cc -lole32 -luuid -lshell32
 *
 * Usage:
 *
 *   create-shortcut.exe --target 'C:\path\app.exe' --link 'My App.lnk'
 *                       [--args '--theme breeze'] [--dir 'C:\path']
 *                       [--icon 'C:\path\app.ico'[,INDEX]]
 *                       [--description 'What it does']
 *                       [--start-menu] [--all-users]
 *
 * Without --icon the shortcut shows the icon embedded in the target exe.
 * Without --start-menu the .lnk goes to the current user's Desktop.
 * --all-users writes to the common desktop/start menu (needs admin rights).
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>

#include <cstdio>
#include <cstdlib>
#include <cwchar>
#include <string>
#include <vector>

namespace {

std::wstring knownFolder(REFKNOWNFOLDERID id) {
  PWSTR p = nullptr;
  std::wstring out;
  if (SUCCEEDED(SHGetKnownFolderPath(id, KF_FLAG_DEFAULT, nullptr, &p))) {
    out.assign(p);
    CoTaskMemFree(p);
  }
  return out;
}

/// Parent directory of a file path, for the default working directory.
std::wstring parentDir(const std::wstring& file) {
  const std::wstring::size_type cut = file.find_last_of(L"\\/");
  return (cut == std::wstring::npos) ? std::wstring() : file.substr(0, cut);
}

bool createShortcut(const std::wstring& target, const std::wstring& args,
                    const std::wstring& linkPath, const std::wstring& workdir,
                    const std::wstring& description,
                    const std::wstring& iconFile, int iconIndex) {
  IShellLinkW* link = nullptr;
  IPersistFile* file = nullptr;
  bool ok = false;

  HRESULT hr = CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_IShellLinkW, reinterpret_cast<void**>(&link));
  if (FAILED(hr)) {
    std::fwprintf(stderr, L"CoCreateInstance: 0x%08lX\n", static_cast<unsigned long>(hr));
    return false;
  }

  link->SetPath(target.c_str());
  if (!args.empty()) link->SetArguments(args.c_str());
  if (!workdir.empty()) link->SetWorkingDirectory(workdir.c_str());
  if (!description.empty()) link->SetDescription(description.c_str());
  if (!iconFile.empty()) link->SetIconLocation(iconFile.c_str(), iconIndex);

  hr = link->QueryInterface(IID_IPersistFile, reinterpret_cast<void**>(&file));
  if (SUCCEEDED(hr)) {
    ok = SUCCEEDED(file->Save(linkPath.c_str(), TRUE));
    if (!ok) std::fwprintf(stderr, L"IPersistFile::Save: 0x%08lX\n",
                           static_cast<unsigned long>(hr));
    file->Release();
  }
  link->Release();
  return ok;
}

bool parseIcon(const std::wstring& arg, std::wstring& file, int& index) {
  file = arg;
  index = 0;
  const std::wstring::size_type comma = arg.find_last_of(L',');
  if (comma == std::wstring::npos) return true;
  const std::wstring tail = arg.substr(comma + 1);
  wchar_t* end = nullptr;
  const long v = std::wcstol(tail.c_str(), &end, 10);
  if (!end || *end) return false;
  file = arg.substr(0, comma);
  index = static_cast<int>(v);
  return true;
}

}  // namespace

int wmain(int argc, wchar_t** argv) {
  std::wstring target, linkName, args, workdir, iconArg, description;
  bool startMenu = false, allUsers = false;

  for (int i = 1; i < argc; i++) {
    const std::wstring opt = argv[i];
    const bool hasValue = (i + 1 < argc);
    if (opt == L"--target" && hasValue) target = argv[++i];
    else if (opt == L"--link" && hasValue) linkName = argv[++i];
    else if (opt == L"--args" && hasValue) args = argv[++i];
    else if (opt == L"--dir" && hasValue) workdir = argv[++i];
    else if (opt == L"--icon" && hasValue) iconArg = argv[++i];
    else if (opt == L"--description" && hasValue) description = argv[++i];
    else if (opt == L"--start-menu") startMenu = true;
    else if (opt == L"--all-users") allUsers = true;
    else {
      std::fwprintf(stderr, L"unknown or incomplete option: %ls\n", opt.c_str());
      return 2;
    }
  }
  if (target.empty() || linkName.empty()) {
    std::fwprintf(stderr, L"usage: %ls --target FILE --link NAME.lnk [...]\n", argv[0]);
    return 2;
  }

  // A COM apartment is required on this thread. RPC_E_CHANGED_MODE means the
  // thread is already initialized in another mode: use it and do not uninit.
  const HRESULT com = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED |
                                                  COINIT_DISABLE_OLE1DDE);
  const bool ownCom = SUCCEEDED(com);
  if (FAILED(com) && com != RPC_E_CHANGED_MODE) {
    std::fwprintf(stderr, L"CoInitializeEx: 0x%08lX\n", static_cast<unsigned long>(com));
    return 1;
  }

  REFKNOWNFOLDERID folder =
      startMenu ? (allUsers ? FOLDERID_CommonPrograms : FOLDERID_Programs)
                : (allUsers ? FOLDERID_PublicDesktop : FOLDERID_Desktop);
  const std::wstring dir = knownFolder(folder);
  if (dir.empty()) {
    std::fwprintf(stderr, L"cannot resolve the shortcut folder\n");
    if (ownCom) CoUninitialize();
    return 1;
  }

  std::wstring iconFile;
  int iconIndex = 0;
  if (!iconArg.empty() && !parseIcon(iconArg, iconFile, iconIndex)) {
    std::fwprintf(stderr, L"bad --icon value: %ls\n", iconArg.c_str());
    if (ownCom) CoUninitialize();
    return 2;
  }
  if (workdir.empty()) workdir = parentDir(target);

  const std::wstring linkPath = dir + L"\\" + linkName;
  const bool ok = createShortcut(target, args, linkPath, workdir, description,
                                 iconFile, iconIndex);
  if (ok) {
    std::wprintf(L"%ls\n", linkPath.c_str());
    // The shell usually notices the new file by itself; this makes an already
    // open desktop window repaint without waiting for the next refresh.
    SHChangeNotify(SHCNE_CREATE, SHCNF_PATHW, linkPath.c_str(), nullptr);
  }
  if (ownCom) CoUninitialize();
  return ok ? 0 : 1;
}
