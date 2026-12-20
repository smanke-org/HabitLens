import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Configuration

/// Which app to show, as a string parameter with fixed options (an AppEnum's choice was
/// shown in the editor but never reached the timeline on iOS 26).
struct AppOptions: DynamicOptionsProvider {
    static let allAppsID = "all"

    func results() async throws -> ItemCollection<String> {
        // Loading the snapshot also learns the names of timed apps and logged habits.
        let snapshot = HabitStore.load()
        let counted = Set(snapshot.devices.filter { !$0.days.isEmpty }.map(\.app))
        let apps = HabitApp.alphabetical
        let withCounts = apps.filter { counted.contains($0) }
        let others = apps.filter { !counted.contains($0) }
        func item(_ app: HabitApp) -> IntentItem<String> { IntentItem<String>(app.rawValue, title: "\(app.name)", subtitle: "\(app.unit)") }
        var sections = [ItemSection(items: [IntentItem<String>(Self.allAppsID, title: "All apps")] + withCounts.map(item))]
        if !others.isEmpty { sections.append(ItemSection("Not counted yet", items: others.map(item))) }
        return ItemCollection(sections: sections)
    }

    func defaultResult() async -> String? { Self.allAppsID }
}

/// The Macs that have published counts, offered by ID with their names as titles. A plain
/// string parameter with dynamic options: no AppEntity to register, so the choice is kept.
struct MacOptions: DynamicOptionsProvider {
    static let allMacsID = "all-macs"

    func results() async throws -> ItemCollection<String> {
        ItemCollection {
            ItemSection(items: [IntentItem<String>(Self.allMacsID, title: "All devices")]
                + HabitStore.load().macs.map { IntentItem<String>($0.id, title: "\($0.name)") })
        }
    }

    func defaultResult() async -> String? { Self.allMacsID }
}

struct HabitConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Habits"
    static var description = IntentDescription("Choose which app and which device to show.")

    @Parameter(title: "App", optionsProvider: AppOptions())
    var app: String?

    @Parameter(title: "Device", optionsProvider: MacOptions())
    var mac: String?
}

// MARK: - Timeline

struct HabitEntry: TimelineEntry {
    var date: Date
    var data: WidgetData
}

struct HabitProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> HabitEntry {
        entry(app: nil, deviceID: nil, snapshot: SampleData.snapshot())
    }

    func snapshot(for configuration: HabitConfiguration, in context: Context) async -> HabitEntry {
        entry(for: configuration)
    }

    func timeline(for configuration: HabitConfiguration, in context: Context) async -> Timeline<HabitEntry> {
        // The app refreshes the snapshot and reloads timelines when new counts arrive; this
        // hourly refresh only keeps "today" and the streak right across midnight.
        let now = Date.now
        let cal = Calendar.current
        let nextHour = cal.date(byAdding: .hour, value: 1, to: now)!
        let midnight = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: now)!)
        return Timeline(entries: [entry(for: configuration)], policy: .after(min(nextHour, midnight)))
    }

    private func entry(for configuration: HabitConfiguration) -> HabitEntry {
        let id = configuration.mac
        // "all" is All apps. HabitApp takes any string (timed apps), so it must be caught
        // here: as an app it showed "App" with nothing counted (1.0.4 and before).
        let app = configuration.app.flatMap { $0 == AppOptions.allAppsID || $0.isEmpty ? nil : HabitApp(rawValue: $0) }
        return entry(app: app, deviceID: id == MacOptions.allMacsID ? nil : id, snapshot: HabitStore.load())
    }

    private func entry(app: HabitApp?, deviceID: String?, snapshot: HabitSnapshot) -> HabitEntry {
        HabitEntry(date: .now, data: WidgetData(snapshot: snapshot, app: app, deviceID: deviceID, factors: HabitStore.factors()))
    }
}

// MARK: - Widget

struct HabitWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: HabitEntry

    var body: some View {
        HabitWidgetContent(data: entry.data, size: size)
            .containerBackground(.fill.tertiary, for: .widget)
            .widgetURL(URL(string: "habitlens://today"))
    }

    private var size: HabitWidgetSize {
        switch family {
        case .systemSmall: .small
        case .systemMedium: .medium
        #if os(iOS)
        case .accessoryCircular: .circular
        case .accessoryRectangular: .rectangular
        case .accessoryInline: .inline
        #endif
        default: .large
        }
    }
}

struct HabitWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Habits", intent: HabitConfiguration.self, provider: HabitProvider()) { entry in
            HabitWidgetView(entry: entry)
        }
        .configurationDisplayName("Habit Heatmap")
        .description("How much you use PasteLens, SnagAnything, TextLens, ToolHUD and AIAutoComplete, day by day.")
        .supportedFamilies(families)
    }

    private var families: [WidgetFamily] {
        #if os(iOS)
        [.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline]
        #else
        [.systemSmall, .systemMedium, .systemLarge]
        #endif
    }
}

@main
struct HabitWidgetBundle: WidgetBundle {
    var body: some Widget { HabitWidget() }
}
