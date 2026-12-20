import AppIntents
import WidgetKit

/// "Log to HabitLens": adds to today's count for a habit, from Shortcuts, Siri, an Action
/// button or an automation. With a personal automation like "When Instagram is opened →
/// Log to HabitLens (Instagram)", it counts how often any iPhone app is opened.
struct LogHabitIntent: AppIntent {
    static var title: LocalizedStringResource = "Log to HabitLens"
    static var description = IntentDescription(
        "Adds to today's count for a habit. Use it in an automation such as \"When an app is opened\" to count how often you open an app.")
    static var openAppWhenRun = false

    @Parameter(title: "Habit", description: "What to count, such as an app's name or \"Water\".")
    var habit: String

    @Parameter(title: "Amount", default: 1, inclusiveRange: (1, 1000))
    var amount: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) to \(\.$habit) in HabitLens")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let today = PhoneSources.log(habit, amount: amount)
        await PhoneSources.shared.refresh()
        WidgetCenter.shared.reloadAllTimelines()
        return .result(value: today, dialog: "\(habit): \(today) today")
    }
}

struct HabitLensShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogHabitIntent(),
                    phrases: ["Log to \(.applicationName)", "Log a habit in \(.applicationName)"],
                    shortTitle: "Log a Habit", systemImageName: "plus.circle")
    }
}
