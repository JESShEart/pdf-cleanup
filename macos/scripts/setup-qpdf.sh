#!/bin/bash
# One-time setup: installs qpdf with Homebrew (if needed) and links it into Vendor/qpdf,
# where Package.swift looks for it. Only needed on the Mac that builds the app.
set -euo pipefail
cd "$(dirname "$0")/.."

command -v brew >/dev/null || { echo "Homebrew is required to build (https://brew.sh)."; exit 1; }
brew list qpdf >/dev/null 2>&1 || brew install qpdf

PREFIX="$(brew --prefix qpdf)"
mkdir -p Vendor/qpdf
ln -sfn "$PREFIX/include" Vendor/qpdf/include
ln -sfn "$PREFIX/lib" Vendor/qpdf/lib

# Leftovers from the earlier PDFium-based version
rm -rf Vendor/pdfium Sources/CPDFium

echo "qpdf ready: $(brew list --versions qpdf)"
