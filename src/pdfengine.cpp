/********************************************************************************
*                                                                               *
*   G R A Z R A E T S E L   --   PDF engine                                     *
*                                                                               *
*   Port of bin/crop_riddle.py onto MuPDF. The Ghostscript pipeline was:        *
*                                                                               *
*     1) crop : media box = crop rectangle, page origin shifted onto it         *
*     2) fit  : scale the cropped page up so that it fills a whole page         *
*                                                                               *
*   MuPDF does the same in two passes with a temporary file in between; see     *
*   exportPdf(). Everything below deliberately keeps C++ objects out of the     *
*   fz_try() blocks, because MuPDF's exceptions use longjmp and would skip      *
*   destructors.                                                                *
*                                                                               *
********************************************************************************/
#include "pdfengine.h"

#include <mupdf/fitz.h>
#include <mupdf/fitz/write-pixmap.h>

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>

/// The riddle block of the Nov 2026 layout, top-left origin, PDF points.
const CropBox RIDDLE_BOX(163.8, 62.1, 585.9, 614.7);

const char* const RIDDLE_KEYWORD = "RAZWORT";

void freePreview(Preview& p) {
  std::free(p.rgb);
  p.rgb = nullptr;
  p.w = p.h = 0;
}

struct PdfEngine::Impl {
  fz_context* ctx;
  fz_document* doc;

  Impl() : ctx(nullptr), doc(nullptr) {}
};

PdfEngine::PdfEngine() : d(new Impl) {
  d->ctx = fz_new_context(nullptr, nullptr, 256u << 20);
  if (d->ctx) fz_register_document_handlers(d->ctx);
}

PdfEngine::~PdfEngine() {
  close();
  if (d->ctx) fz_drop_context(d->ctx);
  delete d;
}

bool PdfEngine::open(const std::string& path, std::string& err) {
  if (!d->ctx) {
    err = "out of memory creating the MuPDF context";
    return false;
  }

  close();

  fz_document* doc = nullptr;
  fz_var(doc);

  fz_try(d->ctx) {
    doc = fz_open_document(d->ctx, path.c_str());
    // Force a full parse now, so a broken file is reported here and not on
    // the first page access from a message handler.
    if (fz_needs_password(d->ctx, doc))
      fz_throw(d->ctx, FZ_ERROR_FORMAT, "document is password protected");
    if (fz_count_pages(d->ctx, doc) < 1)
      fz_throw(d->ctx, FZ_ERROR_FORMAT, "document has no pages");
  }
  fz_catch(d->ctx) {
    // Copy the message before anything else can overwrite the error slot.
    err = fz_caught_message(d->ctx);
    fz_drop_document(d->ctx, doc);
    return false;
  }

  d->doc = doc;
  return true;
}

void PdfEngine::close() {
  if (d->doc) {
    fz_drop_document(d->ctx, d->doc);
    d->doc = nullptr;
  }
}

bool PdfEngine::isOpen() const { return d->doc != nullptr; }

int PdfEngine::pageCount() const {
  if (!d->doc) return 0;

  int n = 0;
  fz_var(n);
  fz_try(d->ctx) { n = fz_count_pages(d->ctx, d->doc); }
  fz_catch(d->ctx) { n = 0; }
  return n;
}

bool PdfEngine::pageSize(int pageIdx, double& w, double& h, std::string& err) const {
  if (!d->doc) {
    err = "no document open";
    return false;
  }

  fz_page* page = nullptr;
  float bw = 0, bh = 0;
  fz_var(page); fz_var(bw); fz_var(bh);

  fz_try(d->ctx) {
    page = fz_load_page(d->ctx, d->doc, pageIdx);
    fz_rect b = fz_bound_page(d->ctx, page);
    bw = b.x1 - b.x0;
    bh = b.y1 - b.y0;
  }
  fz_always(d->ctx) {
    if (page) fz_drop_page(d->ctx, page);
  }
  fz_catch(d->ctx) {
    err = fz_caught_message(d->ctx);
    return false;
  }

  w = bw;
  h = bh;
  return true;
}

