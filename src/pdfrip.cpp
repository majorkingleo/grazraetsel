/********************************************************************************
*                                                                               *
*   pdfrip -- console driver for the PDF engine                                 *
*                                                                               *
*   Not shipped with the GUI; it exists so that pdfengine.cpp can be verified   *
*   against bin/crop_riddle.py on the command line, on this host and under      *
*   Wine, without starting a GUI.                                               *
*                                                                               *
*   usage: pdfrip in.pdf [page] --out out.pdf [--find] [--pad PT]               *
*                 [--size WxH] [--preview WIDTHxHEIGHT] [--png out.ppm]         *
*                                                                               *
********************************************************************************/
#include "pdfengine.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

static void usage() {
  std::fprintf(stderr,
               "usage: pdfrip in.pdf [page] --out out.pdf\n"
               "              [--find] [--pad PT] [--size WxH]\n"
               "              [--preview WxH] [--ppm out.ppm]\n"
               "\n"
               "  page            1-based page number (default 46)\n"
               "  --find          search for GRAZWORTRAETSEL and use that page\n"
               "  --pad PT        grow the crop rectangle by PT points\n"
               "  --size WxH      output page size in points (default: source)\n"
               "  --preview WxH   render a preview that fits in W x H pixels\n"
               "  --ppm FILE      write the preview as a binary PPM file\n");
}

int main(int argc, char** argv) {
  std::string in, out, ppm;
  int page = RIDDLE_DEFAULT_PAGE;
  double pad = 0, outW = 0, outH = 0;
  int prevW = 0, prevH = 0;
  bool find = false;
  bool havePage = false;

  for (int i = 1; i < argc; i++) {
    const std::string a = argv[i];
    if (a == "--out" && i + 1 < argc) {
      out = argv[++i];
    } else if (a == "--find") {
      find = true;
    } else if (a == "--pad" && i + 1 < argc) {
      pad = std::atof(argv[++i]);
    } else if (a == "--size" && i + 1 < argc) {
      if (std::sscanf(argv[++i], "%lfx%lf", &outW, &outH) != 2) {
        usage();
        return 2;
      }
    } else if (a == "--preview" && i + 1 < argc) {
      if (std::sscanf(argv[++i], "%dx%d", &prevW, &prevH) != 2) {
        usage();
        return 2;
      }
    } else if (a == "--ppm" && i + 1 < argc) {
      ppm = argv[++i];
    } else if (a == "-h" || a == "--help") {
      usage();
      return 0;
    } else if (a.size() > 2 && a[0] == '-' && a[1] == '-') {
      usage();
      return 2;
    } else if (in.empty()) {
      in = a;
    } else {
      page = std::atoi(a.c_str());
      havePage = true;
    }
  }

  if (in.empty() || out.empty()) {
    usage();
    return 2;
  }
  (void)havePage;

  PdfEngine engine;
  std::string err;

  if (!engine.open(in, err)) {
    std::fprintf(stderr, "error: cannot open %s: %s\n", in.c_str(), err.c_str());
    return 1;
  }

  const int pages = engine.pageCount();
  double srcW = 0, srcH = 0;

  if (find) {
    const int idx = engine.findPage(RIDDLE_KEYWORD);
    if (idx < 0) {
      std::fprintf(stderr, "error: \"GRAZWORTR\xc3\x84TSEL\" not found in %s\n",
                   in.c_str());
      return 1;
    }
    page = idx + 1;
    std::printf("found \"GRAZWORTR\xc3\x84TSEL\" on page %d\n", page);
  }

  if (page < 1 || page > pages) {
    std::fprintf(stderr, "error: page %d does not exist (%d pages)\n", page, pages);
    return 1;
  }
  if (!engine.pageSize(page - 1, srcW, srcH, err)) {
    std::fprintf(stderr, "error: %s\n", err.c_str());
    return 1;
  }

  const double tw = outW > 0 ? outW : srcW;
  const double th = outH > 0 ? outH : srcH;

  std::printf("source : %s (page %d of %d, %.1f x %.1f pt)\n", in.c_str(), page,
              pages, srcW, srcH);
  std::printf("crop   : x %.1f-%.1f  y %.1f-%.1f\n", RIDDLE_BOX.x0,
              RIDDLE_BOX.x1, RIDDLE_BOX.y_top, RIDDLE_BOX.y_bot);
  std::printf("output : %.1f x %.1f pt\n", tw, th);

  ExportInfo info;
  if (!engine.exportPdf(page - 1, RIDDLE_BOX, pad, outW, outH, out, err,
                        &info)) {
    std::fprintf(stderr, "error: export failed: %s\n", err.c_str());
    return 1;
  }
  std::printf("written: %s\n", out.c_str());
  if (info.rasterised) {
    std::printf("note   : page rasterised at %.0f dpi (%s)\n", info.dpi,
                info.fallbackReason.c_str());
  }

  if (prevW > 0 && prevH > 0) {
    Preview p;
    if (!engine.renderPreview(page - 1, RIDDLE_BOX, pad, prevW, prevH, p, err)) {
      std::fprintf(stderr, "error: preview failed: %s\n", err.c_str());
      return 1;
    }
    std::printf("preview: %d x %d px\n", p.w, p.h);

    if (!ppm.empty()) {
      FILE* f = std::fopen(ppm.c_str(), "wb");
      if (!f) {
        std::fprintf(stderr, "error: cannot write %s\n", ppm.c_str());
      } else {
        std::fprintf(f, "P6\n%d %d\n255\n", p.w, p.h);
        std::fwrite(p.rgb, 1, (size_t)p.w * (size_t)p.h * 3u, f);
        std::fclose(f);
        std::printf("preview: %s\n", ppm.c_str());
      }
    }
    freePreview(p);
  }

  return 0;
}
