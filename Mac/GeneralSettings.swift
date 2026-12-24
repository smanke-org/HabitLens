import SwiftUI

/// Settings › General: the app's look, where it shows itself, quitting, sync and updates.
/// The apps it measures are in Settings › Apps.
struct GeneralSettings: View {
    @Bindable var settings = AppSettings.shared
    @Bindable var hub = MenuHub.shared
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
                // Plain buttons, not a radio-group Picker: in 1.0.2 the Picker's clicks never
                // reached its binding inside this grouped Form.
                VStack(alignment: .leading, spacing: 6) {
                    Text("Keep counting")
                    ForEach(CountingMode.Mode.allCases) { option in
                        Button {
                            counting.set(option)
                        } label: {
                            Label(option.name, systemImage: counting.mode == option ? "largecircle.fill.circle" : "circle")
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(counting.mode == option ? .isSelected : [])
                    }
                }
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
                Caption("Apps with their own history (Scrivener, browsers, Cotypist…) catch up whenever HabitLens or the agent runs. Timed apps and meetings count only while one of them runs. Only one of these can be on, so nothing is counted twice.")
            }
            Section {
                Toggle("Show in Dock", isOn: $settings.showInDock)
                    .help("A Dock icon whose right-click menu opens Settings.")
                Toggle("Show in menu bar", isOn: $settings.showInMenuBar)
                    .help("A menu bar icon with Open HabitLens, Refresh, Settings and updates.")
                Toggle("Put in ToolHUD’s menu while ToolHUD is running", isOn: $hub.foldIntoToolHUD)
                    .help("ToolHUD shows this menu as a submenu of its own, and HabitLens’s icon leaves the menu bar until ToolHUD quits.")
                if !settings.showInDock {
                    Caption("The Dock icon still shows while a HabitLens window is open, because macOS only gives an app its menus at the top of the screen along with a Dock icon.")
                }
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
