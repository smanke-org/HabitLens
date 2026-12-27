import AppKit
import SwiftUI

// MARK: - Content

/// One page of Help.
struct HelpTopic: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let blocks: [HelpBlock]

    static func == (a: HelpTopic, b: HelpTopic) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@MainActor
enum HelpBlock {
    case text(String)
    case heading(String)
    /// Keys on the left, what they do on the right.
    case keys([(String, String)])
    case tip(String)

    var searchText: String {
        switch self {
        case .text(let s), .heading(let s), .tip(let s): Help.resolve(s)
        case .keys(let rows): rows.map { Help.resolve($0.0) + " " + Help.resolve($0.1) }.joined(separator: " ")
        }
    }
}

@MainActor
enum Help {
    /// HabitLens has no tokens to fill in yet; kept so pages read the same way as the other apps'.
    static func resolve(_ text: String) -> String { text }

    /// The page each Settings pane's ? button opens.
    static func topic(forSettingsTab tab: String) -> String {
        switch tab {
        case "Apps": "apps"
        default: "settings"
        }
    }

    static var topicIDs: String { topics.map(\.id).joined(separator: ", ") }

    static var topics: [HelpTopic] { [
        HelpTopic(id: "getting-started", title: "Getting Started", symbol: "sparkles", blocks: [
            .text("HabitLens shows how you use your Mac apps, day by day, as a heat map: each square is a day, and the darker it is, the more you did. It brings together PasteLens, SnagAnything, TextLens, ToolHUD, AIAutoComplete and JumpFolder, which send their own counts, and the apps HabitLens measures itself (Settings › Apps)."),
            .text("The window shows the widget in every size. Choose an app and a device at the top, or see everything added up. Refresh fetches the latest counts from iCloud; HabitLens also does that each time it opens."),
            .heading("Charts"),
            .text("Below the widgets, each chart card picks its own chart: click its title for the type (where your days go, how your mix changed, every app at a glance, this year vs last year, your week per app, streaks, what goes together, and more) and the time range, and use the menu beside it for the app. Add Chart adds a card; Remove Chart is in the title menu."),
            .text("The cards fill as many columns as the window has room for, so a full-screen window shows more at once. In a wide window they start beside the widget previews. Drag a card to move it, or use Move in its title menu. Wide (in the same menu) makes a card span two columns. The order and widths sync to your other Macs and iPhone with the charts."),
            .heading("Add the widget"),
            .text("Right-click the desktop and choose Edit Widgets…, then search for HabitLens. Each widget can show all apps or one, and all devices or one: right-click a widget and choose Edit to pick."),
            .tip("\"Sample data\" at the top means no Mac has sent counts yet. Each app that sends counts has a \"Show in HabitLens on iPhone\" switch in its own Settings."),
        ]),

        HelpTopic(id: "apps", title: "Measuring More Apps", symbol: "square.grid.2x2", blocks: [
            .text("Apps that can't send their own counts are measured by HabitLens for Mac, in Settings › Apps. It recounts them every 15 minutes while it runs, and apps with their own history catch up on missed days whenever it opens."),
            .heading("Apps with real counts"),
            .keys([
                ("Scrivener", "Words written, from each project's writing history"),
            ] + HelpText.browserAndMessagesKeys + [
                ("Cotypist", "Words it completes"),
                ("FluidVoice", "Words you dictate"),
            ]),
            .text(HelpText.chooseFolders),
        ] + HelpText.audible + [
            .heading("Apple Music"),
            .text("Turn on Apple Music to count the minutes you listen, the songs you play and the different artists you hear each day. Every 10 minutes HabitLens checks two places: your Apple Music account's recently played songs, which cover streaming on your iPhone, HomePod and Macs, and the play counts in this Mac's Music library, which cover your own files. A play found in both counts once. Apple doesn't say when a recently played song was played, so it counts on the day HabitLens sees it, and only a short list is kept, so a long time with your Mac asleep can miss some. Use Listening History has to be on in the Music settings of each device. Days before you turn it on show only each song's last play, so they're lower than what you really listened to."),
            .heading("Meetings"),
            .text("Turn on Zoom or Microsoft Teams to count minutes in meetings: the minutes the app has your microphone open, even when it isn't in front. HabitLens never listens; it only checks whether the microphone is in use."),
            .heading("Any other app"),
            .text("Add App… times any app you pick: the minutes it's the app in front while you're using the Mac. Time it spends open behind other windows doesn't count, and neither does time after 2 minutes away from the keyboard and mouse. These always show as \"min in front\" with a clock, never as work done."),
            .heading("Seconds saved per action"),
            .text("\"Time saved\" in the widget multiplies each app's counts by the seconds one action saves. Change them at the bottom of Settings › Apps."),
            .tip(HelpText.historyTip),
        ]),

        HelpTopic(id: "privacy", title: "Privacy", symbol: "lock", blocks: [
            .text("Only the number per day and each Mac's name go to your own iCloud, in encrypted fields. What you pasted, captured, typed, browsed, wrote or said never leaves the Mac."),
            .text("HabitLens reads only the files you pick in Settings › Apps, and only to count. Meeting minutes come from whether the microphone is in use, never from what it hears."),
        ]),

        HelpTopic(id: "settings", title: "Settings and Updates", symbol: "gearshape", blocks: [
            .text("Settings › General has the appearance (System, Light or Dark), opening at login, asking before quitting, and whether HabitLens shows in the Dock, the menu bar, both or neither. With neither, open HabitLens again from Applications or Spotlight to get its window back."),
            .heading("Counting"),
            .text("Timed apps and meetings count only while something is running. Under Counting, choose one: only while HabitLens is open, open HabitLens at login without a window, or a background agent that counts from login even after you quit HabitLens. The agent uses HabitLens's own permissions and settings. Only one can be on, so nothing is counted twice. Closing the window never stops counting."),
            .heading("Sync"),
            .text(HelpText.sync),
            .heading("Updates"),
            .text(HelpText.updates),
        ]),

        HelpTopic(id: "troubleshooting", title: "Troubleshooting", symbol: "wrench.and.screwdriver", blocks: [
            .heading("The widget shows sample data"),
            .text("No Mac has sent counts yet, or this Mac isn't signed in to iCloud. Check that the apps are up to date and their \"Show in HabitLens on iPhone\" switch is on, then click Refresh."),
        ] + HelpText.fullDiskAccessTrouble + [
            .heading("A measured app stopped counting"),
            .text("If its folder moved or was renamed, click Change… beside it in Settings › Apps and pick it again."),
            .heading("The widget doesn't change"),
            .text("macOS refreshes widgets on its own schedule. Open HabitLens and click Refresh to fetch the latest counts and redraw them."),
        ]),
    ] }
}

