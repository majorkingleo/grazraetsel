/********************************************************************************
*                                                                               *
*   G R A Z R A E T S E L   --   diagnostics                                    *
*                                                                               *
********************************************************************************/
#include "diag.h"

#include <cstdio>
#include <cstring>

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
std::string utf8(const wchar_t* wide, int len) {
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
  return "/tmp/grazraetsel.log";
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
