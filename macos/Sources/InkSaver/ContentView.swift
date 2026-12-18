import InkSaverCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var model = Model()
    @State private var importing = false
    @State private var dropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if model.input == nil {
                dropZone
            } else {
                previews
            }
            if let message = model.errorMessage {
                Text(message)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
        }
        .frame(minWidth: 900, minHeight: 620)
        .dropDestination(for: URL.self) { urls, _ in
            guard let pdf = urls.first(where: { $0.pathExtension.lowercased() == "pdf" }) else { return false }
            model.process(pdf)
            return true
        } isTargeted: { dropTargeted = $0 }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
            if case let .success(url) = result { model.process(url) }
        }
        .onOpenURL { model.process($0) }
    }

    // MARK: - Pieces

    private var toolbar: some View {
        HStack(spacing: 12) {
            Button("Open PDF…") { importing = true }
                .keyboardShortcut("o")
            Button("Clear") { model.reset() }
                .keyboardShortcut(.delete, modifiers: .command)
                .help("Close this PDF and start over with another one (⌘⌫)")
                .disabled(model.input == nil && model.errorMessage == nil)

            if model.working {
                ProgressView().controlSize(.small)
                Text("Cleaning…").foregroundStyle(.secondary)
            } else if let before = model.inkBefore, let after = model.inkAfter {
                Text(inkSummary(before: before, after: after)).font(.headline)
            }

            Spacer()

            Button("Open in Preview") { model.openInPreview() }
                .disabled(model.output == nil)
            Button("Save As…") { model.saveAs() }
                .keyboardShortcut("s")
                .disabled(model.output == nil)
            Button("Print…") { model.printCleaned() }
                .buttonStyle(.borderedProminent)
                .disabled(model.output == nil)
        }
        .padding(10)
    }

    private var dropZone: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("Drop an invoice or statement PDF here")
                .font(.title3)
            Text("Backgrounds, logos and colors are removed. Text and table lines stay, in black.")
                .foregroundStyle(.secondary)
            Button("Choose a PDF…") { importing = true }
            Text("Version \(AppVersion.current)")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(dropTargeted ? Color.accentColor : Color.secondary.opacity(0.4))
                .padding(24)
        )
    }

    private var previews: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                pane(title: "Original", url: model.input)
                Divider()
                pane(title: "Minimal ink", url: model.output)
            }
            if let report = model.report {
                Divider()
                Text(report.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
        }
    }

    private func pane(title: String, url: URL?) -> some View {
        VStack(spacing: 0) {
            Text(title).font(.subheadline.bold()).padding(6)
            PDFPreview(url: url)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func inkSummary(before: Double, after: Double) -> String {
        let pct = { (v: Double) in String(format: "%.1f%%", v * 100) }
        guard before > 0 else { return "Ink \(pct(before)) → \(pct(after))" }
        let saved = Int(((1 - after / before) * 100).rounded())
        return "Ink \(pct(before)) → \(pct(after))  (\(saved)% less)"
    }
}

/// Read-only PDF viewer.
struct PDFPreview: NSViewRepresentable {
    let url: URL?

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = .windowBackgroundColor
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        guard view.document?.documentURL != url else { return }
        view.document = url.flatMap { PDFDocument(url: $0) }
    }
}
