/********************************************************************************
*                                                                               *
*   G R A Z R A E T S E L   --   PDF engine                                     *
*                                                                               *
*   MuPDF wrapper that pulls the GRAZWORTRAETSEL block out of a grazer.at       *
*   epaper PDF and writes it as a single, full-page, print-ready PDF.           *
*                                                                               *
*   This file knows nothing about FOX; the GUI in mainwindow.cpp and the        *
*   console driver pdfrip.cpp are thin layers on top of it.                     *
*                                                                               *
********************************************************************************/
#ifndef PDFENGINE_H
#define PDFENGINE_H

#include <string>

/// Crop rectangle in PDF points, measured from the page's top-left corner.
/// This is the same convention as bin/crop_riddle.py: MuPDF's page space is
/// oriented the same way, so the numbers are used unchanged.
struct CropBox {
  double x0;    ///< Left edge, points from page left
  double y_top; ///< Top edge, points from page top
  double x1;    ///< Right edge, points from page left
  double y_bot; ///< Bottom edge, points from page top

  CropBox() : x0(0), y_top(0), x1(0), y_bot(0) {}
  CropBox(double a, double b, double c, double dd) : x0(a), y_top(b), x1(c), y_bot(dd) {}
};

/// The riddle block of the Nov 2026 grazer.at layout, measured once.  Every
/// issue of the epaper uses this exact same block.
extern const CropBox RIDDLE_BOX;

/// Default page holding the riddle in the fixture issue.
enum { RIDDLE_DEFAULT_PAGE = 46 };

/// Umlaut-free substring of "GRAZWORTRAETSEL": PDF text uses a real U-umlaut,
/// so an ASCII search for the full word would never match.
extern const char* const RIDDLE_KEYWORD;

/// Resolution used when a page has to be rasterised because its fonts cannot
/// be embedded in the output PDF.
enum { RASTER_FALLBACK_DPI = 600 };

/// JPEG quality (0..100) used for the raster fallback.
enum { RASTER_FALLBACK_QUALITY = 90 };

/// What the export had to do to produce the file.
struct ExportInfo {
  bool rasterised;            ///< true: the page was rasterised, not embedded
  double dpi;                 ///< raster resolution when rasterised
  std::string fallbackReason; ///< MuPDF error that forced the fallback

  ExportInfo() : rasterised(false), dpi(0) {}
};

/// A rendered RGB888 image, top-down, tightly packed (w*3 bytes per row).
struct Preview {
  unsigned char* rgb;
  int w;
  int h;
  Preview() : rgb(nullptr), w(0), h(0) {}
};

/// Release the buffer of a Preview (safe to call twice).
void freePreview(Preview& p);

/**
* Thin RAII-ish wrapper around one MuPDF context and one open document.
* Not copyable; one instance per open document.
*/
class PdfEngine {
public:
  PdfEngine();
  ~PdfEngine();

  PdfEngine(const PdfEngine&) = delete;
  PdfEngine& operator=(const PdfEngine&) = delete;

  /// Open a PDF (or any format MuPDF handles). Returns false and fills err.
  bool open(const std::string& path, std::string& err);

  /// Close the current document, if any. Safe to call repeatedly.
  void close();

  bool isOpen() const;

  /// Number of pages, 0 when no document is open.
  int pageCount() const;

  /// Width/height of a page in points. Returns false and fills err.
  bool pageSize(int pageIdx, double& w, double& h, std::string& err) const;

  /// Index of the first page containing needle, or -1 when not found.
  int findPage(const std::string& needle) const;

  /**
  * Write the cropped riddle as a new single-page PDF.
  *
  * pageIdx  zero-based page index
  * crop     crop rectangle, top-left origin, points
  * pad      grow the rectangle by this many points on all sides
  * pageW    output page width in points; 0 or less = source page width
  * pageH    output page height in points; 0 or less = source page height
  * outPath  destination file
  * info     optional: filled in with how the file was produced
  *
  * The output stays vector: the crop is scaled to fill the new page exactly
  * like bin/crop_riddle.py does with Ghostscript.
  *
  * Some epaper pages use fonts that MuPDF can read but not re-embed; for those
  * pages the export falls back to placing a RASTER_FALLBACK_DPI rendering of
  * the crop on the page, and says so in info->rasterised.
  */
  bool exportPdf(int pageIdx, const CropBox& crop, double pad,
                 double pageW, double pageH, const std::string& outPath,
                 std::string& err, ExportInfo* info = nullptr);

  /**
  * Render the padded crop of a page as RGB888, scaled to fit inside a
  * boxW x boxH pixel box while keeping the aspect ratio. For the on-screen
  * preview only; the exported PDF is never rasterised.
  */
  bool renderPreview(int pageIdx, const CropBox& crop, double pad,
                     int boxW, int boxH, Preview& out, std::string& err);

private:
  struct Impl;
  Impl* d;
};

#endif
