/********************************************************************************
*                                                                               *
*   G R A Z R A E T S E L   --   main window                                    *
*                                                                               *
*   FOX 2 front end: drop or open a grazer.at PDF, pick the page (or let the    *
*   keyword search find it), look at the preview, then save the cropped        *
*   single-page PDF or hand it straight to the default PDF viewer.              *
*                                                                               *
********************************************************************************/
#ifndef MAINWINDOW_H
#define MAINWINDOW_H

#include "fx.h"

#include "pdfengine.h"

class MainWindow : public FXMainWindow {
  FXDECLARE(MainWindow)

public:
  enum {
    ID_OPEN = FXMainWindow::ID_LAST,
    ID_FIND,
    ID_SAVE_AS,
    ID_OPEN_VIEWER,
    ID_ABOUT,
    ID_RESET_BOX,
    ID_SOURCE_SIZE,
    ID_PAGE,
    ID_CROP,
    ID_THEME_CLASSIC,
    ID_THEME_DARK,
    ID_THEME_BREEZE,
    ID_THEME_BREEZE_DARK,
    ID_THEME_BREEZE_DARK_LAYAN,
    ID_THEME_BONAFIDES_DARK,
    ID_CREATE_DESKTOP,
    ID_CREATE_START_MENU,
    ID_QUIT,
    ID_RERENDER,
    ID_LAST
  };

  MainWindow(FXApp* a);
  virtual ~MainWindow();

  /// Open a PDF right after construction (used for a command line argument).
  void openPdf(const FXString& path);

  long onOpen(FXObject*, FXSelector, void*);
  long onFind(FXObject*, FXSelector, void*);
  long onSaveAs(FXObject*, FXSelector, void*);
  long onOpenViewer(FXObject*, FXSelector, void*);
  long onAbout(FXObject*, FXSelector, void*);
  long onResetBox(FXObject*, FXSelector, void*);
  long onSourceSize(FXObject*, FXSelector, void*);
  long onPage(FXObject*, FXSelector, void*);
  long onCropChanged(FXObject*, FXSelector, void*);
  long onConfigure(FXObject*, FXSelector, void*);
  long onRerender(FXObject*, FXSelector, void*);

  long onQuit(FXObject*, FXSelector, void*);
  long onCreateDesktopIcon(FXObject*, FXSelector, void*);
  long onCreateStartMenuEntry(FXObject*, FXSelector, void*);
  long onTheme(FXObject*, FXSelector, void*);

  long onDNDEnter(FXObject*, FXSelector, void*);
  long onDNDMotion(FXObject*, FXSelector, void*);
  long onDNDLeave(FXObject*, FXSelector, void*);
  long onDNDDrop(FXObject*, FXSelector, void*);

protected:
  /// For the FOX object factory (FXIMPLEMENT); never called directly.
  MainWindow();

protected:
  void loadPdf(const FXString& path);
  void closePdf();
  void renderPreview();
  void scheduleRerender();
  void updateStatus(const FXString& text);
  void syncSourceSize();
  void applyTheme(FXTheme* theme) override;
  long createEntry(bool startMenu);
  CropBox currentBox() const;
  FXString currentOutputName() const;

private:
  MainWindow(const MainWindow&);
  MainWindow& operator=(const MainWindow&);

protected:
  FXMenuBar*      menubar;
  FXIcon*         appIcon;
  FXIcon*         appMiniIcon;
  FXMenuRadio*    themeClassic;
  FXMenuRadio*    themeDark;
  FXMenuRadio*    themeBreeze;
  FXMenuRadio*    themeBreezeDark;
  FXMenuRadio*    themeBreezeDarkLayan;
  FXMenuRadio*    themeBonaFidesDark;
  FXuint          themePreset;
  FXLabel*        fileLabel;
  FXSpinner*      pageSpinner;
  FXImageView*    view;
  FXLabel*        emptyHint;
  FXTextField*    boxX0;
  FXTextField*    boxY0;
  FXTextField*    boxX1;
  FXTextField*    boxY1;
  FXTextField*    padField;
  FXTextField*    outWField;
  FXTextField*    outHField;
  FXStatusLine*   status;

  PdfEngine       engine;
  FXImage*        previewImage;
  FXString        currentPdf;
  double          sourceW;
  double          sourceH;
  FXptr           rerenderToken;
};

#endif
