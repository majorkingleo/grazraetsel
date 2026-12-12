/********************************************************************************
*                                                                               *
*   G R A Z R A E T S E L   --   main window                                    *
*                                                                               *
********************************************************************************/
#include "fx.h"

#include "appicon.h"
#include "desktopicon.h"
#include "diag.h"
#include "mainwindow.h"
#include "paths.h"
#include "version.h"

#include <mupdf/fitz/version.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

#ifdef WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <shellapi.h>
#else
#include <cerrno>
#include <sys/wait.h>
#include <unistd.h>
#endif

FXDEFMAP(MainWindow) MainWindowMap[] = {
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_OPEN,        MainWindow::onOpen),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_FIND,        MainWindow::onFind),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_SAVE_AS,     MainWindow::onSaveAs),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_OPEN_VIEWER, MainWindow::onOpenViewer),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_ABOUT,       MainWindow::onAbout),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_RESET_BOX,   MainWindow::onResetBox),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_SOURCE_SIZE, MainWindow::onSourceSize),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_PAGE,        MainWindow::onPage),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_CROP,        MainWindow::onCropChanged),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_CREATE_DESKTOP,
            MainWindow::onCreateDesktopIcon),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_CREATE_START_MENU,
            MainWindow::onCreateStartMenuEntry),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_QUIT,        MainWindow::onQuit),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_THEME_CLASSIC, MainWindow::onTheme),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_THEME_DARK,    MainWindow::onTheme),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_THEME_BREEZE,  MainWindow::onTheme),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_THEME_BREEZE_DARK, MainWindow::onTheme),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_THEME_BREEZE_DARK_LAYAN, MainWindow::onTheme),
  FXMAPFUNC(SEL_COMMAND, MainWindow::ID_THEME_BONAFIDES_DARK, MainWindow::onTheme),
  FXMAPFUNC(SEL_CLOSE, 0,                            MainWindow::onQuit),
  FXMAPFUNC(SEL_TIMEOUT, MainWindow::ID_QUIT,        MainWindow::onQuit),
  FXMAPFUNC(SEL_CONFIGURE, 0,                        MainWindow::onConfigure),
  FXMAPFUNC(SEL_TIMEOUT, MainWindow::ID_RERENDER,    MainWindow::onRerender),
  FXMAPFUNC(SEL_DND_ENTER, 0,                        MainWindow::onDNDEnter),
  FXMAPFUNC(SEL_DND_MOTION, 0,                       MainWindow::onDNDMotion),
  FXMAPFUNC(SEL_DND_LEAVE, 0,                        MainWindow::onDNDLeave),
  FXMAPFUNC(SEL_DND_DROP, 0,                         MainWindow::onDNDDrop),
  };

FXIMPLEMENT(MainWindow, FXMainWindow, MainWindowMap, ARRAYNUMBER(MainWindowMap))

/// Software-rendered preview: how many pixels wide the render request may be.
enum { PREVIEW_MAX_WIDTH = 2400 };

/// Delay before a resize triggers a new preview render (nanoseconds).
static const FXTime RERENDER_DELAY = 150000000;  // 150 ms


/********************************************************************************
* Platform helpers
********************************************************************************/

#ifdef WIN32
/// Locale independent "%.1f"-style formatting for the text fields.
static FXString formatPoints(double v) {
  char buf[64];
  std::snprintf(buf, sizeof(buf), "%.1f", v);
  return FXString(buf);
}

