import AppKit
import Observation

/// HabitLens for Mac's own preferences (UserDefaults). The ones listed in
/// `SettingsSync.keys` follow the person to their other Macs.
@Observable
@MainActor
final class AppSettings {
    static let shared = AppSettings()

    private let defaults = AppSettings.store

    /// Where these settings and AppPresence's are kept.
    nonisolated(unsafe) static let store: UserDefaults = .standard

    enum Key {
        static let confirmQuit = "confirmQuit"
    }

    static let confirmQuitDefault = true

    /// "Ask before quitting" in General.
    var confirmQuit: Bool {
        didSet { defaults.set(confirmQuit, forKey: Key.confirmQuit) }
    }

    /// Mirrors AppPresence, so Settings can bind to it and the Dock icon follows at once.
    var showInDock: Bool {
        didSet {
            guard showInDock != oldValue else { return }
            AppPresence.showInDock = showInDock
            AppPresence.applyDock(keepInFront: NSApp.keyWindow)
        }
    }

    var showInMenuBar: Bool {
        didSet {
            guard showInMenuBar != oldValue else { return }
            AppPresence.showInMenuBar = showInMenuBar
        }
    }

    private init() {
        confirmQuit = defaults.object(forKey: Key.confirmQuit) as? Bool ?? Self.confirmQuitDefault
        showInDock = AppPresence.showInDock
        showInMenuBar = AppPresence.showInMenuBar
    }

    /// Reads everything again, after settings sync adopted another Mac's.
    func reload() {
        let quit = defaults.object(forKey: Key.confirmQuit) as? Bool ?? Self.confirmQuitDefault
        let dock = AppPresence.showInDock
        let menuBar = AppPresence.showInMenuBar
        confirmQuit = quit
        showInDock = dock
        showInMenuBar = menuBar
    }
}
