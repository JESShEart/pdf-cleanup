"""inksaver.py - reference implementation of the cleaning rules.

The macOS app's engine (macos/Sources/CInkCore/InkCore.cpp) mirrors this file.
Workflow: change the rules here, test on real PDFs, then port the same change to InkCore.cpp.

Rewrites each page's content stream:
  * drops raster images (XObject images and inline images) and shadings (sh)
  * drops filled areas (backgrounds, banners, zebra stripes, callouts)
  * keeps thin filled shapes (<= LINE_MAX pt on their short side) - these are rules/table borders
  * keeps stroked paths (table grid lines, box outlines)
  * forces every color to black, so white-on-dark text stays readable
  * recurses into Form XObjects; drops non-link annotations
  * leaves pages with no text untouched (likely scans - removing the image would blank them)

Usage: python3 inksaver.py in.pdf out.pdf
"""
import sys
import pikepdf
from pikepdf import Name, Operator

LINE_MAX = 2.5          # filled shapes thinner than this (pt) are treated as lines
NONSTROKE_COLOR = {"rg", "k", "g", "sc", "scn", "cs"}
STROKE_COLOR = {"RG", "K", "G", "SC", "SCN", "CS"}
PATH_BUILD = {"m", "l", "c", "v", "y", "re", "h"}
FILL_ONLY = {"f", "F", "f*"}
FILL_STROKE = {"B": "S", "B*": "S", "b": "s", "b*": "s"}
TEXT_SHOW = {"Tj", "TJ", "'", '"'}


def mat_mul(a, b):
    """Multiply two PDF matrices [a b c d e f]: returns a x b."""
    return [a[0]*b[0] + a[1]*b[2], a[0]*b[1] + a[1]*b[3],
            a[2]*b[0] + a[3]*b[2], a[2]*b[1] + a[3]*b[3],
            a[4]*b[0] + a[5]*b[2] + b[4], a[4]*b[1] + a[5]*b[3] + b[5]]


def apply(m, x, y):
    return m[0]*x + m[2]*y + m[4], m[1]*x + m[3]*y + m[5]


def op(name, *args):
    return pikepdf.ContentStreamInstruction(list(args), Operator(name))


class Cleaner:
    def __init__(self, pdf):
        self.pdf = pdf
        self.done_forms = set()
        self.stats = dict(images=0, inline_images=0, shadings=0, fills_dropped=0,
                          lines_kept=0, forms=0, annots=0, skipped_pages=[])

    def clean_stream(self, instructions, resources, ctm0):
        xobjs = resources.get("/XObject", {}) if resources is not None else {}
        out, stack, ctm, pts = [], [], list(ctm0), []

        for operands, operator in instructions:
            o = str(operator)

            if o == "q":
                stack.append(list(ctm))
            elif o == "Q":
                ctm = stack.pop() if stack else list(ctm0)
            elif o == "cm":
                ctm = mat_mul([float(v) for v in operands], ctm)

            # --- path construction: remember device-space points for size test
            if o in PATH_BUILD:
                v = [float(x) for x in operands]
                if o == "re":
                    x, y, w, h = v
                    pts += [apply(ctm, x, y), apply(ctm, x + w, y + h),
                            apply(ctm, x + w, y), apply(ctm, x, y + h)]
                else:
                    pts += [apply(ctm, v[i], v[i + 1]) for i in range(0, len(v), 2)]
                out.append(op(o, *operands)); continue

            if o in FILL_ONLY:
                if pts:
                    xs, ys = [p[0] for p in pts], [p[1] for p in pts]
                    thin = min(max(xs) - min(xs), max(ys) - min(ys)) <= LINE_MAX
                else:
                    thin = False
                if thin:
                    self.stats["lines_kept"] += 1
                    out.append(op(o, *operands))
                else:
                    self.stats["fills_dropped"] += 1
                    out.append(op("n"))          # end path without painting (keeps clipping intact)
                pts = []; continue
            if o in FILL_STROKE:
                out.append(op(FILL_STROKE[o])); pts = []; continue
            if o in {"S", "s", "n"}:
                out.append(op(o, *operands)); pts = []; continue

            # --- colors: everything becomes black
            if o in NONSTROKE_COLOR:
                out.append(op("g", 0)); continue
            if o in STROKE_COLOR:
                out.append(op("G", 0)); continue

            # --- images & shadings
            if o == "sh":
                self.stats["shadings"] += 1; continue
            if o == "INLINE IMAGE":
                self.stats["inline_images"] += 1; continue
            if o == "Do":
                xo = xobjs.get(operands[0]) if xobjs else None
                if xo is not None and xo.get("/Subtype") == Name.Image:
                    self.stats["images"] += 1; continue
                if xo is not None and xo.get("/Subtype") == Name.Form:
                    self.clean_form(xo, ctm)

            out.append(op(o, *operands) if not isinstance(operands, pikepdf.PdfInlineImage) else (operands, operator))
        return out

    def clean_form(self, form, ctm):
        key = form.objgen
        if key in self.done_forms:
            return
        self.done_forms.add(key)
        self.stats["forms"] += 1
        fm = [float(v) for v in form.get("/Matrix", [1, 0, 0, 1, 0, 0])]
        instr = pikepdf.parse_content_stream(form)
        new = self.clean_stream(instr, form.get("/Resources"), mat_mul(fm, ctm))
        form.write(pikepdf.unparse_content_stream(new))

    def has_text(self, instructions, resources, depth=0):
        """Does this content (or a form it draws) show any text?"""
        xobjs = resources.get("/XObject", {}) if resources is not None else {}
        for operands, operator in instructions:
            o = str(operator)
            if o in TEXT_SHOW:
                return True
            if o == "Do" and depth < 8 and xobjs:
                xo = xobjs.get(operands[0])
                if xo is not None and xo.get("/Subtype") == Name.Form:
                    res = xo.get("/Resources", resources)
                    if self.has_text(pikepdf.parse_content_stream(xo), res, depth + 1):
                        return True
        return False

    def clean_page(self, page, number):
        page.contents_coalesce()
        instr = pikepdf.parse_content_stream(page)
        if not self.has_text(instr, page.obj.get("/Resources")):
            self.stats["skipped_pages"].append(number)
            return
        new = self.clean_stream(instr, page.obj.get("/Resources"), [1, 0, 0, 1, 0, 0])
        page.obj.Contents = self.pdf.make_stream(pikepdf.unparse_content_stream(new))
        if "/Annots" in page.obj:
            keep = pikepdf.Array([a for a in page.obj.Annots if a.get("/Subtype") == Name.Link])
            self.stats["annots"] += len(page.obj.Annots) - len(keep)
            page.obj.Annots = keep


def main(src, dst):
    with pikepdf.open(src) as pdf:
        c = Cleaner(pdf)
        for number, page in enumerate(pdf.pages, start=1):
            c.clean_page(page, number)
        pdf.remove_unreferenced_resources()
        pdf.save(dst, compress_streams=True)
    print(f"{src} -> {dst}: {c.stats}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
