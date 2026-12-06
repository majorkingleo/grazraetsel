/********************************************************************************
*                                                                               *
*   G R A Z R A E T S E L   --   diagnostics                                    *
*                                                                               *
*   A GUI subsystem program has no console, so an exception on a strange        *
*   machine would otherwise kill the app without a single visible word.         *
*   Everything interesting goes into a small log file and, for fatal errors,    *
*   into a message box.                                                         *
*                                                                               *
********************************************************************************/
#ifndef DIAG_H
#define DIAG_H

#include <string>

/// Path of the log file ($XDG_STATE_HOME/grazraetsel/grazraetsel.log on
/// Linux, %TEMP%\grazraetsel.log on Windows).
std::string diagPath();

/// Append one line to the log file; the file is truncated by the first call.
/// Thread safety is not needed here, the GUI is single threaded.
void diagLog(const std::string& text);

/// Show an error box (no-op text output on non-Windows).
void diagShowError(const std::string& caption, const std::string& text);

/// Log the faulting module when the process dies from an access violation.
/// Without it a crash under Windows/Wine reports a bare address.
void diagInstallCrashHandler();

#endif
