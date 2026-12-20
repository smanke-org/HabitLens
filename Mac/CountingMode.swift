import AppKit
import Darwin
import Observation
import ServiceManagement

/// How HabitLens keeps counting the timed apps and meetings, which only count while
/// something is running. Only one way can be on: two would count the same minutes twice.
///
/// - `whileOpen`: only while the person has HabitLens open.
/// - `openAtLogin`: HabitLens opens at login with no window (SMAppService.mainApp).
/// - `agent`: a background agent counts from login, with HabitLens closed. It's this same
///   app started by launchd with `--agent` (Mac/Agent.swift, the plist in
///   Contents/Library/LaunchAgents), so it has HabitLens's own permissions, Keychain and
///   settings: nothing to approve twice.
///
/// The system's login item records are the truth: the choice is read back from them.
@Observable
@MainActor
final class CountingMode {
    enum Mode: String, CaseIterable, Identifiable {
        case whileOpen, openAtLogin, agent
        var id: String { rawValue }

        var name: String {
            switch self {
            case .whileOpen: "Only while HabitLens is open"
            case .openAtLogin: "Open HabitLens at login, hidden"
            case .agent: "Background agent"
            }
        }

        var detail: String {
            switch self {
            case .whileOpen: "Timed apps and meetings count only while HabitLens is open. Apps with their own history still catch up when it opens."
            case .openAtLogin: "HabitLens opens at login without a window and keeps counting. Quitting it stops the counting until the next login."
            case .agent: "A small background agent counts from login, even after you quit HabitLens. It uses HabitLens's own permissions and settings, and stops when you pick another option."
            }
        }
    }

    static let agentPlist = "com.smanke.HabitLensMac.agent.plist"
    static let shared = CountingMode()

    private(set) var mode: Mode = .whileOpen
    private(set) var needsApproval = false
    private(set) var agentRunning = false
    private var agentService: SMAppService { SMAppService.agent(plistName: Self.agentPlist) }

    private init() { refresh() }

    func refresh() {
        let agent = agentService.status
        let main = SMAppService.mainApp.status
        if agent == .enabled || agent == .requiresApproval {
            mode = .agent
            needsApproval = agent == .requiresApproval
        } else if main == .enabled || main == .requiresApproval {
            mode = .openAtLogin
            needsApproval = main == .requiresApproval
        } else {
            mode = .whileOpen
            needsApproval = false
        }
        agentRunning = Self.agentProcessRunning()
    }

    /// Running from /Applications, the only copy that may start at login or run an agent.
    static var isInstalled: Bool { Bundle.main.bundlePath.hasPrefix("/Applications/") }

    func set(_ new: Mode) {
        Diagnostics.note("counting mode: \(mode.rawValue) → \(new.rawValue)")
        guard new == .whileOpen || Self.isInstalled else {
            Diagnostics.note("counting mode: not registering \(Bundle.main.bundlePath), which isn't in /Applications")
            return refresh()
        }
        // Turn the other one off first, so the two never run at once.
        // Only unregister what is on: macOS 27 reports a never-registered item as .notFound,
        // and unregistering that throws "Operation not permitted" (1.0.2 stopped there).
        if new != .agent, Self.isOn(agentService.status) {
            do { try agentService.unregister() } catch { Diagnostics.note("agent unregister failed: \(error.localizedDescription)") }
        }
        if new != .openAtLogin, Self.isOn(SMAppService.mainApp.status) {
            do { try SMAppService.mainApp.unregister() } catch { Diagnostics.note("login item unregister failed: \(error.localizedDescription)") }
        }
        do {
            if new == .agent { try agentService.register() }
            if new == .openAtLogin { try SMAppService.mainApp.register() }
        } catch {
            Diagnostics.note("counting mode \(new.rawValue) failed: \(error.localizedDescription)")
        }
        refresh()
        Diagnostics.note("counting mode now \(mode.rawValue) (agent \(agentService.status.rawValue), login item \(SMAppService.mainApp.status.rawValue))")
        // The agent takes a moment to start; check again so the window stops counting.
        Task {
            try? await Task.sleep(for: .seconds(3))
            refresh()
        }
    }

    private static func isOn(_ status: SMAppService.Status) -> Bool {
        status == .enabled || status == .requiresApproval
    }

    func openLoginItemsSettings() { SMAppService.openSystemSettingsLoginItems() }

    /// Whether this process should count timed apps and meetings: the agent always does; the
    /// window app does unless the agent is on and running.
    var countsHere: Bool {
        if Agent.isAgent { return true }
        return !(mode == .agent && agentRunning)
    }

    /// Another HabitLens process started with --agent. The agent has no NSApplication, so
    /// it isn't in NSRunningApplication's list: look through the processes instead.
    static func agentProcessRunning() -> Bool {
        let me = ProcessInfo.processInfo.processIdentifier
        guard let exe = Bundle.main.executableURL?.resolvingSymlinksInPath().path else { return false }
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return false }
        var pids = [pid_t](repeating: 0, count: Int(count) + 32)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var path = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(Int(max(n, 0))) where pid > 0 && pid != me {
            guard proc_pidpath(pid, &path, UInt32(path.count)) > 0,
                  String(cString: path) == exe, Agent.isAgentProcess(pid) else { continue }
            return true
        }
        return false
    }
}
