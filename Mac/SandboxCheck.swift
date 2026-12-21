import CloudKit
import CoreAudio
import Foundation
import iTunesLibrary

/// `HabitLens --sandbox-check`: whether what the App Store build needs works in the sandbox.
enum SandboxCheck {
    static func run() async {
        func say(_ name: String, _ result: String) { print("\(name): \(result)") }
        say("sandboxed", ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil ? "yes" : "no")
        say("home", NSHomeDirectory())

        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size)
        say("audio process list", status == noErr ? "\(Int(size) / MemoryLayout<AudioObjectID>.size) processes" : "error \(status)")
        say("using the microphone", FrontTimeTracker.processesUsingMicrophone().joined(separator: ", ").ifEmpty("none"))

        say("agent lock", Agent.lockFile.map { "\($0.path), agent running: \(Agent.lockHeldElsewhere())" } ?? "no App Group container")

        let remote = CFMessagePortCreateRemote(nil, MenuHub.hostPortName as CFString)
        say("ToolHUD menu hub port", remote != nil ? "reachable" : "not reachable (ToolHUD not running, or blocked)")
        var shouldFree: DarwinBoolean = false
        let local = CFMessagePortCreateLocal(nil, (MenuHub.hostPortName + ".sandboxcheck") as CFString, { _, _, _, _ in nil }, nil, &shouldFree)
        say("menu hub local port", local != nil ? "created" : "refused")
        if let local { CFMessagePortInvalidate(local) }

        do {
            let account = try await CKContainer(identifier: HabitRecord.containerID).accountStatus()
            say("iCloud account", account == .available ? "available" : "status \(account.rawValue)")
            let devices = try await HabitCloud.shared.fetchAll()
            say("CloudKit records", "\(devices.count)")
            // Settings sync's transport: write a test settings record and read it back.
            let stamp = "check \(Date().timeIntervalSince1970)"
            try await HabitCloud.shared.saveSettingsRecord("settings_check", app: "settings.check", text: stamp)
            let back = try await HabitCloud.shared.fetchSettingsRecord("settings_check")
            say("settings record round trip", back?.text == stamp ? "ok" : "read back \(back?.text ?? "nothing")")
        } catch {
            say("CloudKit", "error \(error.localizedDescription)")
        }

        let music = await withCheckedContinuation { (done: CheckedContinuation<String, Never>) in
            let lock = NSLock()
            var finished = false
            func finish(_ text: String) {
                lock.lock(); defer { lock.unlock() }
                guard !finished else { return }
                finished = true
                done.resume(returning: text)
            }
            Thread.detachNewThread {
                do {
                    let library = try ITLibrary(apiVersion: "1.0")
                    finish("\(library.allMediaItems.filter { $0.mediaKind == .kindSong }.count) songs")
                } catch {
                    finish("error \(error.localizedDescription)")
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 20) { finish("no answer in 20 s (waiting for permission?)") }
        }
        say("Music library", music)
    }
}

private extension String {
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}
