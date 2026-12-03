# PDF Cleanup

A macOS tool that strips an invoice or statement PDF down to plain text and table lines, so printing it uses as little ink as possible.

![Before and after](prototype/samples/before_after.png)

## What it does
- Removes images (logos, watermarks) and gradient fills
- Removes background fills, banners, zebra-striped rows and colored callouts
- Keeps table grid lines and box outlines (thin fills under 2.5pt are treated as lines)
- Turns all text and lines black, so white-on-dark text stays readable
- Leaves the text as real, selectable text

On the sample invoice, ink coverage drops from 17.7% to 2.5% (about 86% less).

## Layout
- `prototype/` – Python prototype used to work out the cleaning rules
- `macos/` – the macOS app (coming next)

## Running the prototype
```
pip install pikepdf pypdfium2 pillow reportlab
cd prototype
python3 inksaver.py in.pdf out.pdf                       # clean a PDF
python3 compare.py in.pdf out.pdf before_after.png       # side-by-side + ink estimate
python3 make_sample.py                                   # regenerate the test invoice
```

## Real documents
Put real invoices/statements in `real-docs/` for testing. That folder is git-ignored, so they never get committed.

## Known gaps
- Scanned statements (each page is a single image) need an OCR step
- Pattern fills and transparency groups are untested
