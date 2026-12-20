import SwiftUI

/// Settings › General: the app's look, where it shows itself, quitting, sync and updates.
/// The apps it measures are in Settings › Apps.
struct GeneralSettings: View {
    @Bindable var settings = AppSettings.shared
    let launchAtLogin: LaunchAtLogin

    var body: some View {
        Form {
            Section {
                AppearancePicker()
                Caption(AppAppearance.footer(appName: "HabitLens"))
            }
            Section {
                Toggle("Open HabitLens at login", isOn: Binding(get: { launchAtLogin.isEnabled }, set: { launchAtLogin.set($0) }))
                    .disabled(!LaunchAtLogin.isInstalled && !launchAtLogin.isEnabled)
                    .help("Timed apps and meetings are only counted while HabitLens is open.")
                if !LaunchAtLogin.isInstalled && !launchAtLogin.isEnabled {
                    Caption("Only the copy of HabitLens in Applications can open at login.")
                }
                if launchAtLogin.needsApproval {
                    HStack {
                        Caption("Waiting for approval in Login Items.")
                        Button("Open Login Items") { launchAtLogin.openLoginItemsSettings() }.controlSize(.small)
                    }
                }
                Toggle("Ask before quitting", isOn: $settings.confirmQuit)
                    .help("Quitting HabitLens asks first, so a stray ⌘Q doesn't stop it counting timed apps and meetings.")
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
        .onAppear { launchAtLogin.refresh() }
    }
}
