import Foundation

/// HabitLens for Mac 1.0.0 ran sandboxed, so its settings (the files picked for each measured
/// app, the timed apps and their minutes, the meeting choices and minutes) were kept in its
/// container. Now that it can update itself it isn't sandboxed, and reads the ordinary
/// preferences file instead: copy the container's settings over once, before anything reads
/// them. A key already set here wins.
enum SandboxMigration {
    private static let doneKey = "migratedFromSandbox"

    /// Returns true when it found settings to bring over (so this isn't a new install).
    @discardableResult
    static func run() -> Bool {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey), let id = Bundle.main.bundleIdentifier else { return false }
        defer { defaults.set(true, forKey: doneKey) }
        let old = MeasuredApps.realHome
            .appending(path: "Library/Containers/\(id)/Data/Library/Preferences/\(id).plist")
        // Unreadable or missing (a new install, or macOS refused): nothing to bring over.
        guard let settings = NSDictionary(contentsOf: old) as? [String: Any], !settings.isEmpty else { return false }
        let current = defaults.persistentDomain(forName: id) ?? [:]
        var copied = 0
        for (key, value) in settings where current[key] == nil && !key.hasPrefix("NS") {
            defaults.set(value, forKey: key)
            copied += 1
        }
        Diagnostics.note("sandbox migration: copied \(copied) settings from the old container")
        return copied > 0
    }
}
