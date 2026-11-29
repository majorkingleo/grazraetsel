/********************************************************************************
*                                                                               *
*   G R A Z R A E T S E L   --   application entry point                        *
*                                                                               *
********************************************************************************/
#include "fx.h"

#include "diag.h"
#include "mainwindow.h"

#include <cstdio>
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
  FXApp app(APP_NAME, APP_VENDOR);

  // The requirement is a *built-in* FOX theme, not whatever the desktop or the
  // Windows registry suggests. Restricting the allowed presets to CLASSIC
  // before init() makes FXApp refuse any other theme and fall back to the
  // compiled-in classic palette.
  const FXbool themed = app.setAllowedThemes(THEME_PRESET_CLASSIC);

  app.init(argc, argv);

  diagLog("grazraetsel " APP_NAME " starting");
  diagLog("  FOX " + number(FOX_MAJOR) + "." + number(FOX_MINOR) + "." +
          number(FOX_LEVEL));
  diagLog("  classic theme enforced: " + std::string(themed ? "yes" : "no"));
  diagLog("  dpi: " + number(app.getDPI()) + ", awareness " +
          number(app.getDPIAwareness()) + ", display scale " +
          number((long)(app.getDisplayScale() * 100)) + "%");
  diagLog("  screen: " + number(app.getRootWindow()->getWidth()) + "x" +
          number(app.getRootWindow()->getHeight()));

  MainWindow* window = new MainWindow(&app);
  app.create();
  window->show(PLACEMENT_SCREEN);

  diagLog("  window: " + number(window->getWidth()) + "x" +
          number(window->getHeight()) + " shown=" +
          (window->shown() ? "yes" : "no"));

  // "grazraetsel.exe riddle.pdf" or a file dropped onto the icon opens that
  // PDF straight away.
  for (int i = 1; i < argc; i++) {
    const FXString path = FXString(argv[i]);
    if (FXStat::isFile(path)) {
      window->openPdf(path);
      break;
    }
  }

  const int result = app.run();
  diagLog("  event loop finished: " + number(result));
  diagLog("  log: " + diagPath());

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
