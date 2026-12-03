#!/bin/bash
# Downloads prebuilt PDFium (universal: Apple Silicon + Intel) into Vendor/pdfium
# and copies its headers into the CPDFium module. Run once before building.
set -euo pipefail
cd "$(dirname "$0")/.."

URL="https://github.com/bblanchon/pdfium-binaries/releases/latest/download/pdfium-mac-univ.tgz"
DEST="Vendor/pdfium"

rm -rf "$DEST"
mkdir -p "$DEST"
echo "Downloading $URL"
curl -fL "$URL" | tar -xz -C "$DEST"

# Load via @rpath so dev builds and the .app bundle both find it.
install_name_tool -id @rpath/libpdfium.dylib "$DEST/lib/libpdfium.dylib"
codesign --force -s - "$DEST/lib/libpdfium.dylib"

rm -rf Sources/CPDFium/include/pdfium
mkdir -p Sources/CPDFium/include/pdfium
cp "$DEST"/include/*.h Sources/CPDFium/include/pdfium/

echo "PDFium ready: $(tr '\n' ' ' < "$DEST/VERSION" 2>/dev/null || echo 'version unknown')"