/// Counts search hits without keeping the quads; stops after the first hit.
static int countHit(fz_context*, void*, int, fz_quad*) { return 1; }

int PdfEngine::findPage(const std::string& needle) const {  if (!d->doc) return -1;

  int count = 0;
  fz_var(count);
  fz_try(d->ctx) { count = fz_count_pages(d->ctx, d->doc); }
  fz_catch(d->ctx) { return -1; }

  int i = 0;
  fz_var(i);
  for (i = 0; i < count; i++) {
    fz_page* page = nullptr;
    int hits = 0;
    fz_var(page); fz_var(hits);

    fz_try(d->ctx) {
      page = fz_load_page(d->ctx, d->doc, i);
      // The _cb variant returns the number of matches; fz_search_page()
      // returns the number of quads it wrote, which is 0 when hit_max is 0.
      hits = fz_search_page_cb(d->ctx, page, needle.c_str(), countHit, nullptr);
    }
    fz_always(d->ctx) {
      if (page) fz_drop_page(d->ctx, page);
    }
    fz_catch(d->ctx) {
      // A page that cannot be searched is skipped; searching continues.
      continue;
    }

    if (hits > 0) return i;
  }
  return -1;
}

/********************************************************************************
* Crop rectangle conversion.
*
* crop_riddle.py and this program both measure the crop from the page's
* top-left corner. MuPDF's page space is also oriented top-left to bottom-right
* (fz_bound_page() returns the displayed page box), so the numbers can be used
* as-is: adding the page box origin is all that is needed.
*
* The page is assumed to be unrotated after fz_bound_page(), which is true for
* the grazer.at epaper (every page has /Rotate 0).
********************************************************************************/
static void cropRect(const CropBox& crop, double pad, const fz_rect& pageBox,
                     fz_rect& out, float& cw, float& ch) {
  const double pw = pageBox.x1 - pageBox.x0;
  const double ph = pageBox.y1 - pageBox.y0;

  // Grow by pad, clipped at the page edges (same as the Python script).
  const double x0 = std::max(crop.x0 - pad, 0.0);
  const double x1 = std::min(crop.x1 + pad, pw);
  const double yt = std::max(crop.y_top - pad, 0.0);
  const double yb = std::min(crop.y_bot + pad, ph);

  const float rx0 = (float)(pageBox.x0 + x0);
  const float ry0 = (float)(pageBox.y0 + yt);
  const float rx1 = (float)(pageBox.x0 + x1);
  const float ry1 = (float)(pageBox.y0 + yb);

  out = fz_make_rect(rx0, ry0, rx1, ry1);
  cw = rx1 - rx0;
  ch = ry1 - ry0;
}

