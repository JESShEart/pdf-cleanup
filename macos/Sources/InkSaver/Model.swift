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

    /// Scratch folder of the current run (holds the cleaned PDF until it's saved or printed).
    private var workDir: URL?
    /// Identifies the current run, so a run that finishes after Clear or a newer drop is ignored.
    private var runID = UUID()

    /// Every scratch folder lives under this one, so the whole lot can be wiped at launch and quit.
    nonisolated static var tempRoot: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("InkSaver", isDirectory: true)
    }

    static func outputName(for url: URL) -> String {
        url.deletingPathExtension().lastPathComponent + "-minimal-ink.pdf"
    }

    func process(_ url: URL) {
        guard url.pathExtension.lowercased() == "pdf" else {
            errorMessage = "\(url.lastPathComponent) isn't a PDF."
            return
        }
        reset()
        input = url
        working = true

        let run = runID
        let accessing = url.startAccessingSecurityScopedResource()
        let dir = Model.tempRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let out = dir.appendingPathComponent(Model.outputName(for: url))
        workDir = dir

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

            guard runID == run else {             // cleared, or a newer file was dropped meanwhile
                Model.remove(dir)
                return
            }
            working = false
            switch result {
            case let .success(outcome):
                output = outcome.output
                report = outcome.report
                inkBefore = outcome.inkBefore
                inkAfter = outcome.inkAfter
            case let .failure(error):
                errorMessage = error.localizedDescription
                Model.remove(dir)
                workDir = nil
            }
        }
    }

    /// Back to the empty drop zone, ready for the next PDF. Deletes the previous cleaned copy.
    func reset() {
        runID = UUID()
        input = nil; output = nil; report = nil; inkBefore = nil; inkAfter = nil; errorMessage = nil
        working = false
        if let workDir { Model.remove(workDir) }
        workDir = nil
    }

    // MARK: - Temp files

    private nonisolated static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    /// Deletes all scratch files. Called at launch (leftovers from a crash) and at quit.
    nonisolated static func removeAllTempFiles() {
        let fm = FileManager.default
        remove(tempRoot)

        // Versions up to 1.1 put each run straight in the temp folder as <UUID>/<name>-minimal-ink.pdf
        // and never removed it. Sweep those, touching only folders that match that exact shape.
        let tmp = fm.temporaryDirectory
        guard let entries = try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) else { return }
        for dir in entries where UUID(uuidString: dir.lastPathComponent) != nil {
            guard let files = try? fm.contentsOfDirectory(atPath: dir.path),
                  files.count == 1, files[0].hasSuffix("-minimal-ink.pdf") else { continue }
            remove(dir)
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
