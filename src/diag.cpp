/********************************************************************************
*                                                                               *
*   G R A Z R A E T S E L   --   diagnostics                                    *
*                                                                               *
********************************************************************************/
#include "diag.h"

#include <cstdio>
#include <cstring>
#include <string>

#ifndef WIN32
#include "paths.h"  // the log lives in $XDG_STATE_HOME
#endif

#ifdef WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif

namespace {

bool logTruncated = false;

#ifdef WIN32
/// Convert a wide string to UTF-8.
static std::string utf8(const wchar_t* wide, int len) {
  if (len <= 0) return std::string();
  std::string out((size_t)len * 4 + 1, '\0');
  const int n = WideCharToMultiByte(CP_UTF8, 0, wide, len, &out[0],
                                    (int)out.size() - 1, nullptr, nullptr);
  if (n <= 0) return std::string();
  out.resize((size_t)n);
  return out;
}

/// Temp directory, then the directory of the executable, then the current one.
std::string logPath() {
  wchar_t buf[MAX_PATH + 1];

  const DWORD tlen = GetTempPathW(MAX_PATH, buf);
  if (tlen > 0 && tlen < MAX_PATH) {
    std::string dir = utf8(buf, (int)tlen);
    if (!dir.empty() && dir.back() != '\\' && dir.back() != '/') dir += '\\';
    return dir + "grazraetsel.log";
  }

  const DWORD elen = GetModuleFileNameW(nullptr, buf, MAX_PATH);
  if (elen > 0 && elen < MAX_PATH) {
    std::string exe = utf8(buf, (int)elen);
    const size_t cut = exe.find_last_of("\\/");
    if (cut != std::string::npos) return exe.substr(0, cut + 1) + "grazraetsel.log";
  }

  return "grazraetsel.log";
}
#endif

}  // namespace

std::string diagPath() {
#ifdef WIN32
  static const std::string path = logPath();
  return path;
#else
  // $XDG_STATE_HOME/grazraetsel/grazraetsel.log, default
  // ~/.local/state/grazraetsel/. Not /tmp: the log has to survive a reboot,
  // otherwise it cannot explain a crash that happened before it. When $HOME is
  // unknown the temp directory stays the last resort.
  static const std::string path = [] {
    const std::string dir = grz::stateDir();
    if (dir.empty()) return std::string("/tmp/grazraetsel.log");
    return dir + "/grazraetsel.log";
  }();
  return path;
#endif
}

void diagLog(const std::string& text) {
  const std::string path = diagPath();
  FILE* f = std::fopen(path.c_str(), logTruncated ? "ab" : "wb");
  if (!f) return;
  logTruncated = true;
  std::fputs(text.c_str(), f);
  std::fputc('\n', f);
  std::fclose(f);
}

#ifdef WIN32
namespace {

std::string hex(uintptr_t v) {
  char buf[32];
  std::snprintf(buf, sizeof(buf), "0x%llX", (unsigned long long)v);
  return buf;
}

/// Name of the module that contains address, plus the offset inside it.
std::string describeAddress(uintptr_t address) {
  HMODULE module = nullptr;
  if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                              GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                          (LPCWSTR)address, &module) ||
      !module)
    return "no module";

  wchar_t name[MAX_PATH + 1] = {0};
  GetModuleFileNameW(module, name, MAX_PATH);
  const std::string file = utf8(name, (int)wcslen(name));
  const std::string base = file.find_last_of("\\/") == std::string::npos
                               ? file
                               : file.substr(file.find_last_of("\\/") + 1);
  return base + "+" + hex((uintptr_t)address - (uintptr_t)module) + " (base " +
         hex((uintptr_t)module) + ")";
}

LONG WINAPI crashFilter(EXCEPTION_POINTERS* info) {
  const EXCEPTION_RECORD* rec = info ? info->ExceptionRecord : nullptr;
  if (rec) {
    diagLog("  *** unhandled exception " + hex(rec->ExceptionCode) +
            " at " + describeAddress((uintptr_t)rec->ExceptionAddress));
    for (DWORD i = 0; i < rec->NumberParameters && i < 2; i++)
      diagLog("      parameter " + std::to_string(i) + ": " +
              hex((uintptr_t)rec->ExceptionInformation[i]));

    // A short call stack: each frame is reported as module+offset so it can be
    // mapped back with objdump even without debug symbols.
    void* frames[24] = {0};
    const USHORT count = RtlCaptureStackBackTrace(0, 24, frames, nullptr);
    for (USHORT i = 0; i < count; i++)
      diagLog("      frame " + std::to_string(i) + ": " +
              describeAddress((uintptr_t)frames[i]));
  }
  return EXCEPTION_EXECUTE_HANDLER;  // terminate without the debugger popup
}

}  // namespace
#endif

void diagInstallCrashHandler() {
#ifdef WIN32
  SetUnhandledExceptionFilter(crashFilter);
#endif
}

void diagShowError(const std::string& caption, const std::string& text) {
  diagLog("ERROR: " + caption + ": " + text);
#ifdef WIN32
  const int clen = MultiByteToWideChar(CP_UTF8, 0, caption.c_str(), -1, nullptr, 0);
  const int tlen = MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, nullptr, 0);
  if (clen <= 0 || tlen <= 0) return;
  wchar_t* wcap = new wchar_t[(size_t)clen];
  wchar_t* wtext = new wchar_t[(size_t)tlen];
  MultiByteToWideChar(CP_UTF8, 0, caption.c_str(), -1, wcap, clen);
  MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, wtext, tlen);
  MessageBoxW(nullptr, wtext, wcap, MB_OK | MB_ICONERROR);
  delete[] wcap;
  delete[] wtext;
#else
  std::fprintf(stderr, "%s: %s\n", caption.c_str(), text.c_str());
#endif
}
