import AppKit
import Foundation

/// Keeps HabitLens's settings the same on every Mac on one iCloud account, through one
/// CloudKit record ("settings_mac" in the Habits zone, the settings as a property list in its
/// encrypted appName field). Whole-document, last writer wins. Until 1.1.1 they travelled in
/// `iCloud Drive/HabitLens/Settings.plist`, which the sandboxed App Store build can't reach;
/// the GitHub build imports that file once if CloudKit has nothing yet.
///
/// Only the settings listed in `keys` (this app's defaults) and `groupKeys` (the App Group's,
/// which the widget reads too) travel; everything else describes this Mac (the files picked
/// for each measured app as bookmarks, the timed apps and their minutes, meeting minutes, the
/// Settings window's size, when it last checked for updates) and must never be replaced by
/// another Mac's.
@MainActor
final class SettingsSync: ObservableObject {
    static let shared = SettingsSync()

    @Published var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            defaults.set(isEnabled, forKey: Keys.enabled)
            if isEnabled {
                // Turning sync on adopts what other Macs share; this Mac's settings are
                // uploaded only if nothing is there yet.
                localModified = nil
                start()
            } else {
                stop()
            }
        }
    }
    @Published private(set) var lastSynced: Date?
    @Published private(set) var lastSource: String?
    @Published private(set) var lastError: String?

    /// Reloads the app's own in-memory settings after another Mac's were adopted.
    var onApply: (() -> Void)?

    /// The settings that follow the user between Macs.
    static let keys: [String] = [
        "showInDock",
        "showInMenuBar",
        MenuHub.foldKey,
        AppAppearance.key,
        "confirmQuit",
    ] + updateKeys + MeasuredApps.syncedKeys + FrontTimeTracker.syncedKeys

    /// The update choices, which the App Store build doesn't have: it neither sends them nor
    /// changes them, so a GitHub Mac keeps its own.
    #if APPSTORE
    static let updateKeys: [String] = []
    #else
    static let updateKeys: [String] = [UpdatePolicy.key, UpdateInterval.valueKey, UpdateInterval.unitKey]
    #endif

    static let recordName = "settings_mac"
    static let cloudApp = "settings.mac"

    /// Settings kept in the App Group, where the widget reads them: the seconds saved per action.
    static let groupKeys: [String] = HabitApp.timeSavers.map { HabitStore.factorKey($0) }

    /// What each setting is when this Mac has never changed it, for settings without a
    /// registered default. Uploading these too means a Mac adopting the file never mistakes
    /// "at its default" for "missing".
    private static let fallbacks: [String: Any] = {
        var values: [String: Any] = [
            "showInDock": AppPresence.dockDefault, "showInMenuBar": AppPresence.menuBarDefault, MenuHub.foldKey: true,
            AppAppearance.key: AppAppearance.system.rawValue, "confirmQuit": AppSettings.confirmQuitDefault,
        ]
        for key in MeasuredApps.syncedKeys + FrontTimeTracker.syncedKeys { values[key] = false }
        for app in HabitApp.timeSavers { values[HabitStore.factorKey(app)] = app.defaultSecondsSaved }
        return values
    }()

    private var localModified: Date? {
        get { defaults.object(forKey: Keys.localModified) as? Date }
        set { defaults.set(newValue, forKey: Keys.localModified) }
    }

    private let defaults = UserDefaults.standard
    private var applying = false
    private var started = false
    private var writeTask: Task<Void, Never>?
    private var timer: Timer?
    private var pulling = false
    /// The settings as last written or adopted, to tell a real change from the many writes
    /// the app makes to the same defaults domain for its own data.
    private var lastSnapshot: NSDictionary = [:]
    private var defaultsObserver: NSObjectProtocol?

    private enum Keys {
        static let enabled = "settingsSync.enabled"
        static let localModified = "settingsSync.localModified"
    }

    /// Where settings travelled before CloudKit; read once to import them.
    nonisolated static var legacyFile: URL {
        let folder: URL
        if let override = ProcessInfo.processInfo.environment["HABITLENS_SETTINGS_SYNC_FOLDER"], !override.isEmpty {
            folder = URL(fileURLWithPath: override)
        } else {
            folder = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/HabitLens")
        }
        return folder.appendingPathComponent("Settings.plist")
    }

    private init() {
        isEnabled = UserDefaults.standard.bool(forKey: Keys.enabled)
    }

    /// True on a brand-new install: nothing has been stored for this app yet. Call it first
    /// thing at launch, before anything saves a setting.
    nonisolated static func domainIsEmpty() -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        return UserDefaults.standard.persistentDomain(forName: id)?.isEmpty ?? true
    }

    // MARK: - Lifecycle

    /// On a brand-new install, settings already in iCloud mean this user has HabitLens on
    /// another Mac: turn sync on and start from those settings, rather than the defaults.
    func adoptOnNewInstall() {
        guard !isEnabled, HabitCloud.isEnabled else { return }
        Task {
            let found = (try? await HabitCloud.shared.fetchSettingsRecord(Self.recordName)) != nil
                || Self.legacyFileExists
            guard found, !isEnabled else { return }
            NSLog("HabitLens: new install found settings in iCloud; turning settings sync on")
            isEnabled = true
        }
    }

    private nonisolated static var legacyFileExists: Bool {
        #if APPSTORE
        return false
        #else
        return FileManager.default.fileExists(atPath: legacyFile.path)
        #endif
    }

    func start() {
        guard isEnabled, !started, HabitCloud.isEnabled else { return }
        started = true
        lastError = nil
        lastSnapshot = snapshot()
        pull()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor in SettingsSync.shared.pull() }
        }
        // Settings are saved from many places (Settings, the menu, view models), so watch
        // the defaults domain and compare the listed settings, rather than hooking each setter.
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in SettingsSync.shared.defaultsChanged() }
        }
    }

    private func stop() {
        started = false
        timer?.invalidate()
        timer = nil
        writeTask?.cancel()
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        defaultsObserver = nil
        lastError = nil
    }

    func syncNow() {
        guard isEnabled else { return }
        if !started { start() } else { pull() }
    }

    private func defaultsChanged() {
        guard started, !applying else { return }
        let current = snapshot()
        guard current != lastSnapshot else { return }
        lastSnapshot = current
        localModified = Self.now
        writeTask?.cancel()
        // Debounced, so a burst of changes writes once.
        writeTask = Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            await write()
        }
    }

    // MARK: - Reading and writing

    /// Every listed setting's current value, defaults included.
    private func snapshot() -> NSDictionary {
        var settings: [String: Any] = [:]
        for key in Self.keys {
            if let value = defaults.object(forKey: key) ?? Self.fallbacks[key] { settings[key] = value }
        }
        let group = HabitStore.defaults
        for key in Self.groupKeys {
            // A factor of 0 or less means "the default" (HabitStore.factors).
            if let value = group.object(forKey: key), (value as? Double ?? 0) > 0 {
                settings[key] = value
            } else if let value = Self.fallbacks[key] {
                settings[key] = value
            }
        }
        #if !APPSTORE
        settings[UpdatePolicy.key] = UpdatePolicy.current.rawValue
        settings[UpdateInterval.valueKey] = UpdateInterval.current.value
        settings[UpdateInterval.unitKey] = UpdateInterval.current.unit.rawValue
        #endif
        return settings as NSDictionary
    }

    private struct Document {
        var updatedAt: Date
        var updatedBy: String
        var settings: [String: Any]
    }

    private func pull() {
        guard started, !pulling else { return }
        pulling = true
        Task {
            defer { pulling = false }
            let remote: Document?
            do {
                remote = try await readRemote()
            } catch {
                lastError = "Settings couldn't be read from iCloud: \(error.localizedDescription)"
                return
            }
            guard let remote else {
                // Nothing in iCloud yet: this Mac's settings become the shared copy.
                await write()
                return
            }
            if let local = localModified, local > remote.updatedAt {
                await write()
            } else if localModified == nil || remote.updatedAt > localModified! {
                apply(remote)
            } else {
                noteSynced(remote)
            }
        }
    }

    private func readRemote() async throws -> Document? {
        if let record = try await HabitCloud.shared.fetchSettingsRecord(Self.recordName) {
            return Self.decode(Data(record.text.utf8))
        }
        #if !APPSTORE
        // Before 1.1.1 settings travelled in iCloud Drive: import that file once.
        if let data = try? Data(contentsOf: Self.legacyFile), let document = Self.decode(data) {
            NSLog("HabitLens: importing settings from iCloud Drive into CloudKit")
            return document
        }
        #endif
        return nil
    }

    private static func decode(_ data: Data) -> Document? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let updatedAt = plist["updatedAt"] as? Date,
              let settings = plist["settings"] as? [String: Any] else { return nil }
        return Document(updatedAt: updatedAt, updatedBy: plist["updatedBy"] as? String ?? "another Mac", settings: settings)
    }

    private func write() async {
        guard isEnabled, HabitCloud.isEnabled else { return }
        let updatedAt = localModified ?? Self.now
        let settings = snapshot()
        let name = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        let plist: [String: Any] = ["version": 1, "updatedAt": updatedAt, "updatedBy": name, "settings": settings]
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try await HabitCloud.shared.saveSettingsRecord(Self.recordName, app: Self.cloudApp, text: String(decoding: data, as: UTF8.self))
            if localModified == nil { localModified = updatedAt }
            lastSnapshot = settings
            noteSynced(Document(updatedAt: updatedAt, updatedBy: name, settings: [:]))
        } catch {
            lastError = "Settings couldn't be saved to iCloud: \(error.localizedDescription)"
        }
    }

    private func apply(_ remote: Document) {
        applying = true
        defer { applying = false }
        // Only what the file holds: a setting missing from it keeps this Mac's value.
        for key in Self.keys {
            if let value = remote.settings[key] { defaults.set(value, forKey: key) }
        }
        let group = HabitStore.defaults
        for key in Self.groupKeys {
            if let value = remote.settings[key] { group.set(value, forKey: key) }
        }
        lastSnapshot = snapshot()
        localModified = remote.updatedAt

        // Tell everything that reads these settings to look again.
        NotificationCenter.default.post(name: AppPresence.menuBarDidChange, object: nil)
        AppPresence.applyDock()
        AutoUpdater.shared.reloadPolicy()
        onApply?()
        noteSynced(remote)
        NSLog("HabitLens: adopted settings from \(remote.updatedBy) (\(remote.updatedAt))")
    }

    private func noteSynced(_ document: Document) {
        lastSynced = Date()
        lastSource = document.updatedBy
        lastError = nil
    }

    /// Whole seconds, so a date read back from the file compares equal to the one written.
    private static var now: Date {
        Date(timeIntervalSinceReferenceDate: Date().timeIntervalSinceReferenceDate.rounded(.down))
    }
}