/********************************************************************************
* Export: vector path.
*
* The crop rectangle is scaled up to fill the output page (Ghostscript's
* -dPDFFitPage) and everything outside the placed rectangle is clipped away.
********************************************************************************/
static bool writeVectorPdf(fz_context* ctx, fz_document* doc, int pageIdx,
                           const CropBox& crop, double pad, double pageW,
                           double pageH, const char* outPath,
                           std::string& err) {
  fz_page* page = nullptr;
  fz_document_writer* writer = nullptr;
  fz_device* dev = nullptr;
  fz_path* clip = nullptr;
  fz_rect cropBox = fz_empty_rect;
  fz_rect clipRect = fz_empty_rect;
  fz_matrix ctm = fz_identity;
  float cw = 0, ch = 0;
  float tw = 0, th = 0;
  fz_var(page); fz_var(writer); fz_var(dev); fz_var(clip);
  fz_var(cropBox); fz_var(clipRect); fz_var(ctm);
  fz_var(cw); fz_var(ch); fz_var(tw); fz_var(th);

  fz_try(ctx) {
    page = fz_load_page(ctx, doc, pageIdx);
    const fz_rect pageBox = fz_bound_page(ctx, page);

    cropRect(crop, pad, pageBox, cropBox, cw, ch);
    if (cw <= 0 || ch <= 0)
      fz_throw(ctx, FZ_ERROR_ARGUMENT, "empty crop rectangle");

    tw = (float)((pageW > 0) ? pageW : (pageBox.x1 - pageBox.x0));
    th = (float)((pageH > 0) ? pageH : (pageBox.y1 - pageBox.y0));
    if (tw <= 0 || th <= 0)
      fz_throw(ctx, FZ_ERROR_ARGUMENT, "empty output page size");

    const float scale = std::min(tw / cw, th / ch);
    const float ox = (tw - cw * scale) / 2.0f;
    const float oy = (th - ch * scale) / 2.0f;

    // Source page coordinates -> target page coordinates. fz_concat(a, b)
    // applies a first and b second (row-vector convention), so the order here
    // is: move the crop corner to the origin, scale, then place on the page.
    ctm = fz_concat(fz_translate(-cropBox.x0, -cropBox.y0),
                    fz_concat(fz_scale(scale, scale), fz_translate(ox, oy)));

    clipRect = fz_make_rect(ox, oy, ox + cw * scale, oy + ch * scale);
    clip = fz_new_path(ctx);
    fz_rectto(ctx, clip, clipRect.x0, clipRect.y0, clipRect.x1, clipRect.y1);

    writer = fz_new_pdf_writer(ctx, outPath, "");
    dev = fz_begin_page(ctx, writer, fz_make_rect(0, 0, tw, th));
    fz_clip_path(ctx, dev, clip, 0, fz_identity, clipRect);
    fz_run_page(ctx, page, dev, ctm, nullptr);
    fz_pop_clip(ctx, dev);
    fz_end_page(ctx, writer);
    fz_close_document_writer(ctx, writer);
    writer = nullptr;
  }
  fz_always(ctx) {
    fz_drop_path(ctx, clip);
    if (writer) fz_drop_document_writer(ctx, writer);
    if (page) fz_drop_page(ctx, page);
  }
  fz_catch(ctx) {
    err = fz_caught_message(ctx);
    std::remove(outPath);
    return false;
  }

  return true;
}

