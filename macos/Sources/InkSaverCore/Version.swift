/// The app's version - the one place to change it.
/// build-app.sh copies it into Info.plist (CFBundleShortVersionString), so Finder and
/// the About window match. Tag the release commit with the same number (e.g. `1.1`).
public enum AppVersion {
    public static let current = "1.1"
}
