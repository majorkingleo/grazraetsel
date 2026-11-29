/********************************************************************************
*                                                                               *
*   G R A Z R A E T S E L   --   application entry point                        *
*                                                                               *
********************************************************************************/
#include "fx.h"

#include "mainwindow.h"

#include <cstdio>

/// Application name and vendor; FOX uses them for its per-application
/// registry/INI file, so keep them stable.
#define APP_NAME    "RiddleRipper"
#define APP_VENDOR  "grazraetsel"

static int runApp(int argc, char** argv) {
  FXApp app(APP_NAME, APP_VENDOR);

  // The requirement is a *built-in* FOX theme, not whatever the desktop or the
  // Windows registry suggests. Restricting the allowed presets to CLASSIC
  // before init() makes FXApp refuse any other theme and fall back to the
  // compiled-in classic palette.
  app.setAllowedThemes(THEME_PRESET_CLASSIC);

  app.init(argc, argv);

  MainWindow* window = new MainWindow(&app);
  app.create();
  window->show(PLACEMENT_SCREEN);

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

  // The window is not owned by the application object.
  delete window;
  return result;
}

int main(int argc, char** argv) {
  // FOX reports resource problems as exceptions; without this the message is
  // lost on Windows, where the runtime prints only the type name.
  try {
    return runApp(argc, argv);
  } catch (const FXException& e) {
    std::fprintf(stderr, "FOX exception: %s\n", e.what());
    return 1;
  } catch (const std::exception& e) {
    std::fprintf(stderr, "error: %s\n", e.what());
    return 1;
  }
}