/********************************************************************************
* Export: raster fallback.
*
* Some epaper pages use fonts that MuPDF can read but refuses to re-embed
* ("substitute font creation is not implemented yet"). For those the crop is
* rendered at RASTER_FALLBACK_DPI and placed as an image on the output page, so
* the printed result is still correct, just no longer vector.
********************************************************************************/
static bool writeRasterPdf(fz_context* ctx, fz_document* doc, int pageIdx,
                           const CropBox& crop, double pad, double pageW,
                           double pageH, int dpi, const char* outPath,
                           std::string& err) {
  fz_page* page = nullptr;
  fz_pixmap* pix = nullptr;
  fz_device* draw = nullptr;
  fz_buffer* jpeg = nullptr;
  fz_image* image = nullptr;
  fz_document_writer* writer = nullptr;
  fz_device* dev = nullptr;
  fz_rect cropBox = fz_empty_rect;
  fz_matrix ctm = fz_identity;
  fz_matrix place = fz_identity;
  float cw = 0, ch = 0;
  float tw = 0, th = 0;
  float zoom = 0;
  int w = 0, h = 0;
  fz_var(page); fz_var(pix); fz_var(draw); fz_var(jpeg); fz_var(image);
  fz_var(writer);
  fz_var(dev); fz_var(cropBox); fz_var(ctm); fz_var(place);
  fz_var(cw); fz_var(ch); fz_var(tw); fz_var(th); fz_var(zoom);
  fz_var(w); fz_var(h);

  fz_try(ctx) {
    page = fz_load_page(ctx, doc, pageIdx);
    const fz_rect pageBox = fz_bound_page(ctx, page);

    cropRect(crop, pad, pageBox, cropBox, cw, ch);
    if (cw <= 0 || ch <= 0)
      fz_throw(ctx, FZ_ERROR_ARGUMENT, "empty crop rectangle");

    tw = (float)((pageW > 0) ? pageW : (pageBox.x1 - pageBox.x0));
    th = (float)((pageH > 0) ? pageH : (pageBox.y1 - pageBox.y0));
    if (tw <= 0 || th <= 0)
      fz_throw(ctx, FZ_ERROR_ARGUMENT, "empty output page size");

    // Render the crop. The pixmap bounds clip the page content.
    zoom = (float)dpi / 72.0f;
    w = std::max(1, (int)(cw * zoom + 0.5f));
    h = std::max(1, (int)(ch * zoom + 0.5f));

    pix = fz_new_pixmap_with_bbox(ctx, fz_device_rgb(ctx),
                                  fz_make_irect(0, 0, w, h), nullptr, 0);
    fz_clear_pixmap_with_value(ctx, pix, 0xFF);

    ctm = fz_concat(fz_translate(-cropBox.x0, -cropBox.y0),
                    fz_scale(zoom, zoom));
    draw = fz_new_draw_device(ctx, ctm, pix);
    fz_run_page(ctx, page, draw, fz_identity, nullptr);
    fz_close_device(ctx, draw);
    draw = nullptr;

    // JPEG instead of raw samples: a 600 dpi page is ~48 MB uncompressed,
    // while DCT at quality 90 keeps it at a few megabytes. The PDF writer
    // embeds a JPEG-backed image as DCTDecode without recompressing it.
    jpeg = fz_new_buffer_from_pixmap_as_jpeg(ctx, pix, fz_default_color_params,
                                             RASTER_FALLBACK_QUALITY, 0);
    image = fz_new_image_from_buffer(ctx, jpeg);

    // Place it exactly where the vector path would have drawn it.
    // fz_fill_image() maps the image's *unit square* onto the page, not its
    // pixel grid: the matrix scales unit coordinates to the placed rectangle.
    const float scale = std::min(tw / cw, th / ch);
    const float ox = (tw - cw * scale) / 2.0f;
    const float oy = (th - ch * scale) / 2.0f;
    place = fz_concat(fz_scale(cw * scale, ch * scale), fz_translate(ox, oy));

    writer = fz_new_pdf_writer(ctx, outPath, "compress=yes,compress-images=yes");
    dev = fz_begin_page(ctx, writer, fz_make_rect(0, 0, tw, th));
    fz_fill_image(ctx, dev, image, place, 1.0f, fz_default_color_params);
    fz_end_page(ctx, writer);
    fz_close_document_writer(ctx, writer);
    writer = nullptr;
  }
  fz_always(ctx) {
    fz_drop_image(ctx, image);
    fz_drop_buffer(ctx, jpeg);
    fz_drop_device(ctx, draw);
    fz_drop_pixmap(ctx, pix);
    if (writer) fz_drop_document_writer(ctx, writer);
    if (page) fz_drop_page(ctx, page);
  }
  fz_catch(ctx) {
    err = fz_caught_message(ctx);
    std::remove(outPath);
    return false;
  }

  return true;
}

bool PdfEngine::exportPdf(int pageIdx, const CropBox& crop, double pad,
                          double pageW, double pageH,
                          const std::string& outPath, std::string& err,
                          ExportInfo* info) {
  if (!d->doc) {
    err = "no document open";
    return false;
  }
  if (pageIdx < 0 || pageIdx >= pageCount()) {
    err = "page number out of range";
    return false;
  }
  if (outPath.empty()) {
    err = "no output file name";
    return false;
  }
  if (info) *info = ExportInfo();

  std::string vectorErr;
  if (writeVectorPdf(d->ctx, d->doc, pageIdx, crop, pad, pageW, pageH,
                     outPath.c_str(), vectorErr))
    return true;

  // The vector path can fail on pages with fonts MuPDF cannot re-embed; the
  // raster fallback keeps the feature usable for those pages.
  std::string rasterErr;
  if (!writeRasterPdf(d->ctx, d->doc, pageIdx, crop, pad, pageW, pageH,
                      RASTER_FALLBACK_DPI, outPath.c_str(), rasterErr)) {
    err = rasterErr.empty() ? vectorErr
                            : (vectorErr + " (raster fallback: " + rasterErr + ")");
    return false;
  }

  if (info) {
    info->rasterised = true;
    info->dpi = RASTER_FALLBACK_DPI;
    info->fallbackReason = vectorErr;
  }
  return true;
}

