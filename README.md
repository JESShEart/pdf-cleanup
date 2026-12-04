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

On the sample invoice, ink coverage drops from 18.0% to 2.8% (about 84% less); on a real Type3-font statement, 26.4% to 3.7% (86% less) with all text kept.

## Layout
- `macos/` – the **Ink Saver** macOS app (SwiftUI). The cleaning engine is C++ on [qpdf](https://qpdf.sourceforge.io) (`macos/Sources/CInkCore/InkCore.cpp`).
- `prototype/inksaver.py` – the reference version of the cleaning rules (Python + pikepdf, which also uses qpdf). The app's engine mirrors it.

## Workflow for changing the rules
1. Change `prototype/inksaver.py` and test it on real PDFs (`compare.py` shows before/after + ink estimate).
2. Port the same change to `macos/Sources/CInkCore/InkCore.cpp` – the two are laid out the same way.
3. Optional: test the C++ engine without Xcode using `macos/Tests/inkcore_main.cpp` (build line in the file).

## Building the Mac app
Needs Xcode or the Command Line Tools, and Homebrew (only on the Mac that builds it).
```
cd macos
./scripts/setup-qpdf.sh          # once: installs qpdf via Homebrew and links it into macos/Vendor
./scripts/build-app.sh           # builds macos/build/Ink Saver.app
```
The script copies qpdf and its libraries into the app, so the finished app runs without Homebrew
(on Apple Silicon Macs, since Homebrew there provides Apple Silicon libraries).

To work on it in Xcode: run `setup-qpdf.sh` once, then open `macos/Package.swift` and run the **InkSaver** scheme.

Command line: `swift run inksaver-cli invoice.pdf` writes `invoice-minimal-ink.pdf` next to it.

Print dialog: `./scripts/install-pdf-service.sh` adds **Print with Minimal Ink** to the PDF menu in every app's Print dialog.

## Why qpdf (and not PDFium)
The first version of the app used PDFium, which re-writes a page's whole content stream after any edit.
PDFium writes text in **Type3 fonts** (common in PDFs saved from Chrome) incorrectly when it does that,
so those pages lost all their text. The qpdf engine edits the content stream in place and copies text
operators unchanged, so text survives in any font type. The app also double-checks: it compares each
page's text before and after cleaning and warns if anything went missing.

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