// MARK: - Window

@Observable
@MainActor
final class HelpState {
    var selection: String? = "getting-started"
    var query = ""
}

@MainActor
final class HelpWindow: NSObject, NSWindowDelegate {
    static let shared = HelpWindow()

    let state = HelpState()
    private(set) var window: NSWindow?

    /// Opens Help, on `topic` when given.
    func show(topic: String? = nil) {
        if let topic { state.query = ""; state.selection = topic }
        if window == nil {
            let hosting = NSHostingController(rootView: HelpView(state: state))
            hosting.sizingOptions = []
            let window = NSWindow(contentViewController: hosting)
            window.title = "\(AppInfo.name) Help"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            let screen = NSScreen.main?.visibleFrame.height ?? 800
            window.setContentSize(NSSize(width: 820, height: min(600, screen - 80)))
            window.contentMinSize = NSSize(width: 640, height: 400)
            window.isReleasedWhenClosed = false
            window.setFrameAutosaveName("HabitLensHelp")
            window.delegate = self
            window.center()
            self.window = window
        }
        AppPresence.willShowWindow()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct HelpView: View {
    @Bindable var state: HelpState

    private var matches: [HelpTopic] {
        let query = state.query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return Help.topics }
        return Help.topics.filter { topic in
            topic.title.lowercased().contains(query) || topic.blocks.contains { $0.searchText.lowercased().contains(query) }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(matches, selection: $state.selection) { topic in
                Label(topic.title, systemImage: topic.symbol).tag(topic.id)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
            .overlay {
                if matches.isEmpty { Text("No matches").foregroundStyle(.secondary) }
            }
        } detail: {
            if let topic = Help.topics.first(where: { $0.id == state.selection }) {
                HelpPage(topic: topic, query: state.query)
            } else {
                Text("Choose a topic").foregroundStyle(.secondary)
            }
        }
        .searchable(text: $state.query, placement: .sidebar, prompt: "Search Help")
        .onChange(of: state.query) {
            // Keep a matching topic on screen while searching.
            if let first = matches.first, !matches.contains(where: { $0.id == state.selection }) { state.selection = first.id }
        }
    }
}

struct HelpPage: View {
    let topic: HelpTopic
    let query: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Label(topic.title, systemImage: topic.symbol)
                    .font(.largeTitle.weight(.semibold))
                    .padding(.bottom, 4)
                ForEach(Array(topic.blocks.enumerated()), id: \.offset) { _, block in
                    view(for: block)
                }
            }
            .padding(28)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
    }

