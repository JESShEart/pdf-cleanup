import AppKit
import Foundation
import InkSaverCore
import PDFKit

@MainActor
final class Model: ObservableObject {
    @Published var input: URL?
    @Published var output: URL?
    @Published var report: CleanReport?
    @Published var inkBefore: Double?
    @Published var inkAfter: Double?
    @Published var errorMessage: String?
    @Published var working = false

    static func outputName(for url: URL) -> String {
        url.deletingPathExtension().lastPathComponent + "-minimal-ink.pdf"
    }

    func process(_ url: URL) {
        guard url.pathExtension.lowercased() == "pdf" else {
            errorMessage = "\(url.lastPathComponent) isn't a PDF."
            return
        }
        input = url
        output = nil; report = nil; inkBefore = nil; inkAfter = nil; errorMessage = nil
        working = true

        let accessing = url.startAccessingSecurityScopedResource()
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let out = dir.appendingPathComponent(Model.outputName(for: url))

        Task.detached(priority: .userInitiated) { [weak self] in
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let report = try InkCleaner.clean(input: url, output: out)
                let before = InkMeter.coverage(of: url)
                let after = InkMeter.coverage(of: out)
                await MainActor.run {
                    guard let self, self.input == url else { return }
                    self.output = out
                    self.report = report
                    self.inkBefore = before
                    self.inkAfter = after
                    self.working = false
                }
            } catch {
                let message = error.localizedDescription
                await MainActor.run {
                    guard let self else { return }
                    self.errorMessage = message
                    self.working = false
                }
            }
        }
    }

    func saveAs() {
        guard let output, let input else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = Model.outputName(for: input)
        panel.directoryURL = input.deletingLastPathComponent()
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: output, to: dest)
        } catch {
            errorMessage = "Couldn't save: \(error.localizedDescription)"
        }
    }

    func printCleaned() {
        guard let output, let doc = PDFDocument(url: output) else { return }
        doc.printOperation(for: NSPrintInfo.shared, scalingMode: .pageScaleNone, autoRotate: true)?.run()
    }

    func openInPreview() {
        guard let output else { return }
        NSWorkspace.shared.open(output)
    }
}
