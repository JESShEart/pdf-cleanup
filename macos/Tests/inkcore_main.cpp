// Standalone test driver for InkCore.cpp (no Swift needed).
// Build on Linux or macOS, e.g.:
//   g++ -std=c++17 -O1 -I../Sources/CInkCore/include -I<qpdf include dir>
//       inkcore_main.cpp ../Sources/CInkCore/InkCore.cpp -lqpdf -o inkcore   (one line)
// Usage: ./inkcore in.pdf out.pdf

#include "InkCore.h"
#include <cstdio>

int main(int argc, char **argv) {
    if (argc < 3) { std::fprintf(stderr, "usage: %s in.pdf out.pdf\n", argv[0]); return 2; }
    ink_options opt{2.5, 1};
    ink_report r{};
    char err[512];
    if (!ink_clean(argv[1], argv[2], opt, &r, err, sizeof err)) {
        std::fprintf(stderr, "error: %s\n", err);
        return 1;
    }
    std::printf("pages=%d images=%d inline_images=%d shadings=%d fills_removed=%d lines_kept=%d "
                "fills_to_outline=%d forms=%d annots_removed=%d skipped=%d\n",
                r.pages, r.images, r.inline_images, r.shadings, r.fills_removed, r.lines_kept,
                r.fills_to_outline, r.forms, r.annots_removed, r.skipped_count);
    return 0;
}
