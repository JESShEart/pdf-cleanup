#!/bin/bash
# Builds a release "Ink Saver.app" into macos/build/.
# qpdf and the Homebrew libraries it needs are copied into the app, so people who
# run the app don't need Homebrew.
set -euo pipefail
cd "$(dirname "$0")/.."

[ -e Vendor/qpdf/lib ] || ./scripts/setup-qpdf.sh

swift build -c release --product InkSaver
swift build -c release --product inksaver-cli
BIN="$(swift build -c release --show-bin-path)"

APP="build/Ink Saver.app"
FW="$APP/Contents/Frameworks"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$FW" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/"
cp "$BIN/InkSaver" "$BIN/inksaver-cli" "$APP/Contents/MacOS/"

# Copy every non-system library a binary links against (recursively) into Frameworks,
# and point the binary at the bundled copy via @rpath.
bundle_deps() {
    local target="$1" dep name
    for dep in $(otool -L "$target" | tail -n +2 | awk '{print $1}' | grep -E '^(/opt/homebrew|/usr/local)/' || true); do
        name="$(basename "$dep")"
        if [ ! -f "$FW/$name" ]; then
            cp -L "$dep" "$FW/$name"
            chmod u+w "$FW/$name"
            install_name_tool -id "@rpath/$name" "$FW/$name" 2>/dev/null
            bundle_deps "$FW/$name"
        fi
        install_name_tool -change "$dep" "@rpath/$name" "$target" 2>/dev/null
    done
}
bundle_deps "$APP/Contents/MacOS/InkSaver"
bundle_deps "$APP/Contents/MacOS/inksaver-cli"

# Ad-hoc signatures: fine for running on your own Mac (and others, after right-click > Open).
for lib in "$FW"/*.dylib; do codesign --force -s - "$lib"; done
codesign --force --deep -s - "$APP"

FULL="$PWD/$APP"
echo
echo "Built $FULL"
echo "Bundled libraries: $(ls "$FW" | tr '\n' ' ')"
echo "Open with:    open \"$FULL\""
echo "Install with: cp -R \"$FULL\" /Applications/"
