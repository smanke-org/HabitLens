import SwiftUI

/// Settings › General: the app's look, where it shows itself, quitting, sync and updates.
/// The apps it measures are in Settings › Apps.
struct GeneralSettings: View {
    @Bindable var settings = AppSettings.shared
    let launchAtLogin: LaunchAtLogin
    private var counting: CountingMode { CountingMode.shared }

    var body: some View {
        Form {
            Section {
                AppearancePicker()
                Caption(AppAppearance.footer(appName: "HabitLens"))
            }
            Section {
                Toggle("Ask before quitting", isOn: $settings.confirmQuit)
                    .help("Quitting HabitLens asks first, so a stray ⌘Q doesn't stop it counting timed apps and meetings.")
            }
            Section {
                Picker("Keep counting", selection: Binding(get: { counting.mode }, set: { counting.set($0) })) {
                    ForEach(CountingMode.Mode.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.radioGroup)
                .disabled(!CountingMode.isInstalled && counting.mode == .whileOpen)
                Caption(counting.mode.detail)
                if counting.mode == .agent {
                    Caption(counting.agentRunning ? "The background agent is running." : "The background agent isn't running yet.")
                }
                if !CountingMode.isInstalled && counting.mode == .whileOpen {
                    Caption("Only the copy of HabitLens in Applications can count from login.")
                }
                if counting.needsApproval {
                    HStack {
                        Caption("Waiting for your approval in Login Items.")
                        Button("Open Login Items") { counting.openLoginItemsSettings() }.controlSize(.small)
                    }
                }
            } header: {
                Text("Counting")
            } footer: {
                Caption("Apps with their own history (Scrivener, browsers, Messages, Audible…) catch up whenever HabitLens or the agent runs. Timed apps and meetings count only while one of them runs. Only one of these can be on, so nothing is counted twice.")
            }
            Section {
                Toggle("Show in Dock", isOn: $settings.showInDock)
                    .help("A Dock icon whose right-click menu opens Settings.")
                Toggle("Show in menu bar", isOn: $settings.showInMenuBar)
                    .help("A menu bar icon with Open HabitLens, Refresh, Settings and updates.")
                if !settings.showInDock && !settings.showInMenuBar {
                    Caption(AppPresence.hiddenEverywhereNote(appName: "HabitLens", settingsName: "its window"))
                }
            }
            SyncUpdateSections()
        }
        .formStyle(.grouped)
        .onAppear { counting.refresh() }
    }
}
