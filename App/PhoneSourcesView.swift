import SwiftUI

/// "On this iPhone": the counts HabitLens takes from the phone itself, and logged habits.
struct PhoneSourcesView: View {
    @Environment(\.dismiss) private var dismiss
    private var sources: PhoneSources { PhoneSources.shared }
    @State private var logs = PhoneSources.logs()
    @State private var newHabit = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(PhoneSources.sources) { app in row(app) }
                } header: {
                    Text("On this iPhone")
                } footer: {
                    Text("Past days fill in right away, and HabitLens catches up each time you open it, so it never needs to stay open. Only the number per day goes to your iCloud: never what's in a photo, event or reminder.")
                }

                Section {
                    ForEach(logs.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) { habit in
                        HStack {
                            Label(habit, systemImage: "plus.circle").foregroundStyle(.primary)
                            Spacer()
                            Text("\(logs[habit]?[DayKey.key(.now)] ?? 0) today").monospacedDigit().foregroundStyle(.secondary)
                            Button {
                                PhoneSources.log(habit)
                                logs = PhoneSources.logs()
                                Task { await sources.refresh() }
                            } label: { Image(systemName: "plus") }
                            .buttonStyle(.bordered)
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) {
                                PhoneSources.removeLog(habit)
                                logs = PhoneSources.logs()
                            }
                        }
                    }
                    HStack {
                        TextField("New habit, such as Water", text: $newHabit)
                            .submitLabel(.done)
                            .onSubmit(add)
                        Button("Add", action: add).disabled(newHabit.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("Logged habits")
                } footer: {
                    Text("Tap + to log one, or use the \"Log to HabitLens\" action in Shortcuts. To count how often you open an app, make a personal automation: When [app] is opened → Log to HabitLens, with the app's name as the habit.")
                }
            }
            .navigationTitle("iPhone")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await sources.refresh() }
        }
    }

    private func add() {
        let name = newHabit.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        PhoneSources.log(name, amount: 1)
        newHabit = ""
        logs = PhoneSources.logs()
        Task { await sources.refresh() }
    }

    @ViewBuilder
    private func row(_ app: HabitApp) -> some View {
        let on = sources.isOn(app)
        Toggle(isOn: Binding(get: { on }, set: { new in
            if new { Task { await sources.turnOn(app) } } else { sources.turnOff(app) }
        })) {
            HStack(spacing: 12) {
                Image(systemName: app.symbol).foregroundStyle(app.color).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name)
                    Group {
                        if let error = sources.status[app]?.error {
                            Text(error).foregroundStyle(.red)
                        } else if on, app == .steps, let s = sources.status[app], s.days == 0 {
                            Text("No steps found. HabitLens may not have access: in the Health app, tap your picture › Privacy › Apps › HabitLens and turn on Steps.")
                        } else if on, let s = sources.status[app] {
                            Text("\(Format.count(s.today)) \(app.unit) today · \(s.days) days of history")
                        } else {
                            Text(hint(app))
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func hint(_ app: HabitApp) -> String {
        switch app {
        case .steps: "Steps per day, from Health. Steps stay on this iPhone: health data never goes to iCloud, so they don't show on your Mac."
        case .calendar: "Timed events per day, from all your calendars."
        case .photos: "Photos and videos you take, not screenshots."
        case .reminders: "Reminders you complete."
        default: ""
        }
    }
}
