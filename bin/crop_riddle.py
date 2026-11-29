#!/usr/bin/env python3
"""
crop_riddle.py -- cut the Schwedenraetsel ("GRAZWORTRÄTSEL") out of a
grazer.at PDF (e.g. "29. November 2026.pdf") and blow it up to fill one page.

The riddle block always occupies the same place on the page, so the crop
rectangle is a constant (measured once, given in PDF points):

    x  163.8 .. 585.9 pt      (left .. right edge of the riddle column)
    y   62.1 .. 614.7 pt      (top .. bottom edge, measured from the page top)

That covers the blue "GRAZWORTRÄTSEL" title bar, the entire crossword grid,
the "GEWINNSPIEL" box and the "Lösung:" letter boxes underneath.

The work is done with Ghostscript only (no Python PDF libs needed):
  1. crop : set the media box to the rectangle and shift the page origin
  2. fit  : scale the cropped page up so it fills a whole page

Usage:
    ./crop_riddle.py "29. November 2026.pdf"                 # page 46
    ./crop_riddle.py "29. November 2026.pdf" --page 44
    ./crop_riddle.py in.pdf -p 46 --pad 3 --page-size 595x842 --png
"""

import argparse
import os
import re
import subprocess
import sys

# Crop rectangle of the riddle, in PDF points, top-left origin.
# (x0, y_top, x1, y_bottom) -- measured on the Nov 2026 grazer.at layout,
# page size 606.616 x 819.214 pt. Every issue uses this exact same block.
RIDDLE_BOX = (163.8, 62.1, 585.9, 614.7)

# Image settings for the pdfwrite device: keep the original image resolution
# instead of letting Ghostscript downsample to 72 dpi (the crop gets enlarged).
IMAGE_OPTS = [
    "-dDownsampleColorImages=false",
    "-dDownsampleGrayImages=false",
    "-dDownsampleMonoImages=false",
    "-dAutoFilterColorImages=false",
    "-dAutoFilterGrayImages=false",
    "-dColorImageFilter=/FlateEncode",
    "-dGrayImageFilter=/FlateEncode",
]


class Fail(Exception):
    pass


def run(cmd):
    proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          text=True)
    if proc.returncode != 0:
        raise Fail("command failed:\n  %s\n%s" % (" ".join(cmd), proc.stdout.strip()))
    return proc.stdout


def gs(args):
    cmd = ["gs", "-q", "-dNOPAUSE", "-dBATCH", "-dSAFER",
           "-sDEVICE=pdfwrite", "-dAutoRotatePages=/None"] + IMAGE_OPTS + args
    run(cmd)


def page_size(pdf, page):
    """Width/height in points of one page, via pdfinfo."""
    out = run(["pdfinfo", "-f", str(page), "-l", str(page), pdf])
    m = re.search(r"Page\s+%d\s+size:\s*([\d.]+)\s*x\s*([\d.]+)\s*pts" % page, out)
    if not m:
        m = re.search(r"Page size:\s*([\d.]+)\s*x\s*([\d.]+)\s*pts", out)
    if not m:
        raise Fail("could not determine the page size of %r:\n%s" % (pdf, out.strip()))
    return float(m.group(1)), float(m.group(2))


def page_count(pdf):
    out = run(["pdfinfo", pdf])
    m = re.search(r"^Pages:\s*(\d+)", out, re.M)
    if not m:
        raise Fail("could not determine the page count of %r" % pdf)
    return int(m.group(1))


def parse_box(text):
    try:
        vals = tuple(float(v) for v in re.split(r"[,\s]+", text.strip()) if v)
    except ValueError:
        vals = ()
    if len(vals) != 4:
        raise Fail("--box needs 4 numbers: x0,y0,x1,y1 (points, from top-left)")
    return vals