/// Hand a file to the default application registered for it (ShellExecute).
static bool shellOpen(const FXString& path) {
  const int len = MultiByteToWideChar(CP_UTF8, 0, path.text(), -1, nullptr, 0);
  if (len <= 0) return false;

  wchar_t* wide = new wchar_t[(size_t)len];
  MultiByteToWideChar(CP_UTF8, 0, path.text(), -1, wide, len);
  const HINSTANCE result =
      ShellExecuteW(nullptr, L"open", wide, nullptr, nullptr, SW_SHOWNORMAL);
  delete[] wide;
  return (INT_PTR)result > 32;
}
#else
/// Hand a file to the default application (xdg-open, freedesktop.org).
/// Double fork: xdg-open may take a while, and the GUI must neither wait for
/// it nor keep a zombie around.
static bool shellOpen(const FXString& path) {
  const pid_t pid = fork();
  if (pid < 0) return false;
  if (pid == 0) {
    setsid();
    if (fork() != 0) _exit(0);  // the intermediate child returns at once
    execlp("xdg-open", "xdg-open", path.text(), (char*)nullptr);
    _exit(127);
  }
  int status = 0;
  while (waitpid(pid, &status, 0) < 0) {
    if (errno != EINTR) return false;
  }
  return WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

static FXString formatPoints(double v) {
  char buf[64];
  std::snprintf(buf, sizeof(buf), "%.1f", v);
  return FXString(buf);
}
#endif


/// "file:///C:/dir/with%20space.pdf" -> "C:/dir/with space.pdf"
static FXString uriToPath(const FXString& uri) {
  FXString s = uri;
  if (s.length() >= 7 && FXString::comparecase(s.left(7).text(), "file://") == 0)
    s = s.right(s.length() - 7);
  // Drop the leading slash of "/C:/..." on Windows style paths.
  if (s.length() > 2 && s[0] == '/' && s[2] == ':') s = s.right(s.length() - 1);
  return FXURL::decode(s);
}


/********************************************************************************
* Construction
********************************************************************************/

/// For the FOX object factory (FXIMPLEMENT); never called directly.
MainWindow::MainWindow()
  : FXMainWindow(), menubar(nullptr), appIcon(nullptr), appMiniIcon(nullptr),
    themeClassic(nullptr), themeDark(nullptr),
    themeBreeze(nullptr), themeBreezeDark(nullptr),
    themeBreezeDarkLayan(nullptr), themeBonaFidesDark(nullptr),
    themePreset(THEME_PRESET_CLASSIC),
    fileLabel(nullptr), pageSpinner(nullptr), view(nullptr),
    emptyHint(nullptr), boxX0(nullptr), boxY0(nullptr),
    boxX1(nullptr), boxY1(nullptr), padField(nullptr), outWField(nullptr),
    outHField(nullptr), status(nullptr), previewImage(nullptr), sourceW(0),
    sourceH(0), rerenderToken(nullptr) {}

MainWindow::MainWindow(FXApp* a)
  : FXMainWindow(a, "GRAZWORTR\xc3\x84TSEL-Ripper", nullptr, nullptr, DECOR_ALL,
                 0, 0, 940, 720),
    menubar(nullptr), appIcon(nullptr), appMiniIcon(nullptr),
    themeClassic(nullptr), themeDark(nullptr),
    themeBreeze(nullptr), themeBreezeDark(nullptr),
    themeBreezeDarkLayan(nullptr), themeBonaFidesDark(nullptr),
    themePreset(THEME_PRESET_CLASSIC),
    fileLabel(nullptr), pageSpinner(nullptr), view(nullptr), emptyHint(nullptr),
    boxX0(nullptr), boxY0(nullptr), boxX1(nullptr), boxY1(nullptr),
    padField(nullptr), outWField(nullptr), outHField(nullptr), status(nullptr),
    previewImage(nullptr), sourceW(0), sourceH(0), rerenderToken(nullptr) {
  FXVerticalFrame* root =
      new FXVerticalFrame(this, LAYOUT_FILL_X | LAYOUT_FILL_Y, 0, 0, 0, 0, 0, 0,
                          0, 0, 0, 0);

  // ---- window icon ---------------------------------------------------------
  // The Uhrturm artwork (CC BY-SA 4.0, see NOTICE.md) is embedded as vector
  // source, so FOX rasterises a sharp copy for the title bar, the task bar and
  // every DPI.
  appIcon = new FXSVGIcon(getApp(), appicon, FXRGB(192, 192, 192), 0, 64, 64);
  appMiniIcon = new FXSVGIcon(getApp(), appicon, FXRGB(192, 192, 192), 0, 32, 32);
  setIcon(appIcon);
  setMiniIcon(appMiniIcon);

  // ---- menu ----------------------------------------------------------------
  menubar = new FXMenuBar(root, LAYOUT_FILL_X | FRAME_RAISED);

  FXMenuPane* fileMenu = new FXMenuPane(this);
  new FXMenuCommand(fileMenu, "&Open PDF...\tCtrl-O", nullptr, this, ID_OPEN);
  new FXMenuCommand(fileMenu, "&Find GRAZWORTRAETSEL\tCtrl-F", nullptr, this,
                    ID_FIND);
  new FXMenuSeparator(fileMenu);
  new FXMenuCommand(fileMenu, "&Save as...\tCtrl-S", nullptr, this, ID_SAVE_AS);
  new FXMenuCommand(fileMenu, "Open in &viewer\tCtrl-R", nullptr, this,
                    ID_OPEN_VIEWER);
  new FXMenuSeparator(fileMenu);
  new FXMenuCommand(fileMenu, "Create Desktop &Icon", nullptr, this,
                    ID_CREATE_DESKTOP);
  new FXMenuCommand(fileMenu, "Create &Start Menu Entry", nullptr, this,
                    ID_CREATE_START_MENU);
  new FXMenuCommand(fileMenu, "&Quit\tCtrl-Q", nullptr, this, ID_QUIT);
  new FXMenuTitle(menubar, "&File", nullptr, fileMenu);

  // Theme selection, same presets and same mechanism as the FOX chart demo:
  // copy the current theme, apply a preset, remember the name for the next
  // start, and let FXApp relayout every window.
  FXMenuPane* themeMenu = new FXMenuPane(this);
  themeClassic = new FXMenuRadio(themeMenu, "FOX &default",
                                 this, ID_THEME_CLASSIC);
  themeDark = new FXMenuRadio(themeMenu, "FOX &dark", this, ID_THEME_DARK);
  themeBreeze = new FXMenuRadio(themeMenu, "FOX &Breeze Light",
                                this, ID_THEME_BREEZE);
  themeBreezeDark = new FXMenuRadio(themeMenu, "FOX Breeze D&ark",
                                    this, ID_THEME_BREEZE_DARK);
  themeBreezeDarkLayan = new FXMenuRadio(themeMenu, "FOX Breeze Dark &Layan",
                                         this, ID_THEME_BREEZE_DARK_LAYAN);
  themeBonaFidesDark = new FXMenuRadio(themeMenu, "FOX &BonaFides Dark",
                                       this, ID_THEME_BONAFIDES_DARK);
  new FXMenuTitle(menubar, "&Theme", nullptr, themeMenu);

  FXMenuPane* helpMenu = new FXMenuPane(this);
  new FXMenuCommand(helpMenu, "&About...", nullptr, this, ID_ABOUT);
  new FXMenuTitle(menubar, "&Help", nullptr, helpMenu);

  // ---- toolbar -------------------------------------------------------------
  FXHorizontalFrame* bar =
      new FXHorizontalFrame(root, LAYOUT_FILL_X | FRAME_RAISED, 0, 0, 0, 0, 4, 4,
                            2, 2, 4, 4);
  new FXButton(bar, "&Open...", nullptr, this, ID_OPEN,
               FRAME_RAISED | FRAME_THICK | LAYOUT_CENTER_Y, 0, 0, 0, 0, 6, 6,
               3, 3);

  fileLabel = new FXLabel(bar, "Drop a grazer.at PDF here", nullptr,
                          LAYOUT_FILL_X | LAYOUT_CENTER_Y | JUSTIFY_LEFT);

  new FXLabel(bar, "Page:", nullptr, LAYOUT_CENTER_Y);
  pageSpinner = new FXSpinner(bar, 5, this, ID_PAGE, SPIN_NORMAL | FRAME_SUNKEN |
                                                        FRAME_THICK, 0, 0, 0, 0);
  pageSpinner->setRange(1, 9999);
  pageSpinner->setValue(RIDDLE_DEFAULT_PAGE);

  new FXButton(bar, "&Find riddle", nullptr, this, ID_FIND,
               FRAME_RAISED | FRAME_THICK | LAYOUT_CENTER_Y, 0, 0, 0, 0, 6, 6,
               3, 3);

  // ---- body: preview | settings -------------------------------------------
  // A plain horizontal frame instead of FXSplitter: the splitter sizes its
  // panes from the children's creation-time widths, which left the preview at
  // zero width in this layout.
  FXHorizontalFrame* body =
      new FXHorizontalFrame(root, LAYOUT_FILL_X | LAYOUT_FILL_Y, 0, 0, 0, 0, 0,
                            0, 0, 0, 0, 0);

  // Until a PDF is loaded the preview area shows a hint instead of an empty
  // grey box, so "nothing drawn yet" cannot be mistaken for a broken window.
  emptyHint = new FXLabel(body,
                          "Drop a grazer.at PDF here\n"
                          "or use File > Open...",
                          nullptr,
                          FRAME_SUNKEN | LAYOUT_FILL_X | LAYOUT_FILL_Y |
                              JUSTIFY_CENTER_X | JUSTIFY_CENTER_Y);
  emptyHint->setTextColor(getApp()->getTheme()->color(ROLE_TEXT_DISABLED));

  view = new FXImageView(body, nullptr, nullptr, 0,
                         FRAME_SUNKEN | LAYOUT_FILL_X | LAYOUT_FILL_Y |
                             IMAGEVIEW_CENTER_X | IMAGEVIEW_CENTER_Y);

  FXVerticalFrame* settings =
      new FXVerticalFrame(body, FRAME_RAISED | LAYOUT_FILL_Y |
                                    LAYOUT_FIX_WIDTH,
                          0, 0, 330, 0, 6, 6, 6, 6, 4, 4);

  // Crop rectangle.
  FXGroupBox* cropGroup =
      new FXGroupBox(settings, "Crop rectangle (pt, from top-left)",
                     FRAME_GROOVE | LAYOUT_FILL_X, 0, 0, 0, 0, 6, 6, 4, 4);

  // A matrix instead of one horizontal frame per line: the labels and the
  // fields then share their column widths, so x0/y top, x1/y bot and pad line
  // up no matter how long a label or how wide a theme makes a field.
  FXMatrix* cropGrid =
      new FXMatrix(cropGroup, 4, MATRIX_BY_COLUMNS | LAYOUT_FILL_X, 0, 0, 0, 0,
                   0, 0, 0, 0, 4, 4);
  new FXLabel(cropGrid, "x0:", nullptr, LAYOUT_CENTER_Y | JUSTIFY_RIGHT);
  boxX0 = new FXTextField(cropGrid, 7, this, ID_CROP,
                          TEXTFIELD_REAL | FRAME_SUNKEN | FRAME_THICK |
                              JUSTIFY_RIGHT,
                          0, 0, 0, 0);
  new FXLabel(cropGrid, "y top:", nullptr, LAYOUT_CENTER_Y | JUSTIFY_RIGHT);
  boxY0 = new FXTextField(cropGrid, 7, this, ID_CROP,
                          TEXTFIELD_REAL | FRAME_SUNKEN | FRAME_THICK |
                              JUSTIFY_RIGHT,
                          0, 0, 0, 0);
  new FXLabel(cropGrid, "x1:", nullptr, LAYOUT_CENTER_Y | JUSTIFY_RIGHT);
  boxX1 = new FXTextField(cropGrid, 7, this, ID_CROP,
                          TEXTFIELD_REAL | FRAME_SUNKEN | FRAME_THICK |
                              JUSTIFY_RIGHT,
                          0, 0, 0, 0);
  new FXLabel(cropGrid, "y bot:", nullptr, LAYOUT_CENTER_Y | JUSTIFY_RIGHT);
  boxY1 = new FXTextField(cropGrid, 7, this, ID_CROP,
                          TEXTFIELD_REAL | FRAME_SUNKEN | FRAME_THICK |
                              JUSTIFY_RIGHT,
                          0, 0, 0, 0);
  new FXLabel(cropGrid, "pad:", nullptr, LAYOUT_CENTER_Y | JUSTIFY_RIGHT);
  padField = new FXTextField(cropGrid, 7, this, ID_CROP,
                             TEXTFIELD_REAL | FRAME_SUNKEN | FRAME_THICK |
                                 JUSTIFY_RIGHT,
                             0, 0, 0, 0);
  new FXFrame(cropGrid, LAYOUT_FILL_X);  // empty cell before the button
  new FXButton(cropGrid, "&Reset", nullptr, this, ID_RESET_BOX,
               FRAME_RAISED | FRAME_THICK | LAYOUT_CENTER_Y, 0, 0, 0, 0, 6, 6,
               2, 2);

  // Output page size.
  FXGroupBox* pageGroup =
      new FXGroupBox(settings, "Output page (pt)", FRAME_GROOVE | LAYOUT_FILL_X,
                     0, 0, 0, 0, 6, 6, 4, 4);

  FXHorizontalFrame* r4 = new FXHorizontalFrame(pageGroup, LAYOUT_FILL_X, 0, 0,
                                                0, 0, 0, 0, 0, 0, 4, 0);
  new FXLabel(r4, "width:", nullptr, LAYOUT_CENTER_Y | JUSTIFY_RIGHT);
  outWField = new FXTextField(r4, 7, this, ID_CROP,
                              TEXTFIELD_REAL | FRAME_SUNKEN | FRAME_THICK |
                                  JUSTIFY_RIGHT,
                              0, 0, 0, 0);
  new FXLabel(r4, "height:", nullptr, LAYOUT_CENTER_Y | JUSTIFY_RIGHT);
  outHField = new FXTextField(r4, 7, this, ID_CROP,
                              TEXTFIELD_REAL | FRAME_SUNKEN | FRAME_THICK |
                                  JUSTIFY_RIGHT,
                              0, 0, 0, 0);

  FXHorizontalFrame* r5 = new FXHorizontalFrame(pageGroup, LAYOUT_FILL_X, 0, 0,
                                                0, 0, 0, 0, 0, 0, 4, 0);
  new FXButton(r5, "Page &size", nullptr, this, ID_SOURCE_SIZE,
               FRAME_RAISED | FRAME_THICK | LAYOUT_CENTER_Y, 0, 0, 0, 0, 6, 6,
               2, 2);

  new FXLabel(settings,
              "The output PDF stays vector, so it\n"
              "prints at any resolution. Only the\n"
              "preview is a bitmap.\n\n"
              "A page whose fonts MuPDF cannot\n"
              "embed is rasterised at 600 dpi\n"
              "instead; the status line says so.",
              nullptr, JUSTIFY_LEFT | LAYOUT_FILL_X | LAYOUT_TOP | FRAME_NONE);

  // ---- actions -------------------------------------------------------------
  FXHorizontalFrame* actions =
      new FXHorizontalFrame(root, LAYOUT_FILL_X | FRAME_RAISED, 0, 0, 0, 0, 4,
                            4, 3, 3, 4, 4);
  new FXButton(actions, "&Save as...", nullptr, this, ID_SAVE_AS,
               FRAME_RAISED | FRAME_THICK, 0, 0, 0, 0, 6, 6, 3, 3);
  new FXButton(actions, "Open in &viewer", nullptr, this, ID_OPEN_VIEWER,
               FRAME_RAISED | FRAME_THICK, 0, 0, 0, 0, 6, 6, 3, 3);

  // ---- status bar ---------------------------------------------------------
  FXStatusBar* statusbar = new FXStatusBar(root, LAYOUT_FILL_X | FRAME_RAISED);
  // FXStatusBar already creates one status line; reuse it instead of adding a
  // second one that would show the same text twice.
  status = statusbar->getStatusLine();

  // ---- defaults ------------------------------------------------------------
  boxX0->setText(formatPoints(RIDDLE_BOX.x0));
  boxY0->setText(formatPoints(RIDDLE_BOX.y_top));
  boxX1->setText(formatPoints(RIDDLE_BOX.x1));
  boxY1->setText(formatPoints(RIDDLE_BOX.y_bot));
  padField->setText("0");
  outWField->setText("0");
  outHField->setText("0");

  // Mark the preset FXApp ended up with (it may come from the registry).
  const FXColor surface = getApp()->getTheme()->color(ROLE_SURFACE);
  if (surface == FXRGB(45, 45, 45)) themePreset = THEME_PRESET_DARK;
  else if (surface == FXRGB(239, 240, 241)) themePreset = THEME_PRESET_BREEZE;
  else if (surface == FXRGB(32, 35, 38)) themePreset = THEME_PRESET_BREEZE_DARK;
  else if (surface == FXRGB(49, 49, 58)) themePreset = THEME_PRESET_BREEZE_DARK_LAYAN;
  else if (surface == FXRGB(31, 42, 57)) themePreset = THEME_PRESET_BONAFIDES_DARK;
  else themePreset = THEME_PRESET_CLASSIC;

  themeClassic->setCheck(themePreset == THEME_PRESET_CLASSIC);
  themeDark->setCheck(themePreset == THEME_PRESET_DARK);
  themeBreeze->setCheck(themePreset == THEME_PRESET_BREEZE);
  themeBreezeDark->setCheck(themePreset == THEME_PRESET_BREEZE_DARK);
  themeBreezeDarkLayan->setCheck(themePreset == THEME_PRESET_BREEZE_DARK_LAYAN);
  themeBonaFidesDark->setCheck(themePreset == THEME_PRESET_BONAFIDES_DARK);

  // Start with the hint, not an empty preview box.
  view->hide();

  updateStatus("Drop a grazer.at PDF onto this window, or use File > Open.");

  // Accept files dragged onto the window. Failing to register the drop target
  // (OLE not available, hardened policy, ...) must not take the GUI down:
  // dropping is a convenience, the Open dialog still works.
  try {
    dropEnable();
  } catch (const FXException& e) {
    diagLog(std::string("  drag and drop unavailable: ") + e.what());
  }
}

MainWindow::~MainWindow() {
  if (rerenderToken) {
    getApp()->removeTimeout(this, ID_RERENDER);
    rerenderToken = nullptr;
  }
  closePdf();
  // FXImageView does not own its image, so the window deletes it.
  if (previewImage) {
    view->setImage(nullptr);
    delete previewImage;
    previewImage = nullptr;
  }
  // Icons are not owned by the window.
  setIcon(nullptr);
  setMiniIcon(nullptr);
  delete appIcon;
  delete appMiniIcon;
}


/********************************************************************************
* Document handling
********************************************************************************/

void MainWindow::closePdf() {
  engine.close();
  currentPdf = FXString::null;
  sourceW = sourceH = 0;
  fileLabel->setText("Drop a grazer.at PDF here");
  if (previewImage) {
    view->setImage(nullptr);
    delete previewImage;
    previewImage = nullptr;
  }
  if (emptyHint) {
    view->hide();
    emptyHint->show();
    view->getParent()->recalc();
    view->getParent()->layout();
  }
}

void MainWindow::openPdf(const FXString& path) { loadPdf(path); }

void MainWindow::loadPdf(const FXString& path) {
  if (path.empty()) return;

  getApp()->beginWaitCursor();
  std::string err;
  const bool ok = engine.open(std::string(path.text()), err);
  getApp()->endWaitCursor();

  if (!ok) {
    FXMessageBox::error(this, MBOX_OK, "Cannot open PDF", "%s", err.c_str());
    updateStatus(FXString::value("Cannot open %s", path.text()));
    return;
  }

  currentPdf = path;
  fileLabel->setText(FXPath::name(path));

  // Swap the placeholder text for the real preview pane.
  if (emptyHint) emptyHint->hide();
  view->show();
  view->getParent()->recalc();
  view->getParent()->layout();

  const int pages = engine.pageCount();
  pageSpinner->setRange(1, pages > 0 ? pages : 1);
  if (pageSpinner->getValue() > pages) pageSpinner->setValue(pages > 0 ? pages : 1);

  syncSourceSize();
  updateStatus(FXString::value("%s: %d pages.", path.text(), pages));

  renderPreview();
  // The window may not have its final size yet, in which case the render above
  // used a fallback box; render once more with the real viewport.
  scheduleRerender();
}

void MainWindow::syncSourceSize() {
  if (!engine.isOpen()) return;

  double w = 0, h = 0;
  std::string err;
  if (!engine.pageSize(pageSpinner->getValue() - 1, w, h, err)) return;

  sourceW = w;
  sourceH = h;

  const bool useSource = outWField->getText().toDouble() <= 0.0 ||
                         outHField->getText().toDouble() <= 0.0;
  if (useSource) {
    outWField->setText(formatPoints(w));
    outHField->setText(formatPoints(h));
  }
}

CropBox MainWindow::currentBox() const {
  FXbool ok0 = false, ok1 = false, ok2 = false, ok3 = false;
  const double x0 = boxX0->getText().toDouble(&ok0);
  const double yt = boxY0->getText().toDouble(&ok1);
  const double x1 = boxX1->getText().toDouble(&ok2);
  const double yb = boxY1->getText().toDouble(&ok3);

  // Fall back to the known good rectangle if a field cannot be parsed or the
  // rectangle is degenerate.
  if (!ok0 || !ok1 || !ok2 || !ok3 || x1 <= x0 || yb <= yt) return RIDDLE_BOX;
  return CropBox(x0, yt, x1, yb);
}

FXString MainWindow::currentOutputName() const {
  FXString base = currentPdf.empty() ? FXString("raetsel.pdf") : currentPdf;
  base = FXPath::stripExtension(base);
  return base + FXString::value("-raetsel-p%d.pdf", pageSpinner->getValue());
}


/********************************************************************************
* Preview
********************************************************************************/

void MainWindow::renderPreview() {
  if (!engine.isOpen()) return;

  // Fit the render into the visible area of the image view.
  const int boxW = (view->getWidth() > 32) ? view->getWidth() - 8 : 640;
  const int boxH = (view->getHeight() > 32) ? view->getHeight() - 8 : 480;

  getApp()->beginWaitCursor();
  Preview preview;
  std::string err;
  const bool ok = engine.renderPreview(
      pageSpinner->getValue() - 1, currentBox(),
      padField->getText().toDouble(), boxW, boxH, preview, err);
  getApp()->endWaitCursor();

  if (!ok) {
    updateStatus(FXString::value("Preview failed: %s", err.c_str()));
    return;
  }

  FXImage* image = nullptr;
  try {
    image = new FXImage(getApp(), nullptr, IMAGE_OWNED, preview.w, preview.h);
    FXColor* pixels = image->getData();
    const int n = preview.w * preview.h;
    for (int i = 0; i < n; i++) {
      const unsigned char* s = preview.rgb + (size_t)i * 3u;
      pixels[i] = FXRGB(s[0], s[1], s[2]);
    }
    image->create();
  } catch (const FXException& e) {
    diagLog(std::string("  preview image failed: ") + e.what());
    freePreview(preview);
    delete image;
    updateStatus(FXString::value("Preview image could not be created: %s",
                                 e.what()));
    return;
  }
  freePreview(preview);

  // FXImageView does not delete the previous image; keep exactly one alive.
  FXImage* previous = previewImage;
  previewImage = image;
  view->setImage(image);
  if (previous) delete previous;

  updateStatus(FXString::value("Page %d of %d, preview %d x %d px.",
                               pageSpinner->getValue(), engine.pageCount(),
                               image->getWidth(), image->getHeight()));
}

void MainWindow::scheduleRerender() {
  if (rerenderToken) {
    getApp()->removeTimeout(this, ID_RERENDER);
    rerenderToken = nullptr;
  }
  rerenderToken = getApp()->addTimeout(this, ID_RERENDER, RERENDER_DELAY);
}

void MainWindow::updateStatus(const FXString& text) {
  if (!status) return;
  // FXStatusLine::onUpdate() resets the visible text to the "normal" text on
  // every GUI update, so a one-shot setText() would be gone immediately.
  status->setNormalText(text);
  status->setText(text);
}


/********************************************************************************
* Message handlers
********************************************************************************/

long MainWindow::onOpen(FXObject*, FXSelector, void*) {
  FXString path = FXFileDialog::getOpenFilename(
      this, "Open grazer.at PDF",
      currentPdf.empty() ? FXSystem::getCurrentDirectory()
                         : FXPath::directory(currentPdf),
      "PDF files (*.pdf)\nAll files (*)");
  if (!path.empty()) loadPdf(path);
  return 1;
}

long MainWindow::onFind(FXObject*, FXSelector, void*) {
  if (!engine.isOpen()) {
    FXMessageBox::information(this, MBOX_OK, "No PDF",
                              "Open a grazer.at PDF first.");
    return 1;
  }

  getApp()->beginWaitCursor();
  const int index = engine.findPage(RIDDLE_KEYWORD);
  getApp()->endWaitCursor();

  if (index < 0) {
    FXMessageBox::information(
        this, MBOX_OK, "Not found",
        "GRAZWORTR\xc3\x84TSEL was not found in this PDF.\n"
        "Enter the page number by hand.");
    updateStatus("Keyword not found; enter the page number by hand.");
    return 1;
  }

  pageSpinner->setValue(index + 1);
  syncSourceSize();
  renderPreview();
  return 1;
}

long MainWindow::onSaveAs(FXObject*, FXSelector, void*) {
  if (!engine.isOpen()) {
    FXMessageBox::information(this, MBOX_OK, "No PDF",
                              "Open a grazer.at PDF first.");
    return 1;
  }

  const FXString path = FXFileDialog::getSaveFilename(
      this, "Save riddle as", currentOutputName(),
      "PDF files (*.pdf)\nAll files (*)");
  if (path.empty()) return 1;

  getApp()->beginWaitCursor();
  std::string err;
  ExportInfo info;
  const bool ok = engine.exportPdf(
      pageSpinner->getValue() - 1, currentBox(), padField->getText().toDouble(),
      outWField->getText().toDouble(), outHField->getText().toDouble(),
      std::string(path.text()), err, &info);
  getApp()->endWaitCursor();

  if (!ok) {
    FXMessageBox::error(this, MBOX_OK, "Export failed", "%s", err.c_str());
    updateStatus(FXString::value("Export failed: %s", err.c_str()));
    return 1;
  }

  if (info.rasterised) {
    updateStatus(FXString::value(
        "Saved %s - page rasterised at %.0f dpi (a font could not be "
        "embedded).",
        path.text(), info.dpi));
  } else {
    updateStatus(FXString::value("Saved %s (vector)", path.text()));
  }
  return 1;
}

long MainWindow::onCreateDesktopIcon(FXObject*, FXSelector, void*) {
  return createEntry(false);
}

long MainWindow::onCreateStartMenuEntry(FXObject*, FXSelector, void*) {
  return createEntry(true);
}

long MainWindow::createEntry(bool startMenu) {
  // The build scripts copy the icon next to the executable, so a zipped
  // build directory works as a binary distribution.
#ifdef WIN32
  const std::string icon = executableDirectory() + "\\Uhrturm_Graz.ico";
#else
  const std::string icon = executableDirectory() + "/Uhrturm_Graz.png";
#endif
  const DesktopIconResult result =
      startMenu ? createStartMenuEntry(executablePath(), icon)
                : createDesktopIcon(executablePath(), icon);
  if (!result.ok) {
    diagLog(std::string("  ") + (startMenu ? "start menu" : "desktop icon") +
            " failed: " + result.error);
    FXMessageBox::error(this, MBOX_OK, "Shortcut", "%s",
                        result.error.c_str());
    updateStatus(FXString::value("Could not create the %s: %s",
                                 startMenu ? "start menu entry" : "desktop icon",
                                 result.error.c_str()));
    return 1;
  }
  diagLog(std::string("  ") + (startMenu ? "start menu" : "desktop icon") +
          " written: " + result.path);
  updateStatus(FXString::value("%s created: %s",
                               startMenu ? "Start menu entry" : "Desktop icon",
                               result.path.c_str()));
  return 1;
}

long MainWindow::onOpenViewer(FXObject*, FXSelector, void*) {
  if (!engine.isOpen()) {
    FXMessageBox::information(this, MBOX_OK, "No PDF",
                              "Open a grazer.at PDF first.");
    return 1;
  }

  // A fresh file name on every click. Reusing "grazraetsel-p%d.pdf" failed on
  // the second click: the previous export is still open in the viewer, and
  // Windows (and Wine) refuse to delete a file another process holds without
  // FILE_SHARE_DELETE. MuPDF then reports
  // "cannot remove file ...: Permission denied" before it even writes.
  //
  // The export goes to the cache directory rather than the temp directory: a
  // sandboxed package (Flatpak) has a private /tmp, so the host viewer could
  // never open a file written there. See src/paths.h.
  static FXint serial = 0;
  const FXString name = FXString::value(
      "grazraetsel-p%d-%d-%d.pdf", pageSpinner->getValue(),
      FXProcess::current(), ++serial);
#ifdef WIN32
  const FXString path = FXSystem::getTempDirectory() + PATHSEPSTRING + name;
#else
  static bool pruned = false;
  std::string cacheDir = grz::exportDir();
  if (cacheDir.empty()) {
    cacheDir = FXSystem::getTempDirectory().text();  // no $HOME: tmp fallback
  } else if (!pruned) {  // once per run, before the first export
    grz::pruneExports(cacheDir, 24);
    pruned = true;
  }
  const FXString path = FXString(cacheDir.c_str()) + PATHSEPSTRING + name;
#endif

  getApp()->beginWaitCursor();
  std::string err;
  ExportInfo info;
  const bool ok = engine.exportPdf(
      pageSpinner->getValue() - 1, currentBox(), padField->getText().toDouble(),
      outWField->getText().toDouble(), outHField->getText().toDouble(),
      std::string(path.text()), err, &info);
  getApp()->endWaitCursor();

  if (!ok) {
    FXMessageBox::error(this, MBOX_OK, "Export failed", "%s", err.c_str());
    return 1;
  }

  if (!shellOpen(path)) {
    FXMessageBox::error(this, MBOX_OK, "Cannot open viewer",
                        "The PDF was written to\n%s\n"
                        "but no PDF viewer could be started.",
                        path.text());
    updateStatus(FXString::value("Could not open %s", path.text()));
    return 1;
  }

  updateStatus(FXString::value("Opened %s in the default viewer", path.text()));
  return 1;
}

long MainWindow::onQuit(FXObject*, FXSelector, void*) {
  // FOX's own quit path (FXApp::onCmdQuit) calls the C runtime's exit(), which
  // skips every destructor, and FXApp::exit() closes the display before the
  // FXApp destructor closes it again - both of which crash on Win32. stop()
  // only leaves the event loop, so the normal teardown runs exactly once.
  diagLog("  quit requested");
  getApp()->stop(0);
  return 1;
}

long MainWindow::onTheme(FXObject*, FXSelector sel, void*) {
  FXTheme theme = *getApp()->getTheme();
  FXString name;

  switch (FXSELID(sel)) {
    case ID_THEME_DARK:
      theme.setDark();
      themePreset = THEME_PRESET_DARK;
      name = "dark";
      break;
    case ID_THEME_BREEZE:
      theme.setBreezeLight();
      themePreset = THEME_PRESET_BREEZE;
      name = "breeze";
      break;
    case ID_THEME_BREEZE_DARK:
      theme.setBreezeDark();
      themePreset = THEME_PRESET_BREEZE_DARK;
      name = "breeze-dark";
      break;
    case ID_THEME_BREEZE_DARK_LAYAN:
      theme.setBreezeDarkLayan();
      themePreset = THEME_PRESET_BREEZE_DARK_LAYAN;
      name = "breeze-dark-layan";
      break;
    case ID_THEME_BONAFIDES_DARK:
      theme.setBonaFidesDark();
      themePreset = THEME_PRESET_BONAFIDES_DARK;
      name = "bonafides-dark";
      break;
    default:
      theme.setClassic();
      themePreset = THEME_PRESET_CLASSIC;
      name = "classic";
      break;
  }

  themeClassic->setCheck(themePreset == THEME_PRESET_CLASSIC);
  themeDark->setCheck(themePreset == THEME_PRESET_DARK);
  themeBreeze->setCheck(themePreset == THEME_PRESET_BREEZE);
  themeBreezeDark->setCheck(themePreset == THEME_PRESET_BREEZE_DARK);
  themeBreezeDarkLayan->setCheck(themePreset == THEME_PRESET_BREEZE_DARK_LAYAN);
  themeBonaFidesDark->setCheck(themePreset == THEME_PRESET_BONAFIDES_DARK);

  // Remember the choice for the next start. The registry is flushed here
  // explicitly: this program stops the event loop itself and never destroys
  // FXApp, so the flush FXApp would do at exit never happens.
  getApp()->reg().writeStringEntry("SETTINGS", "theme", name.text());
  getApp()->reg().write();
  getApp()->setTheme(theme);
  return 1;
}

void MainWindow::applyTheme(FXTheme* theme) {
  FXMainWindow::applyTheme(theme);
  if (emptyHint) emptyHint->setTextColor(theme->color(ROLE_TEXT_DISABLED));
}

/// Project page. Also in packaging/debian/control, packaging/rpm/*.spec and
/// packaging/arch/PKGBUILD - keep them in step.
#define APP_URL "https://github.com/majorkingleo/grazraetsel"

long MainWindow::onAbout(FXObject*, FXSelector, void*) {
  FXMessageBox::information(
      this, MBOX_OK, "About",
      "GRAZWORTR\xc3\x84TSEL-Ripper " APP_VERSION_STRING "\n"
      "by Martin Oberzalek\n"
      APP_URL "\n"
      "Build " APP_GIT_COMMIT " (" APP_GIT_DATE ")\n\n"
      "Cuts the riddle block out of a grazer.at epaper PDF and writes it\n"
      "as a single print-ready page.\n\n"
      "PDF engine: MuPDF " FZ_VERSION " (AGPL-3.0)\n"
      "GUI: FOX %d.%d.%d (LGPL-3.0)\n"
      "Icon: \"Uhrturm Graz SVG\" by C.Stadler/Bwag,\n"
      "CC BY-SA 4.0, via Wikimedia Commons",
      FOX_MAJOR, FOX_MINOR, FOX_LEVEL);
  return 1;
}

long MainWindow::onResetBox(FXObject*, FXSelector, void*) {
  boxX0->setText(formatPoints(RIDDLE_BOX.x0));
  boxY0->setText(formatPoints(RIDDLE_BOX.y_top));
  boxX1->setText(formatPoints(RIDDLE_BOX.x1));
  boxY1->setText(formatPoints(RIDDLE_BOX.y_bot));
  padField->setText("0");
  onCropChanged(nullptr, 0, nullptr);
  return 1;
}

long MainWindow::onSourceSize(FXObject*, FXSelector, void*) {
  if (!engine.isOpen()) return 1;
  double w = 0, h = 0;
  std::string err;
  if (!engine.pageSize(pageSpinner->getValue() - 1, w, h, err)) {
    updateStatus(FXString::value("%s", err.c_str()));
    return 1;
  }
  outWField->setText(formatPoints(w));
  outHField->setText(formatPoints(h));
  updateStatus(FXString::value("Output page set to the source size, %.1f x %.1f pt.",
                               w, h));
  return 1;
}

long MainWindow::onPage(FXObject*, FXSelector, void*) {
  if (!engine.isOpen()) return 1;
  syncSourceSize();
  renderPreview();
  return 1;
}

long MainWindow::onCropChanged(FXObject*, FXSelector, void*) {
  if (!engine.isOpen()) return 1;
  renderPreview();
  return 1;
}

long MainWindow::onConfigure(FXObject* sender, FXSelector sel, void* ptr) {
  // The preview is re-rendered for the new view size, but not on every single
  // resize step: the timeout coalesces them.
  if (engine.isOpen() && ptr) scheduleRerender();
  return FXMainWindow::onConfigure(sender, sel, ptr);
}

long MainWindow::onRerender(FXObject*, FXSelector, void*) {
  rerenderToken = nullptr;
  renderPreview();
  return 1;
}


/********************************************************************************
* Drag and drop
********************************************************************************/

long MainWindow::onDNDEnter(FXObject*, FXSelector, void* ptr) {
  FXEvent* event = (FXEvent*)ptr;
  if (offeredDNDType(FROM_DRAGNDROP, FXWindow::urilistType)) {
    event->target = FXWindow::urilistType;
    acceptDrop(DRAG_COPY);
    return 1;
  }
  return 0;
}

long MainWindow::onDNDMotion(FXObject*, FXSelector, void* ptr) {
  FXEvent* event = (FXEvent*)ptr;
  if (offeredDNDType(FROM_DRAGNDROP, FXWindow::urilistType)) {
    event->target = FXWindow::urilistType;
    acceptDrop(DRAG_COPY);
    return 1;
  }
  return 0;
}

long MainWindow::onDNDLeave(FXObject*, FXSelector, void*) {
  acceptDrop(DRAG_REJECT);
  return 1;
}

long MainWindow::onDNDDrop(FXObject*, FXSelector, void*) {
  acceptDrop(DRAG_COPY);

  FXString data;
  if (!getDNDData(FROM_DRAGNDROP, FXWindow::urilistType, data)) return 0;

  // A uri-list holds one URI per line; the first one is the dropped file.
  const FXString first = data.before('\n').before('\r');
  const FXString path = uriToPath(first);
  if (path.empty()) return 0;

  loadPdf(path);
  return 1;
}
