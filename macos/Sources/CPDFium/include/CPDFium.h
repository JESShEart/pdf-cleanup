#ifndef CPDFIUM_H
#define CPDFIUM_H

// PDFium headers are copied into include/pdfium/ by scripts/fetch-pdfium.sh.
#include "pdfium/fpdfview.h"
#include "pdfium/fpdf_edit.h"
#include "pdfium/fpdf_text.h"
#include "pdfium/fpdf_annot.h"
#include "pdfium/fpdf_save.h"

// Saves `doc` to `path` as a full (non-incremental) copy. Returns 1 on success.
int inksaver_save(FPDF_DOCUMENT doc, const char *path);

#endif
