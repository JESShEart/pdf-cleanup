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
Homebrew's qpdf only runs on your Mac's macOS version or newer, so an app built this way may not open on older macOS.
To build one that opens on macOS 13 and later (as the GitHub releases do), run `./scripts/build-qpdf.sh` instead of
`setup-qpdf.sh`: it builds qpdf from source (needs `cmake`, e.g. `brew install cmake`).

To work on it in Xcode: run `setup-qpdf.sh` once, then open `macos/Package.swift` and run the **InkSaver** scheme.

## Releases and updates
GitHub Actions (`.github/workflows/release.yml`) builds the app on every pull request as a check. To publish a release:
1. Bump `AppVersion.current` in `macos/Sources/InkSaverCore/Version.swift` (e.g. `1.3`) and merge it to `main`.
2. Either push a tag with the same number (`git tag 1.3 && git push origin 1.3`), or open **Actions > Build and release > Run workflow** on `main`.

The workflow builds `Ink Saver.app`, zips it and publishes it as a release. The app checks the latest release
at launch (and from **Ink Saver > Check for Updates…**), offers to install a newer one, swaps itself and relaunches.
It turns this off with **Check for Updates Automatically** in the same menu.

The app is only ad-hoc signed (no Apple Developer ID), so the first download of a release needs
**System Settings > Privacy & Security > Open Anyway**. Updates installed by the app itself don't ask again.
For auto-updating to work, the app has to live in a folder it can write to (like Applications), not run straight from Downloads.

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
