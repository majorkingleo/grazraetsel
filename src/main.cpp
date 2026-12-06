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
///
/// The name is also the window's app_id on Wayland (FXTopWindow_wayland.cpp
/// passes getAppName() to xdg_toplevel_set_app_id) and the WM_CLASS on X11.
/// Desktops associate a running window with its launcher by matching that
/// against the .desktop file name, so it has to be "grazraetsel", the same
/// stem as packaging/grazraetsel.desktop - otherwise KDE and GNOME show a
/// generic icon for the window and cannot group it with the menu entry.
#define APP_NAME    "grazraetsel"
#define APP_VENDOR  "grazraetsel"

static std::string number(long v) {
  char buf[32];
  std::snprintf(buf, sizeof(buf), "%ld", v);
  return buf;
}

/// Apply one of the built-in theme presets by name; false if unknown.
static bool applyThemePreset(FXApp* app, const FXString& name) {
  FXTheme theme = *app->getTheme();
  FXString key = name;
  key.lower();

  if (key == "classic" || key == "default") theme.setClassic();
  else if (key == "dark") theme.setDark();
  else if (key == "breeze" || key == "breeze-light") theme.setBreezeLight();
  else if (key == "breeze-dark") theme.setBreezeDark();
  else if (key == "breeze-dark-layan" || key == "layan")
    theme.setBreezeDarkLayan();
  else if (key == "bonafides-dark" || key == "bonafides")
    theme.setBonaFidesDark();
  else
    return false;

  app->setTheme(theme);
  return true;
}

/// Command line: a PDF to open, an optional theme preset, optional auto quit.
struct Options {
  FXString pdf;
  FXString theme;
  long autoquit;
  Options() : autoquit(0) {}
};

static Options parseOptions(int argc, char** argv) {
  Options opt;
  for (int i = 1; i < argc; i++) {
    const FXString arg(argv[i]);
    if (arg == "--theme" && i + 1 < argc) {
      opt.theme = FXString(argv[++i]);
    } else if (arg == "--quit-after-ms" && i + 1 < argc) {
      opt.autoquit = std::atol(argv[++i]);
    } else if (FXStat::isFile(arg)) {
      opt.pdf = arg;
    }
  }
  return opt;
}

static int runApp(int argc, char** argv) {
  diagInstallCrashHandler();

  // Deliberately on the heap and never deleted: FXApp's Win32 destructor closes
  // the display and then destroys the remaining windows, which calls back into
  // the already closed display and crashes (null FXDisplay -> FXHash lookup).
  // FOX itself avoids this by calling exit() from its quit handler, which skips
  // all destructors. The process exit reclaims everything.
  FXApp* app = new FXApp(APP_NAME, APP_VENDOR);

  // Only built-in FOX presets, never a theme file from the desktop. The Theme
  // menu offers all of them; Breeze Light is the default for a fresh start.
  const FXbool themed = app->setAllowedThemes(THEME_PRESET_ALL,
                                              THEME_PRESET_BREEZE);

  app->init(argc, argv);

  // FXApp::init() applies the stored selection, or "auto" (which follows the
  // desktop colour scheme and would pick a dark preset on a dark desktop).
  // Without a stored choice, start with Breeze Light as asked.
  const FXString stored =
      app->reg().readStringEntry("SETTINGS", "theme", nullptr);
  if (stored.empty() || stored == "auto") {
    applyThemePreset(app, "breeze");
    app->reg().writeStringEntry("SETTINGS", "theme", "breeze");
    // Flushed here as well; see MainWindow::onTheme().  An explicit
    // --theme on the command line is deliberately not written back.
    app->reg().write();
  }

  // "--theme dark" overrides the stored selection for this run only.
  const Options opt = parseOptions(argc, argv);
  if (!opt.theme.empty() && !applyThemePreset(app, opt.theme))
    diagLog("  unknown theme: " + std::string(opt.theme.text()));

  diagLog("grazraetsel starting");
  diagLog("  FOX " + number(FOX_MAJOR) + "." + number(FOX_MINOR) + "." +
          number(FOX_LEVEL));
  diagLog("  built-in presets only: " + std::string(themed ? "yes" : "no") +
          ", theme " + std::string(app->reg()
                                       .readStringEntry("SETTINGS", "theme",
                                                        "breeze")));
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
  if (!opt.pdf.empty()) window->openPdf(opt.pdf);

  // Test hook: quit through the normal path after N milliseconds. Used by
  // scripts/wine-quit-test.sh to exercise the shutdown without depending on
  // the window manager's close request.
  if (opt.autoquit > 0)
    app->addTimeout(window, MainWindow::ID_QUIT,
                    (FXTime)opt.autoquit * 1000000);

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
