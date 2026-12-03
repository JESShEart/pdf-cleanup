import CoreGraphics
import Foundation

/// Rough ink estimate: renders each page and averages how dark it is (0 = blank, 1 = solid black).
/// Same measure as prototype/compare.py.
public enum InkMeter {
    public static func coverage(of url: URL, scale: CGFloat = 1) -> Double? {
        guard let doc = CGPDFDocument(url as CFURL), doc.numberOfPages > 0 else { return nil }
        var total = 0.0
        var counted = 0
        for n in 1...doc.numberOfPages {
            guard let page = doc.page(at: n) else { continue }
            let box = page.getBoxRect(.mediaBox)
            let w = max(1, Int(box.width * scale)), h = max(1, Int(box.height * scale))
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -box.minX, y: -box.minY)
            ctx.drawPDFPage(page)
            guard let data = ctx.data else { continue }
            let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
            var dark = 0
            for i in stride(from: 0, to: w * h * 4, by: 4) {
                dark += 765 - Int(px[i]) - Int(px[i + 1]) - Int(px[i + 2])
            }
            total += Double(dark) / Double(765 * w * h)
            counted += 1
        }
        return counted > 0 ? total / Double(counted) : nil
    }
}
