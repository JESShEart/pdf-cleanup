import AppKit
import Foundation
import InkSaverCore
import SwiftUI

/// Checks GitHub for a newer release and, if the user agrees, swaps in the new app and relaunches.
///
/// Releases come from .github/workflows/release.yml: each one has the app zipped as its asset.
/// The download is made with URLSession, so macOS doesn't quarantine it and the updated app
/// opens without another Gatekeeper prompt.
@MainActor
final class Updater {
    static let shared = Updater()

    static let repo = "JESShEart/pdf-cleanup"
    static let autoCheckKey = "checkForUpdatesAutomatically"
    private static let skippedKey = "skippedUpdateVersion"

    private(set) var busy = false

    /// On by default; the menu has a toggle.
    var checksAutomatically: Bool {
        UserDefaults.standard.object(forKey: Self.autoCheckKey) as? Bool ?? true
    }

    // MARK: - Checking

    /// Called at launch. Stays quiet unless there's an update the user hasn't skipped.
    func checkInBackground() {
        guard checksAutomatically, Bundle.main.bundleURL.pathExtension == "app" else { return }
        Task { await check(userInitiated: false) }
    }

    /// "Check for Updates…" in the app menu. Always says what it found.
    func check(userInitiated: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }

        let release: Release
        do {
            release = try await Self.latestRelease()
        } catch {
            if userInitiated { showError("Couldn't check for updates.", error) }
            return
        }

        let latest = release.version
        guard Self.isVersion(latest, newerThan: AppVersion.current) else {
            if userInitiated {
                let alert = NSAlert()
                alert.messageText = "You're up to date"
                alert.informativeText = "Ink Saver \(AppVersion.current) is the newest version."
                alert.runModal()
            }
            return
        }
        if !userInitiated, UserDefaults.standard.string(forKey: Self.skippedKey) == latest { return }

        offer(release)
    }

    private func offer(_ release: Release) {
        let latest = release.version
        let alert = NSAlert()
        alert.messageText = "Ink Saver \(latest) is available"
        var info = "You have version \(AppVersion.current)."

        let blocker = installBlocker()
        if let blocker { info += "\n\n" + blocker }
        alert.informativeText = info

        if blocker == nil, release.zipAsset != nil {
            alert.addButton(withTitle: "Install and Relaunch")
        } else {
            alert.addButton(withTitle: "Download")
        }
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")

        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if blocker == nil, let asset = release.zipAsset {
                Task { await install(asset, version: latest) }
            } else {
                NSWorkspace.shared.open(release.htmlURL)
            }
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(latest, forKey: Self.skippedKey)
        default:
            break
        }
    }

    /// Why the app can't replace itself, or nil if it can.
    private func installBlocker() -> String? {
        let app = Bundle.main.bundleURL
        if app.pathExtension != "app" {
            return "This copy isn't running from an app bundle, so it can't update itself."
        }
        // An app opened straight from Downloads (or a disk image) runs from a hidden read-only copy.
        if app.path.contains("/AppTranslocation/") {
            return "Move Ink Saver into your Applications folder and open it from there to update it automatically."
        }
        let fm = FileManager.default
        if !fm.isWritableFile(atPath: app.deletingLastPathComponent().path) || !fm.isWritableFile(atPath: app.path) {
            return "Ink Saver can't replace itself where it's installed, so download the new version instead."
        }
        return nil
    }

    // MARK: - Installing

    private func install(_ asset: Release.Asset, version: String) async {
        busy = true
        defer { busy = false }
        let progress = showProgress("Downloading Ink Saver \(version)…")
        defer { progress.close() }

        let current = Bundle.main.bundleURL
        let fm = FileManager.default
        var workDir: URL?
        defer { if let workDir { try? fm.removeItem(at: workDir) } }

        do {
            // A scratch folder on the same disk as the app, so the swap below is a rename.
            let dir = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: current, create: true)
            workDir = dir

            let (downloaded, response) = try await URLSession.shared.download(from: asset.downloadURL)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw UpdateError("The download failed (HTTP \(http.statusCode)).")
            }
            let zip = dir.appendingPathComponent("update.zip")
            try fm.moveItem(at: downloaded, to: zip)

            let unpacked = dir.appendingPathComponent("unpacked", isDirectory: true)
            try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path])

            guard let newApp = try fm.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: nil)
                .first(where: { $0.pathExtension == "app" })
            else { throw UpdateError("The download doesn't contain an app.") }

            // Make sure it's really Ink Saver, really newer, and not damaged in transit.
            let bundle = Bundle(url: newApp)
            guard bundle?.bundleIdentifier == Bundle.main.bundleIdentifier else {
                throw UpdateError("The download isn't Ink Saver.")
            }
            let newVersion = bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            guard Self.isVersion(newVersion, newerThan: AppVersion.current) else {
                throw UpdateError("The download is version \(newVersion), which isn't newer than this one.")
            }
            try await Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path])

            _ = try fm.replaceItemAt(current, withItemAt: newApp)
        } catch {
            progress.close()
            showError("Couldn't install the update.", error)
            return
        }

        // Quitting skips the defers above, so tidy up now.
        progress.close()
        if let dir = workDir { try? fm.removeItem(at: dir) }
        workDir = nil
        relaunch(current)
    }

    /// Opens the (now replaced) app once this process has quit, then quits.
    private func relaunch(_ app: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = [
            "-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$2\"",
            "sh", String(pid), app.path,
        ]
        try? helper.run()
        NSApp.terminate(nil)
    }

    // MARK: - GitHub

    struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let downloadURL: URL
            enum CodingKeys: String, CodingKey {
                case name
                case downloadURL = "browser_download_url"
            }
        }

        let tagName: String
        let htmlURL: URL
        let assets: [Asset]

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
            case assets
        }

        var version: String { tagName.hasPrefix("v") ? String(tagName.dropFirst()) : tagName }
        var zipAsset: Asset? { assets.first { $0.name.lowercased().hasSuffix(".zip") } }
    }

    /// The newest published release (GitHub's "latest" skips drafts and pre-releases).
    static func latestRelease() async throws -> Release {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("InkSaver/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw UpdateError("GitHub answered with HTTP \(http.statusCode).")
        }
        return try JSONDecoder().decode(Release.self, from: data)
    }

    /// Compares dotted version numbers ("1.10" > "1.9", "1.2" == "1.2.0").
    nonisolated static func isVersion(_ a: String, newerThan b: String) -> Bool {
        let parse = { (s: String) -> [Int] in
            s.split(separator: ".").map { part in Int(part.prefix(while: { c in c.isNumber })) ?? 0 }
        }
        let x = parse(a), y = parse(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    // MARK: - Helpers

    private static func run(_ tool: String, _ args: [String]) async throws {
        try await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = args
            let err = Pipe()
            p.standardError = err
            p.standardOutput = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            if p.terminationStatus != 0 {
                let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                throw UpdateError("\((tool as NSString).lastPathComponent) failed: \(msg)")
            }
        }.value
    }

    private func showProgress(_ text: String) -> NSWindow {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 90),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = "Updating Ink Saver"
        panel.contentView = NSHostingView(rootView:
            VStack(alignment: .leading, spacing: 12) {
                Text(text)
                ProgressView().progressViewStyle(.linear)
            }
            .padding(20)
            .frame(width: 340)
        )
        panel.isReleasedWhenClosed = false
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        return panel
    }

    private func showError(_ title: String, _ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = (error as? UpdateError)?.message ?? error.localizedDescription
        alert.runModal()
    }
}

struct UpdateError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}
