import CInkCore
import Foundation
import PDFKit

// Swift API around the cleaning engine (Sources/CInkCore/InkCore.cpp).
// The rules live in the engine; change and test them in prototype/inksaver.py first.

public struct CleanOptions: Sendable {
    /// Filled shapes whose short side is at most this many points are treated as lines.
    public var lineMax: Double = 2.5
    /// Leave pages with no text untouched (they're usually scans; removing the image would blank them).
    public var skipPagesWithoutText = true
    public init() {}
}

public struct CleanReport: Sendable {
    public var pages = 0
    public var images = 0
    public var shadings = 0
    public var fillsRemoved = 0
    public var linesKept = 0
    public var fillsToOutline = 0
    public var forms = 0
    public var annotationsRemoved = 0
    /// 1-based numbers of pages left untouched because they had no text.
    public var skippedPages: [Int] = []
    /// 1-based numbers of pages that have noticeably less text after cleaning (should never happen).
    public var pagesWithTextLoss: [Int] = []

    public var summary: String {
        var s = "Removed \(images) image(s), \(shadings) gradient(s), \(fillsRemoved) background fill(s)"
        if annotationsRemoved > 0 { s += ", \(annotationsRemoved) annotation(s)" }
        s += " · kept \(linesKept + fillsToOutline) line/outline shape(s)"
        if !skippedPages.isEmpty {
            s += " · page(s) \(Self.list(skippedPages)) left as-is (no text - probably scanned)"
        }
        if !pagesWithTextLoss.isEmpty {
            s += " · ⚠️ page(s) \(Self.list(pagesWithTextLoss)) lost text - check the result"
        }
        return s
    }

    private static func list(_ pages: [Int]) -> String { pages.map(String.init).joined(separator: ", ") }
}

public enum CleanError: LocalizedError {
    case failed(URL, String)

    public var errorDescription: String? {
        switch self {
        case let .failed(url, message):
            return "Couldn't clean \(url.lastPathComponent): \(message)"
        }
    }
}

public enum InkCleaner {
    public static func clean(input: URL, output: URL, options: CleanOptions = .init()) throws -> CleanReport {
        var raw = ink_report()
        var err = [CChar](repeating: 0, count: 1024)
        let opts = ink_options(line_max: options.lineMax,
                               skip_pages_without_text: options.skipPagesWithoutText ? 1 : 0)

        guard ink_clean(input.path, output.path, opts, &raw, &err, err.count) != 0 else {
            throw CleanError.failed(input, String(cString: err))
        }

        var report = CleanReport()
        report.pages = Int(raw.pages)
        report.images = Int(raw.images + raw.inline_images)
        report.shadings = Int(raw.shadings)
        report.fillsRemoved = Int(raw.fills_removed)
        report.linesKept = Int(raw.lines_kept)
        report.fillsToOutline = Int(raw.fills_to_outline)
        report.forms = Int(raw.forms)
        report.annotationsRemoved = Int(raw.annots_removed)
        let skippedCount = Int(min(raw.skipped_count, INK_MAX_SKIPPED))
        report.skippedPages = withUnsafeBytes(of: raw.skipped) { buffer in
            Array(buffer.bindMemory(to: Int32.self).prefix(skippedCount)).map(Int.init)
        }

        // Safety net: the engine never rewrites text, but verify that every page kept it.
        let before = textCounts(input), after = textCounts(output)
        if before.count == after.count {
            report.pagesWithTextLoss = before.indices
                .filter { before[$0] > 0 && Double(after[$0]) < Double(before[$0]) * 0.98 }
                .map { $0 + 1 }
        }
        return report
    }

    /// Non-whitespace character count per page, as PDFKit extracts it.
    private static func textCounts(_ url: URL) -> [Int] {
        guard let doc = PDFDocument(url: url) else { return [] }
        return (0..<doc.pageCount).map { i in
            doc.page(at: i)?.string?.reduce(0) { $1.isWhitespace ? $0 : $0 + 1 } ?? 0
        }
    }
}
