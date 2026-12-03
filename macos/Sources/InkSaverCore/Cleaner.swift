import Foundation
import CPDFium

// Cleaning rules. Keep in step with prototype/inksaver_pdfium.py:
// change and test the rules there first, then port the change here.

public struct CleanOptions: Sendable {
    /// Filled shapes whose short side is at most this many points are treated as lines.
    public var lineMax: Float = 2.5
    /// Leave pages with no text untouched (they're usually scans; removing the image would blank them).
    public var skipPagesWithoutText = true
    public init() {}
}

public struct CleanReport: Sendable {
    public var pages = 0
    public var images = 0
    public var shadings = 0
    public var textObjects = 0
    public var linesKept = 0
    public var fillsToOutline = 0
    public var fillsRemoved = 0
    public var formsFlattened = 0
    public var annotationsRemoved = 0
    /// 1-based numbers of pages left untouched because they had no text.
    public var skippedPages: [Int] = []

    public var summary: String {
        var s = "Removed \(images) image(s), \(shadings) gradient(s), \(fillsRemoved) background fill(s)"
        if annotationsRemoved > 0 { s += ", \(annotationsRemoved) annotation(s)" }
        s += " · kept \(linesKept + fillsToOutline) line/outline shape(s)"
        if !skippedPages.isEmpty {
            let list = skippedPages.map(String.init).joined(separator: ", ")
            s += " · page(s) \(list) left as-is (no text - probably scanned)"
        }
        return s
    }
}

public enum CleanError: LocalizedError {
    case openFailed(URL, UInt)
    case saveFailed(URL)

    public var errorDescription: String? {
        switch self {
        case let .openFailed(url, code):
            let why = code == UInt(FPDF_ERR_PASSWORD) ? "it is password-protected" : "PDFium error \(code)"
            return "Couldn't open \(url.lastPathComponent): \(why)."
        case let .saveFailed(url):
            return "Couldn't save \(url.lastPathComponent)."
        }
    }
}

private let pdfiumReady: Void = { FPDF_InitLibrary() }()

public enum InkCleaner {
    /// PDFium is not thread-safe; one document at a time.
    private static let lock = NSLock()

    public static func clean(input: URL, output: URL, options: CleanOptions = .init()) throws -> CleanReport {
        _ = pdfiumReady
        lock.lock(); defer { lock.unlock() }

        guard let doc = FPDF_LoadDocument(input.path, nil) else {
            throw CleanError.openFailed(input, UInt(FPDF_GetLastError()))
        }
        defer { FPDF_CloseDocument(doc) }

        var report = CleanReport()
        let pageCount = FPDF_GetPageCount(doc)
        report.pages = Int(pageCount)
        for i in 0..<pageCount {
            guard let page = FPDF_LoadPage(doc, i) else { continue }
            cleanPage(page, number: Int(i) + 1, options: options, report: &report)
            FPDF_ClosePage(page)
        }

        guard inksaver_save(doc, output.path) != 0 else { throw CleanError.saveFailed(output) }
        return report
    }

    // MARK: - Page

    private static func cleanPage(_ page: FPDF_PAGE, number: Int, options: CleanOptions, report: inout CleanReport) {
        if options.skipPagesWithoutText && !hasText(page) {
            report.skippedPages.append(number)
            return
        }

        flattenForms(page, report: &report)

        var i = FPDFPage_CountObjects(page) - 1
        while i >= 0 {
            if let obj = FPDFPage_GetObject(page, i),
               shouldRemove(obj, options: options, report: &report),
               FPDFPage_RemoveObject(page, obj) != 0 {
                FPDFPageObj_Destroy(obj)
            }
            i -= 1
        }

        var a = FPDFPage_GetAnnotCount(page) - 1
        while a >= 0 {
            if let annot = FPDFPage_GetAnnot(page, a) {
                let subtype = FPDFAnnot_GetSubtype(annot)
                FPDFPage_CloseAnnot(annot)
                if subtype != FPDF_ANNOT_LINK, FPDFPage_RemoveAnnot(page, a) != 0 {
                    report.annotationsRemoved += 1
                }
            }
            a -= 1
        }

        FPDFPage_GenerateContent(page)
    }