bool PdfEngine::renderPreview(int pageIdx, const CropBox& crop, double pad,
                              int boxW, int boxH, Preview& out,
                              std::string& err) {
  freePreview(out);

  if (!d->doc) {
    err = "no document open";
    return false;
  }
  if (pageIdx < 0 || pageIdx >= pageCount()) {
    err = "page number out of range";
    return false;
  }
  if (boxW < 1) boxW = 1;
  if (boxH < 1) boxH = 1;

  fz_context* ctx = d->ctx;

  float limitW = (float)boxW;  // locals so fz_var() can protect them
  float limitH = (float)boxH;

  fz_page* page = nullptr;
  fz_pixmap* pix = nullptr;
  fz_device* dev = nullptr;
  fz_rect cropBox = fz_empty_rect;
  fz_irect bbox = fz_empty_irect;
  fz_matrix ctm = fz_identity;
  float cw = 0, ch = 0;
  unsigned char* rgb = nullptr;
  int w = 0, h = 0;
  fz_var(page); fz_var(pix); fz_var(dev); fz_var(cropBox); fz_var(bbox);
  fz_var(ctm); fz_var(cw); fz_var(ch); fz_var(rgb); fz_var(w); fz_var(h);
  fz_var(limitW); fz_var(limitH);

  fz_try(ctx) {
    page = fz_load_page(ctx, d->doc, pageIdx);
    cropRect(crop, pad, fz_bound_page(ctx, page), cropBox, cw, ch);
    if (cw <= 0 || ch <= 0)
      fz_throw(ctx, FZ_ERROR_ARGUMENT, "empty crop rectangle");

    // Fit the crop into the requested pixel box. The draw device clips to the
    // pixmap, so the pixmap is sized to exactly the placed crop and no clip
    // path is needed here.
    const float zoom = std::min(limitW / cw, limitH / ch);
    w = std::max(1, (int)(cw * zoom + 0.5f));
    h = std::max(1, (int)(ch * zoom + 0.5f));

    bbox = fz_make_irect(0, 0, w, h);
    pix = fz_new_pixmap_with_bbox(ctx, fz_device_rgb(ctx), bbox, nullptr, 0);
    fz_clear_pixmap_with_value(ctx, pix, 0xFF);

    ctm = fz_concat(fz_translate(-cropBox.x0, -cropBox.y0),
                    fz_scale(zoom, zoom));

    dev = fz_new_draw_device(ctx, ctm, pix);
    fz_run_page(ctx, page, dev, fz_identity, nullptr);
    fz_close_device(ctx, dev);
    dev = nullptr;

    const int n = fz_pixmap_components(ctx, pix);
    const int stride = (int)fz_pixmap_stride(ctx, pix);
    const unsigned char* samples = fz_pixmap_samples(ctx, pix);

    rgb = (unsigned char*)std::malloc((size_t)w * (size_t)h * 3u);
    if (!rgb) fz_throw(ctx, FZ_ERROR_SYSTEM, "out of memory for preview");

    for (int y = 0; y < h; y++) {
      const unsigned char* src = samples + (size_t)y * (size_t)stride;
      unsigned char* dst = rgb + (size_t)y * (size_t)w * 3u;
      if (n >= 3) {
        for (int x = 0; x < w; x++) {
          dst[x * 3 + 0] = src[x * n + 0];
          dst[x * 3 + 1] = src[x * n + 1];
          dst[x * 3 + 2] = src[x * n + 2];
        }
      } else {
        for (int x = 0; x < w; x++) {
          dst[x * 3 + 0] = dst[x * 3 + 1] = dst[x * 3 + 2] = src[x * n];
        }
      }
    }
  }
  fz_always(ctx) {
    fz_drop_device(ctx, dev);
    fz_drop_pixmap(ctx, pix);
    if (page) fz_drop_page(ctx, page);
  }
  fz_catch(ctx) {
    err = fz_caught_message(ctx);
    std::free(rgb);
    return false;
  }

  out.rgb = rgb;
  out.w = w;
  out.h = h;
  return true;
}
