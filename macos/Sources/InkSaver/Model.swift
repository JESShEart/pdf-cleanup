import AppKit
import Foundation
import InkSaverCore
import PDFKit

/// Result of one cleaning run, handed from the background task back to the UI.
private struct Outcome: Sendable {
    let output: URL
    let report: CleanReport
    let inkBefore: Double?
    let inkAfter: Double?
}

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

        // This Task runs on the main actor (Model is @MainActor), so it can update state directly.
        // The heavy work happens in a detached task that touches no Model state.
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<Outcome, Error> in
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                do {
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let report = try InkCleaner.clean(input: url, output: out)
                    return .success(Outcome(output: out, report: report,
                                            inkBefore: InkMeter.coverage(of: url),
                                            inkAfter: InkMeter.coverage(of: out)))
                } catch {
                    return .failure(error)
                }
            }.value

            guard input == url else { return }   // a newer file was dropped meanwhile
            working = false
            switch result {
            case let .success(outcome):
                output = outcome.output
                report = outcome.report
                inkBefore = outcome.inkBefore
                inkAfter = outcome.inkAfter
            case let .failure(error):
                errorMessage = error.localizedDescription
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