    @ViewBuilder
    private func view(for block: HelpBlock) -> some View {
        switch block {
        case .text(let s):
            Text(Help.resolve(s)).fixedSize(horizontal: false, vertical: true)
        case .heading(let s):
            Text(Help.resolve(s)).font(.title3.weight(.semibold)).padding(.top, 8)
        case .tip(let s):
            Label { Text(Help.resolve(s)).fixedSize(horizontal: false, vertical: true) } icon: {
                Image(systemName: "lightbulb").foregroundStyle(.yellow)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        case .keys(let rows):
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    let keys = Help.resolve(row.0), what = Help.resolve(row.1)
                    let hit = !query.isEmpty && (keys + " " + what).lowercased().contains(query.lowercased())
                    GridRow {
                        Text(keys)
                            .font(.body.monospaced().weight(.medium))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                            // The same key column width in every table on every page.
                            .frame(width: 210, alignment: .leading)
                        Text(what).fixedSize(horizontal: false, vertical: true)
                    }
                    .background(hit ? Color.yellow.opacity(0.25) : .clear)
                }
            }
        }
    }
}

/// The round "?" button macOS puts in the corner of settings panes.
struct HelpButton: NSViewRepresentable {
    let topic: String

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: "", target: context.coordinator, action: #selector(Coordinator.open))
        button.bezelStyle = .helpButton
        button.toolTip = "\(AppInfo.name) Help"
        button.setAccessibilityLabel("Help")
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) { context.coordinator.topic = topic }

    func makeCoordinator() -> Coordinator { Coordinator(topic: topic) }

    @MainActor
    final class Coordinator: NSObject {
        var topic: String
        init(topic: String) { self.topic = topic }
        @objc func open() { HelpWindow.shared.show(topic: topic) }
    }
}

/// Help text that differs between the GitHub build and the App Store build (APPSTORE), which
/// has no updater and can't count Safari, Messages or Audible.
enum HelpText {
    #if APPSTORE
    static let browserAndMessagesKeys: [(String, String)] = [("Chrome", "Pages visited, or different websites")]
    static let chooseFolders = "Click Choose… and pick the app's folder (HabitLens opens at the right one) or, for Scrivener, your projects."
    static let audible: [HelpBlock] = []
    static let fullDiskAccessTrouble: [HelpBlock] = []
    static let historyTip = "Counting starts the day you turn an app on, except for the apps with their own history (Scrivener, Chrome, Cotypist and FluidVoice), which fill in past days too."
    static let updates = "The App Store keeps HabitLens up to date. What's New… in Settings › General shows the latest changes."
    #else
    static let browserAndMessagesKeys: [(String, String)] = [
        ("Chrome, Safari", "Pages visited, or different websites"),
        ("Messages", "Messages you send"),
    ]
    static let chooseFolders = "Click Choose… and pick the app's folder (HabitLens opens at the right one) or, for Scrivener, your projects. Safari and Messages also need Full Disk Access: turn on HabitLens in System Settings › Privacy & Security › Full Disk Access."
    static let audible: [HelpBlock] = [
        .heading("Audible"),
        .text("Click Sign In… and sign in on Amazon's own page: HabitLens never sees your password. It reads the minutes you listen each day and the books you finish, with their history, every hour. Amazon doesn't publish this service for other apps, so it may stop working if Amazon changes it."),
    ]
    static let fullDiskAccessTrouble: [HelpBlock] = [
        .heading("Safari or Messages shows an error"),
        .text("macOS protects Safari's history and your messages. Turn on HabitLens in System Settings › Privacy & Security › Full Disk Access, then quit and reopen HabitLens."),
    ]
    static let historyTip = "Counting starts the day you turn an app on, except for the apps with their own history (Scrivener, the browsers, Messages, Cotypist and FluidVoice), which fill in past days too."
    static let updates = "HabitLens checks for new versions as often as you choose. It can install them automatically (only while it isn't counting and your Mac isn't in use), ask first, or never check. Check for Updates… is in the HabitLens menu."
    #endif
    static let sync = "Turn on \"Sync settings with your other Macs\" to keep the appearance, where HabitLens shows, asking before quitting, the update choices, the seconds saved per action, pages or websites for each browser, and which meeting apps count the same on every Mac signed in to your iCloud account. They travel through your iCloud account. The files each Mac reads, the apps it times and its counts stay on that Mac."
}