    private static func hasText(_ page: FPDF_PAGE) -> Bool {
        guard let textPage = FPDFText_LoadPage(page) else { return false }
        defer { FPDFText_ClosePage(textPage) }
        return FPDFText_CountChars(textPage) > 0
    }

    /// PDFium only regenerates the page's own content stream on save, so edits inside a
    /// Form XObject would be lost. Move each form's children onto the page instead,
    /// keeping their position (form matrix) and stacking order (insert at the form's index).
    private static func flattenForms(_ page: FPDF_PAGE, report: inout CleanReport) {
        var i: Int32 = 0
        while i < FPDFPage_CountObjects(page) {
            guard let form = FPDFPage_GetObject(page, i),
                  FPDFPageObj_GetType(form) == FPDF_PAGEOBJ_FORM else {
                i += 1
                continue
            }
            var m = FS_MATRIX()
            FPDFPageObj_GetMatrix(form, &m)
            let childCount = Int(FPDFFormObj_CountObjects(form))
            for k in 0..<max(childCount, 0) {
                guard let child = FPDFFormObj_GetObject(form, 0),
                      FPDFFormObj_RemoveObject(form, child) != 0 else { break }
                FPDFPageObj_Transform(child, Double(m.a), Double(m.b), Double(m.c),
                                      Double(m.d), Double(m.e), Double(m.f))
                FPDFPage_InsertObjectAtIndex(page, child, Int(i) + 1 + k)
            }
            if FPDFPage_RemoveObject(page, form) != 0 { FPDFPageObj_Destroy(form) }
            report.formsFlattened += 1
            // don't advance i: the first child now sits at i and may itself be a form
        }
    }

    // MARK: - Objects

    private static func makeBlack(_ obj: FPDF_PAGEOBJECT) {
        FPDFPageObj_SetFillColor(obj, 0, 0, 0, 255)
        FPDFPageObj_SetStrokeColor(obj, 0, 0, 0, 255)
    }

    /// Returns true if the object should be removed. May modify the object in place.
    private static func shouldRemove(_ obj: FPDF_PAGEOBJECT, options: CleanOptions, report: inout CleanReport) -> Bool {
        switch FPDFPageObj_GetType(obj) {
        case FPDF_PAGEOBJ_IMAGE:
            report.images += 1
            return true

        case FPDF_PAGEOBJ_SHADING:
            report.shadings += 1
            return true

        case FPDF_PAGEOBJ_TEXT:
            makeBlack(obj)
            report.textObjects += 1
            return false

        case FPDF_PAGEOBJ_PATH:
            var fillMode: Int32 = 0
            var stroke: FPDF_BOOL = 0
            FPDFPath_GetDrawMode(obj, &fillMode, &stroke)
            if fillMode != FPDF_FILLMODE_NONE {
                if let size = size(of: obj), min(size.width, size.height) <= options.lineMax {
                    report.linesKept += 1                       // thin fill = a rule / border
                } else if stroke != 0 {
                    FPDFPath_SetDrawMode(obj, FPDF_FILLMODE_NONE, 1)
                    report.fillsToOutline += 1                  // keep the box outline only
                } else {
                    report.fillsRemoved += 1
                    return true
                }
            }
            makeBlack(obj)
            return false

        default:
            return false
        }
    }

    private static func size(of obj: FPDF_PAGEOBJECT) -> (width: Float, height: Float)? {
        var l: Float = 0, b: Float = 0, r: Float = 0, t: Float = 0
        guard FPDFPageObj_GetBounds(obj, &l, &b, &r, &t) != 0 else { return nil }
        return (r - l, t - b)
    }
}
