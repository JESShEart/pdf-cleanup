#!/bin/bash
# Adds "Print with Minimal Ink" to the PDF menu of every app's Print dialog.
# The cleaned PDF is saved to ~/Downloads and opened in Preview for printing.
set -euo pipefail

APP="${1:-/Applications/Ink Saver.app}"
CLI="$APP/Contents/MacOS/inksaver-cli"
[ -x "$CLI" ] || { echo "Can't find $CLI - build the app and copy it to /Applications first."; exit 1; }

DIR="$HOME/Library/PDF Services"
SERVICE="$DIR/Print with Minimal Ink"
mkdir -p "$DIR"

cat > "$SERVICE" <<EOF
#!/bin/bash
# Called by the macOS Print dialog with: \$1 = title, \$2 = options, \$3 = path to the PDF
NAME="\$(basename "\${1:-document}" .pdf | tr '/:' '--')"
OUT="\$HOME/Downloads/\$NAME-minimal-ink.pdf"
"$CLI" "\$3" "\$OUT" && open -a Preview "\$OUT"
EOF
chmod +x "$SERVICE"
echo "Installed: $SERVICE"
