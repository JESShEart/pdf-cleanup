"""inksaver_pdfium.py - reference implementation of the cleaning rules, built on PDFium.

This is the version the macOS app mirrors (macos/Sources/InkSaverCore/Cleaner.swift).
Workflow: change the rules here, test on real PDFs, then port the same change to Swift.

Rules (per page object):
  * image / shading objects        -> removed
  * filled path, short side <= 2.5pt -> kept (it's a rule or table border), painted black
  * filled + stroked path           -> fill turned off, outline kept in black
  * filled path, larger             -> removed (backgrounds, banners, stripes, callouts)
  * stroked path                    -> kept, black
  * text                            -> kept, black, fully opaque
  * Form XObjects are flattened onto the page first (PDFium only rewrites page content)
  * pages with no text at all (likely scans) are left untouched and reported
  * annotations other than links    -> removed

Usage: python3 inksaver_pdfium.py in.pdf out.pdf
"""
import ctypes
import sys
import pypdfium2 as pdfium
import pypdfium2.raw as r

LINE_MAX = 2.5  # pt


class Stats(dict):
    def __missing__(self, k):
        return 0


def bounds(obj):
    l, b, rt, t = (ctypes.c_float() for _ in range(4))
    if not r.FPDFPageObj_GetBounds(obj, l, b, rt, t):
        return None
    return rt.value - l.value, t.value - b.value


def make_black(obj):
    r.FPDFPageObj_SetFillColor(obj, 0, 0, 0, 255)
    r.FPDFPageObj_SetStrokeColor(obj, 0, 0, 0, 255)


def decide(obj, stats):
    """Return True if the object should be removed. May modify the object in place."""
    t = r.FPDFPageObj_GetType(obj)
    if t == r.FPDF_PAGEOBJ_IMAGE:
        stats["images"] += 1; return True
    if t == r.FPDF_PAGEOBJ_SHADING:
        stats["shadings"] += 1; return True
    if t == r.FPDF_PAGEOBJ_TEXT:
        make_black(obj); stats["text"] += 1; return False
    if t == r.FPDF_PAGEOBJ_PATH:
        fillmode, stroke = ctypes.c_int(), r.FPDF_BOOL()
        r.FPDFPath_GetDrawMode(obj, fillmode, stroke)
        if fillmode.value != r.FPDF_FILLMODE_NONE:
            size = bounds(obj)
            if size and min(size) <= LINE_MAX:
                stats["lines_kept"] += 1          # thin fill = a rule / border
            elif stroke.value:
                r.FPDFPath_SetDrawMode(obj, r.FPDF_FILLMODE_NONE, 1)
                stats["fills_to_outline"] += 1    # keep the box outline only
            else:
                stats["fills_removed"] += 1
                return True
        make_black(obj)
        return False
    return False


def flatten_forms(page, stats):
    """Move the contents of every Form XObject onto the page itself.

    PDFium regenerates only the page's own content stream on save, so edits made
    inside a form would be lost. Flattening keeps each child's position by applying
    the form's matrix, and preserves stacking order by inserting at the form's index.
    """
    i = 0
    while i < r.FPDFPage_CountObjects(page):
        form = r.FPDFPage_GetObject(page, i)
        if r.FPDFPageObj_GetType(form) != r.FPDF_PAGEOBJ_FORM:
            i += 1; continue
        m = r.FS_MATRIX()
        r.FPDFPageObj_GetMatrix(form, m)
        for k in range(r.FPDFFormObj_CountObjects(form)):
            child = r.FPDFFormObj_GetObject(form, 0)
            r.FPDFFormObj_RemoveObject(form, child)
            r.FPDFPageObj_Transform(child, m.a, m.b, m.c, m.d, m.e, m.f)
            r.FPDFPage_InsertObjectAtIndex(page, child, i + 1 + k)
        r.FPDFPage_RemoveObject(page, form)
        r.FPDFPageObj_Destroy(form)
        stats["forms_flattened"] += 1
        # don't advance i: the first child now sits at i and may itself be a form


def has_text(page):
    tp = r.FPDFText_LoadPage(page)
    n = r.FPDFText_CountChars(tp)
    r.FPDFText_ClosePage(tp)
    return n > 0


def clean_page(page, stats):
    if not has_text(page):
        stats["pages_skipped_no_text"] += 1
        return
    flatten_forms(page, stats)
    for i in reversed(range(r.FPDFPage_CountObjects(page))):
        obj = r.FPDFPage_GetObject(page, i)
        if decide(obj, stats) and r.FPDFPage_RemoveObject(page, obj):
            r.FPDFPageObj_Destroy(obj)
    for i in reversed(range(r.FPDFPage_GetAnnotCount(page))):
        annot = r.FPDFPage_GetAnnot(page, i)
        sub = r.FPDFAnnot_GetSubtype(annot)
        r.FPDFPage_CloseAnnot(annot)
        if sub != r.FPDF_ANNOT_LINK:
            r.FPDFPage_RemoveAnnot(page, i); stats["annots"] += 1
    r.FPDFPage_GenerateContent(page)


def clean(src, dst):
    pdf = pdfium.PdfDocument(src)
    stats = Stats()
    for i in range(len(pdf)):
        page = pdf[i]
        clean_page(page.raw, stats)
        page.close()
    pdf.save(dst)
    pdf.close()
    return dict(stats)


if __name__ == "__main__":
    print(clean(sys.argv[1], sys.argv[2]))
