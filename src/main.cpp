/********************************************************************************
*                                                                               *
*   G R A Z R A E T S E L   --   application entry point                        *
*                                                                               *
********************************************************************************/
#include "fx.h"

#include "diag.h"
#include "mainwindow.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <exception>

/// Application name and vendor; FOX uses them for its per-application
/// registry/INI file, so keep them stable.
#define APP_NAME    "RiddleRipper"
#define APP_VENDOR  "grazraetsel"

static std::string number(long v) {
  char buf[32];
  std::snprintf(buf, sizeof(buf), "%ld", v);
  return buf;
}

static int runApp(int argc, char** argv) {
  diagInstallCrashHandler();

  // Deliberately on the heap and never deleted: FXApp's Win32 destructor closes
  // the display and then destroys the remaining windows, which calls back into
  // the already closed display and crashes (null FXDisplay -> FXHash lookup).
  // FOX itself avoids this by calling exit() from its quit handler, which skips
  // all destructors. The process exit reclaims everything.
  FXApp* app = new FXApp(APP_NAME, APP_VENDOR);

  // The requirement is a *built-in* FOX theme, not whatever the desktop or the
  // Windows registry suggests. Restricting the allowed presets to CLASSIC
  // before init() makes FXApp refuse any other theme and fall back to the
  // compiled-in classic palette.
  const FXbool themed = app->setAllowedThemes(THEME_PRESET_CLASSIC);

  app->init(argc, argv);

  diagLog("grazraetsel " APP_NAME " starting");
  diagLog("  FOX " + number(FOX_MAJOR) + "." + number(FOX_MINOR) + "." +
          number(FOX_LEVEL));
  diagLog("  classic theme enforced: " + std::string(themed ? "yes" : "no"));
  diagLog("  dpi: " + number(app->getDPI()) + ", awareness " +
          number(app->getDPIAwareness()) + ", display scale " +
          number((long)(app->getDisplayScale() * 100)) + "%");
  diagLog("  screen: " + number(app->getRootWindow()->getWidth()) + "x" +
          number(app->getRootWindow()->getHeight()));

  MainWindow* window = new MainWindow(app);
  app->create();
  window->show(PLACEMENT_SCREEN);

  diagLog("  window: " + number(window->getWidth()) + "x" +
          number(window->getHeight()) + " shown=" +
          (window->shown() ? "yes" : "no"));

  // "grazraetsel.exe riddle.pdf" or a file dropped onto the icon opens that
  // PDF straight away.
  long autoquit = 0;
  for (int i = 1; i < argc; i++) {
    const FXString& arg = FXString(argv[i]);
    if (arg == "--quit-after-ms" && i + 1 < argc) {
      autoquit = std::atol(argv[++i]);
      continue;
    }
    if (FXStat::isFile(arg)) {
      window->openPdf(arg);
      continue;
    }
  }

  // Test hook: quit through the normal path after N milliseconds. Used by
  // scripts/wine-quit-test.sh to exercise the shutdown without depending on
  // the window manager's close request.
  if (autoquit > 0)
    app->addTimeout(window, MainWindow::ID_QUIT, (FXTime)autoquit * 1000000);

  const int result = app->run();
  diagLog("  event loop finished: " + number(result));

  // The window is not owned by the application object.
  delete window;
  return result;
}

int main(int argc, char** argv) {
  // A GUI subsystem binary has no console: without this, a resource problem
  // would abort the program silently and the user would see at best an empty
  // window frame.
  try {
    return runApp(argc, argv);
  } catch (const FXException& e) {
    diagShowError("GRAZWORTR\xc3\x84TSEL-Ripper",
                  std::string("FOX reported a problem:\n\n") + e.what() +
                      "\n\nDetails were written to:\n" + diagPath());
    return 1;
  } catch (const std::exception& e) {
    diagShowError("GRAZWORTR\xc3\x84TSEL-Ripper",
                  std::string("The program failed:\n\n") + e.what() +
                      "\n\nDetails were written to:\n" + diagPath());
    return 1;
  }
}
