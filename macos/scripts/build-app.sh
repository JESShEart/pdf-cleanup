#!/bin/bash
# Builds a release "Ink Saver.app" into macos/build/.
set -euo pipefail
cd "$(dirname "$0")/.."

[ -f Vendor/pdfium/lib/libpdfium.dylib ] || ./scripts/fetch-pdfium.sh

swift build -c release --product InkSaver
swift build -c release --product inksaver-cli
BIN="$(swift build -c release --show-bin-path)"

APP="build/Ink Saver.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/"
cp "$BIN/InkSaver" "$APP/Contents/MacOS/"
cp "$BIN/inksaver-cli" "$APP/Contents/MacOS/"
cp Vendor/pdfium/lib/libpdfium.dylib "$APP/Contents/Frameworks/"

# Ad-hoc signature: fine for running on your own Mac.
codesign --force --deep -s - "$APP"

FULL="$PWD/$APP"
echo "Built $FULL"
echo "Open with:    open \"$FULL\""
echo "Install with: cp -R \"$FULL\" /Applications/"
