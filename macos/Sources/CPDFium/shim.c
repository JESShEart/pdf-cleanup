#include "CPDFium.h"
#include <stdio.h>

// FPDF_SaveAsCopy streams through a callback struct. Wrapping it here keeps the
// C function-pointer plumbing out of Swift.
typedef struct {
    FPDF_FILEWRITE base;   // must be first: PDFium hands this pointer back to us
    FILE *fp;
} InkFileWrite;

static int ink_write_block(FPDF_FILEWRITE *self, const void *data, unsigned long size) {
    InkFileWrite *w = (InkFileWrite *)self;
    return fwrite(data, 1, size, w->fp) == size ? 1 : 0;
}

int inksaver_save(FPDF_DOCUMENT doc, const char *path) {
    FILE *fp = fopen(path, "wb");
    if (!fp) return 0;
    InkFileWrite w;
    w.base.version = 1;
    w.base.WriteBlock = ink_write_block;
    w.fp = fp;
    int ok = FPDF_SaveAsCopy(doc, &w.base, FPDF_NO_INCREMENTAL) ? 1 : 0;
    if (fclose(fp) != 0) ok = 0;
    return ok;
}
