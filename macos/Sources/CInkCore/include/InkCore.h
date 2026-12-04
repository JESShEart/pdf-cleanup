#ifndef INKCORE_H
#define INKCORE_H

// C interface to the cleaning engine (InkCore.cpp, built on qpdf).
// Swift calls this; the C++ stays behind it.

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define INK_MAX_SKIPPED 64

typedef struct {
    int pages;
    int images;            // image XObjects removed
    int inline_images;     // inline images removed
    int shadings;          // gradient (sh) fills removed
    int fills_removed;     // background fills removed
    int lines_kept;        // thin fills kept as lines
    int fills_to_outline;  // fill+stroke shapes reduced to their outline
    int forms;             // form XObjects cleaned
    int annots_removed;    // non-link annotations removed
    int skipped_count;     // pages left untouched because they had no text
    int skipped[INK_MAX_SKIPPED];  // 1-based page numbers (first INK_MAX_SKIPPED)
} ink_report;

typedef struct {
    double line_max;          // filled shapes this thin (pt) or thinner are kept as lines; e.g. 2.5
    int skip_pages_without_text;  // 1 = leave text-less pages (scans) untouched
} ink_options;

// Cleans `input` and writes the result to `output`.
// Returns 1 on success; on failure returns 0 and puts a message in `err`.
int ink_clean(const char *input, const char *output, ink_options options,
              ink_report *report, char *err, size_t err_len);

#ifdef __cplusplus
}
#endif

#endif
