# PDF Cleanup

A macOS tool that strips an invoice or statement PDF down to plain text and table lines, so printing it uses as little ink as possible.

![Before and after](prototype/samples/before_after.png)

## What it does
- Removes images (logos, watermarks) and gradient fills
- Removes background fills, banners, zebra-striped rows and colored callouts
- Keeps table grid lines and box outlines (thin fills under 2.5pt are treated as lines)
- Turns all text and lines black, so white-on-dark text stays readable
- Leaves the text as real, selectable text
- Flattens nested groups (e.g. "PAID" stamps) so they get cleaned too
- Leaves pages with no text alone (likely scans) instead of blanking them

On the sample invoice, ink coverage drops from 18.0% to 2.9% (about 84% less).

## Layout
- `macos/` – the **Ink Saver** macOS app (SwiftUI + PDFium)
- `prototype/inksaver_pdfium.py` – the reference version of the cleaning rules; the app mirrors it
- `prototype/inksaver.py` – the first prototype (pikepdf, edits raw content streams)

## Workflow for changing the rules
1. Change `prototype/inksaver_pdfium.py` and test it on real PDFs (`compare.py` shows before/after).
2. Port the same change to `macos/Sources/InkSaverCore/Cleaner.swift` – the two files are laid out the same way.

## Building the Mac app
Needs Xcode (or the Xcode command line tools) on macOS 13+.
```
cd macos
./scripts/fetch-pdfium.sh        # once: downloads PDFium into macos/Vendor
./scripts/build-app.sh           # builds macos/build/Ink Saver.app
cp -R "build/Ink Saver.app" /Applications/
```
To work on it in Xcode: run `fetch-pdfium.sh` once, then open `macos/Package.swift` in Xcode and run the **InkSaver** scheme.

Command line: `swift run inksaver-cli invoice.pdf` writes `invoice-minimal-ink.pdf` next to it.

Print dialog: `./scripts/install-pdf-service.sh` adds **Print with Minimal Ink** to the PDF menu in every app's Print dialog.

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
- Scanned statements (each page is a single image) are left as-is; cleaning them would need OCR
- Pattern fills and transparency groups are untested