def main(argv=None):
    ap = argparse.ArgumentParser(
        description="Crop the GRAZWORTRÄTSEL from a grazer.at PDF and "
                    "enlarge it to one full page.")
    ap.add_argument("pdf", help='input PDF, e.g. "29. November 2026.pdf"')
    ap.add_argument("-p", "--page", type=int, default=46,
                    help="page holding the riddle (default: 46)")
    ap.add_argument("-o", "--out",
                    help="output PDF (default: <name>-raetsel-p<page>.pdf)")
    ap.add_argument("--box", metavar="X0,Y0,X1,Y1",
                    help="override the crop rectangle in points, top-left origin "
                         "(default: %g,%g,%g,%g)" % RIDDLE_BOX)
    ap.add_argument("--pad", type=float, default=0.0, metavar="PT",
                    help="grow the crop rectangle by PT points on all sides "
                         "(clipped at the page edge, default: 0)")
    ap.add_argument("--page-size", metavar="WxH",
                    help="size of the output page in points "
                         "(default: size of the source page)")
    ap.add_argument("--png", action="store_true",
                    help="also write a PNG preview next to the output PDF")
    ap.add_argument("--dpi", type=int, default=150,
                    help="resolution of the --png preview (default: 150)")
    args = ap.parse_args(argv)

    if not os.path.isfile(args.pdf):
        raise Fail("no such file: %s" % args.pdf)

    pages = page_count(args.pdf)
    if not 1 <= args.page <= pages:
        raise Fail("page %d does not exist (PDF has %d pages)" % (args.page, pages))

    pw, ph = page_size(args.pdf, args.page)

    x0, y_top, x1, y_bot = parse_box(args.box) if args.box else RIDDLE_BOX
    if args.pad:
        x0, y_top = x0 - args.pad, y_top - args.pad
        x1, y_bot = x1 + args.pad, y_bot + args.pad
    # keep everything inside the page
    x0, y_top = max(x0, 0.0), max(y_top, 0.0)
    x1, y_bot = min(x1, pw), min(y_bot, ph)
    cw, ch = x1 - x0, y_bot - y_top
    if cw <= 0 or ch <= 0:
        raise Fail("empty crop rectangle")

    if args.page_size:
        m = re.fullmatch(r"\s*([\d.]+)\s*[xX*]\s*([\d.]+)\s*", args.page_size)
        if not m:
            raise Fail("--page-size needs WxH in points, e.g. 606.6x819.2")
        tw, th = float(m.group(1)), float(m.group(2))
    else:
        tw, th = pw, ph

    out = args.out or re.sub(r"\.pdf$", "", args.pdf, flags=re.I) + \
        "-raetsel-p%d.pdf" % args.page
    tmpdir = os.path.dirname(os.path.abspath(out)) or "."
    crop_pdf = os.path.join(tmpdir, ".crop_%d.pdf" % os.getpid())

    scale = min(tw / cw, th / ch)
    print("source : %s (page %d, %.1f x %.1f pt)" % (args.pdf, args.page, pw, ph))
    print("crop   : x %.1f-%.1f  y %.1f-%.1f  (%.1f x %.1f pt)" %
          (x0, x1, y_top, y_bot, cw, ch))
    print("output : %.1f x %.1f pt, scale %.3fx" % (tw, th, scale))

    # sanity check: the title of the puzzle must be inside the rectangle
    try:
        text = run(["pdftotext", "-f", str(args.page), "-l", str(args.page),
                    "-x", "%.1f" % x0, "-y", "%.1f" % y_top,
                    "-W", "%.1f" % cw, "-H", "%.1f" % ch,
                    args.pdf, "-"])
    except (Fail, OSError):
        text = ""
    if text and "RAZWORTR" not in text.upper():
        sys.stderr.write("warning: no \"GRAZWORTRÄTSEL\" found in the crop -- "
                         "wrong page or shifted layout?\n")

    try:
        # 1) crop: new media box = rectangle, shift the page origin onto it
        y_off = ph - y_bot                      # distance from page bottom
        gs(["-sOutputFile=" + crop_pdf,
            "-dFirstPage=%d" % args.page, "-dLastPage=%d" % args.page,
            "-dFIXEDMEDIA",
            "-dDEVICEWIDTHPOINTS=%.4f" % cw, "-dDEVICEHEIGHTPOINTS=%.4f" % ch,
            "-c", "<< /PageOffset [%.4f %.4f] >> setpagedevice" % (-x0, -y_off),
            "-f", args.pdf])

        # 2) scale up to the full page (keeps the aspect ratio, centred)
        gs(["-sOutputFile=" + out,
            "-dFIXEDMEDIA", "-dPDFFitPage",
            "-dDEVICEWIDTHPOINTS=%.4f" % tw, "-dDEVICEHEIGHTPOINTS=%.4f" % th,
            "-f", crop_pdf])

        if args.png:
            png = re.sub(r"\.pdf$", "", out, flags=re.I) + ".png"
            run(["pdftoppm", "-r", str(args.dpi), "-png", "-singlefile", out,
                 re.sub(r"\.png$", "", png)])
            print("preview: %s" % png)
    finally:
        for f in (crop_pdf,):
            if os.path.exists(f):
                os.remove(f)

    print("written: %s" % out)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Fail as exc:
        sys.stderr.write("error: %s\n" % exc)
        sys.exit(1)
