#!/bin/bash
# Builds qpdf (with libjpeg-turbo linked in statically) from source for macOS 13 and later,
# and links it into Vendor/qpdf in place of Homebrew's copy.
#
# Why: Homebrew's qpdf is built for the macOS version of the Mac that installed it, so an app
# built with it only opens on that macOS version or newer. Releases (built by GitHub Actions on
# the newest macOS) use this script so they open on every macOS the app supports.
# For your own Mac, setup-qpdf.sh (Homebrew) is enough.
#
# Usage: scripts/build-qpdf.sh [prefix]     (default prefix: /usr/local/inksaver-qpdf)
# The prefix must be under /usr/local or /opt/homebrew, because build-app.sh copies libraries
# from there into the app.
set -euo pipefail
cd "$(dirname "$0")/.."

QPDF_VERSION=12.4.3
JPEG_VERSION=3.2.2
export MACOSX_DEPLOYMENT_TARGET=13.0

PREFIX="${1:-/usr/local/inksaver-qpdf}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [ ! -f "$PREFIX/lib/libqpdf.dylib" ] && [ ! -f "$PREFIX/lib/libqpdf.so" ]; then
    mkdir -p "$PREFIX" 2>/dev/null || { sudo mkdir -p "$PREFIX" && sudo chown "$(id -u)" "$PREFIX"; }

    git clone -q --depth 1 -b "$JPEG_VERSION" https://github.com/libjpeg-turbo/libjpeg-turbo "$WORK/jpeg"
    cmake -S "$WORK/jpeg" -B "$WORK/jpeg/build" -G "Unix Makefiles" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
        -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_TURBOJPEG=OFF \
        ${JPEG_CMAKE_EXTRA:-}
    cmake --build "$WORK/jpeg/build" -j "$(sysctl -n hw.ncpu 2>/dev/null || nproc)"
    cmake --install "$WORK/jpeg/build"

    git clone -q --depth 1 -b "v$QPDF_VERSION" https://github.com/qpdf/qpdf "$WORK/qpdf"
    # Only our own prefix is searched for libjpeg; zlib and crypto come from macOS itself.
    PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig" \
    cmake -S "$WORK/qpdf" -B "$WORK/qpdf/build" -G "Unix Makefiles" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_PREFIX_PATH="$PREFIX" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
        -DCMAKE_INSTALL_NAME_DIR="$PREFIX/lib" \
        -DBUILD_SHARED_LIBS=ON -DBUILD_STATIC_LIBS=OFF -DSTATIC_JPEG=ON \
        -DUSE_IMPLICIT_CRYPTO=OFF -DREQUIRE_CRYPTO_NATIVE=ON \
        -DBUILD_DOC=OFF -DINSTALL_EXAMPLES=OFF -DINSTALL_MANUAL=OFF
    cmake --build "$WORK/qpdf/build" -j "$(sysctl -n hw.ncpu 2>/dev/null || nproc)" --target libqpdf
    cmake --install "$WORK/qpdf/build" --component lib
    cmake --install "$WORK/qpdf/build" --component dev
fi

mkdir -p Vendor/qpdf
ln -sfn "$PREFIX/include" Vendor/qpdf/include
ln -sfn "$PREFIX/lib" Vendor/qpdf/lib
echo "qpdf $QPDF_VERSION for macOS $MACOSX_DEPLOYMENT_TARGET+ ready in $PREFIX"
