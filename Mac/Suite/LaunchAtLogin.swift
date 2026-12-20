import Foundation
import Observation
import ServiceManagement

/// Starting at login keeps the timed apps and meetings counted from the moment the Mac starts.
/// Off until the person turns it on in Settings › General. Uses SMAppService.mainApp;
/// there is no helper. Only the copy in /Applications registers: a build folder's copy would
/// otherwise start at every login alongside it.
@Observable
@MainActor
final class LaunchAtLogin {
    private(set) var isEnabled = false
    private(set) var needsApproval = false

    init() { refresh() }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled
        needsApproval = status == .requiresApproval
    }

    /// Running from /Applications, the only copy that may start at login.
    static var isInstalled: Bool { Bundle.main.bundlePath.hasPrefix("/Applications/") }

    func set(_ enabled: Bool) {
        guard !enabled || Self.isInstalled else {
            Diagnostics.note("launch at login: not registering \(Bundle.main.bundlePath), which isn't in /Applications")
            return refresh()
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            Diagnostics.note("launch at login \(enabled ? "register" : "unregister") failed: \(error.localizedDescription)")
        }
        refresh()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
