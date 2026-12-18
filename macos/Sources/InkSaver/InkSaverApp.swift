import AppKit
import InkSaverCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Model.removeAllTempFiles()   // leftovers from a crash
        // Needed when run straight from SwiftPM/Xcode (no .app bundle) so the window comes forward.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in Updater.shared.checkInBackground() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Model.removeAllTempFiles()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct InkSaverApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(Updater.autoCheckKey) private var checkForUpdatesAutomatically = true

    var body: some Scene {
        WindowGroup("Ink Saver \(AppVersion.current)") {
            ContentView()
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Ink Saver") {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: "Ink Saver",
                        .applicationVersion: AppVersion.current,
                        .version: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "dev",
                    ])
                }
                Button("Check for Updates…") {
                    Task { await Updater.shared.check(userInitiated: true) }
                }
                Toggle("Check for Updates Automatically", isOn: $checkForUpdatesAutomatically)
            }
        }
    }
}
