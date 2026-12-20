import Foundation

/// Version details read from the bundle, so the number shown in the menu and in
/// Settings always matches what was actually built rather than a hardcoded copy.
enum AppInfo {
    static let name = "HabitLens"

    static var version: String {
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String { return version }
        return "—"
    }

    static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
    }

    /// "v1.0.1", or "v1.0.1 (12)" when the build number has moved past the
    /// marketing version.
    static var displayVersion: String {
        version == build ? "v\(version)" : "v\(version) (\(build))"
    }

    /// The About window: the version and the last 10 releases' notes.
    @MainActor
    static func showAbout() {
        AboutWindow.shared.show()
    }
}
