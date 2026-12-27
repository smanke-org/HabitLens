import SwiftUI

/// Settings › Apps: the apps HabitLens measures on this Mac, and the seconds each action saves.
struct AppsSettings: View {
    @Environment(AppModel.self) private var model
    private var measured: MeasuredApps { MeasuredApps.shared }
    private var tracker: FrontTimeTracker { FrontTimeTracker.shared }
    #if !APPSTORE
    private var audible: AudibleSource { AudibleSource.shared }
    #endif
    @Bindable private var music = AppleMusicSource.shared

    var body: some View {
        Form {
            Section {
                ForEach(HabitApp.known.filter { $0.isMeasuredHere && !$0.isSitesCount && !$0.isMeeting }) { app in
                    row(app)
                }
            } header: {
                Text("Apps with real counts")
            } footer: {
                Text("These apps keep their own history, so HabitLens doesn't need to stay open: it reads them every 15 minutes while it runs and catches up on missed days whenever it opens. Only the number per day goes to your iCloud: never page addresses, messages or your writing.")
                    .foregroundStyle(.secondary)
            }
            #if !APPSTORE
            Section {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: HabitApp.audible.symbol).foregroundStyle(HabitApp.audible.color).frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(audible.signedIn ? "Audible\(audible.accountName.map { " (\($0))" } ?? "")" : "Audible")
                        Group {
                            if let error = audible.error {
                                Text(error).foregroundStyle(.red)
                            } else if audible.counting {
                                Text("Counting…")
                            } else if audible.signedIn {
                                Text("\(audible.minutesToday) min listened today · \(audible.booksFinished) books finished · \(audible.daysOfHistory) days of history")
                            } else {
                                Text("Minutes you listen each day, and books you finish.")
                            }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if audible.signedIn {
                        Button("Sign Out") { audible.signOut() }
                    } else {
                        Button("Sign In…") { audible.showSignIn() }
                    }
                }
            } header: {
                Text("Audible")
            } footer: {
                Text("You sign in on Amazon's own page; HabitLens never sees your password. It asks Audible for your listening time and finished books every hour, through the service Audible's apps use. Amazon doesn't publish that service for other apps, so it may stop working if Amazon changes it.")
                    .foregroundStyle(.secondary)
            }
            #endif
            Section {
                Toggle(isOn: Binding(get: { music.enabled }, set: { music.setEnabled($0) })) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: HabitApp.musicMinutes.symbol).foregroundStyle(HabitApp.musicMinutes.color).frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Apple Music")
                            Group {
                                if let error = music.error {
                                    Text(error).foregroundStyle(.red)
                                } else if music.counting {
                                    Text("Counting…")
                                } else if music.enabled {
                                    Text("Today: \(music.minutesToday) min · \(music.songsToday) songs · \(music.artistsToday) artists · \(music.daysOfHistory) days of history")
                                } else {
                                    Text("Minutes you listen, songs played and different artists each day.")
                                }
                            }
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            } header: {
                Text("Apple Music")
            } footer: {
                Text("Every 10 minutes HabitLens checks two places: your Apple Music account's recently played songs, which cover streaming on your iPhone, HomePod and Macs, and the play counts in this Mac's Music library, which cover your own files. A play found in both counts once. Apple doesn't say when a recently played song was played, so it counts on the day HabitLens sees it, and only a short list is kept, so a long time with your Mac asleep can miss some. Use Listening History has to be on in the Music settings of each device. Days before you turn this on show only each song's last play, so they're lower than what you really listened to.")
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(HabitApp.known.filter(\.isMeeting)) { app in
                    Toggle(isOn: Binding(get: { tracker.meetingOn(app) }, set: { tracker.setMeeting(app, on: $0) })) {
                        HStack(spacing: 10) {
                            Image(systemName: app.symbol).foregroundStyle(app.color).frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.name)
                                Text(tracker.meetingOn(app) ? "\(tracker.meetingMinutesToday(app)) min in meetings today" : "Minutes the app has your microphone open.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("Meetings")
            } footer: {
                Text("A meeting counts while the app is using your microphone, even when it isn't in front. HabitLens must be running to count meetings: choose how it keeps counting under Counting in General. Counting starts today. HabitLens never listens: it only checks whether the microphone is in use.")
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(tracker.apps) { app in
                    HStack(spacing: 10) {
                        if let icon = tracker.icon(app) {
                            Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                        } else {
                            Image(systemName: "app").frame(width: 20)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name)
                            Label("\(tracker.minutesToday(app)) min in front today", systemImage: "clock")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Remove") { tracker.remove(app) }
                    }
                }
                Button("Add App…") { tracker.choose() }
            } header: {
                Label("Any other app: time in front (not time open)", systemImage: "clock")
            } footer: {
                Text("HabitLens can't see what you do in these apps, only how long each one is the app in front while you're using the Mac. An app that's open behind other windows, or while you're away for 2 minutes or more, doesn't count. They're counted in minutes and always show as \"min in front\" with a clock, never as work done. Counting starts today; past days aren't available. These minutes only count while HabitLens or its background agent runs: see Counting in General.")
                    .foregroundStyle(.secondary)
            }
            #if !APPSTORE
            if [HabitApp.safari, .messages].contains(where: { measured.isOn($0) || measured.status[$0]?.error != nil }) {
                Section {
                    Button("Open Full Disk Access Settings…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                    }
                } footer: {
                    Text("macOS protects Safari's history and your messages. Turn on HabitLens under Full Disk Access to count them.")
                        .foregroundStyle(.secondary)
                }
            }
            #endif
            timeSaved
        }
        .formStyle(.grouped)
    }

    /// The same factors as on iPhone, for the Mac widget's "time saved".
    private var timeSaved: some View {
        Section {
            ForEach(HabitApp.timeSavers) { app in
                let value = model.factors[app] ?? app.defaultSecondsSaved
                Stepper(value: Binding(get: { value }, set: { model.setFactor(max(0.1, $0), for: app) }),
                        step: value < 5 ? 0.1 : 1) {
                    HStack(spacing: 10) {
                        Image(systemName: app.symbol).foregroundStyle(app.color).frame(width: 20)
                        Text(app.name)
                        Spacer()
                        Text("\(value, specifier: value < 5 ? "%.1f" : "%.0f") s").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
            Button("Reset to Defaults") {
                for app in HabitApp.timeSavers { model.setFactor(app.defaultSecondsSaved, for: app) }
            }
        } header: {
            Text("Seconds saved per action")
        } footer: {
            Text("\"Time saved\" in the widget multiplies each app's counts by these: one paste, capture, scan, launch, folder jump, completed or dictated word.")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func row(_ app: HabitApp) -> some View {
        let on = measured.isOn(app)
        let status = measured.status[app]
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: app.symbol).foregroundStyle(app.color).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                Group {
                    if let error = status?.error {
                        Text(error).foregroundStyle(.red)
                    } else if status?.counting == true {
                        Text("Counting…")
                    } else if on, let status {
                        Text("\(Format.count(status.today)) \(measured.publishedKey(app).unit) today · \(status.days) days of history")
                    } else if on {
                        Text(measured.locations[app]?.map(\.lastPathComponent).joined(separator: ", ") ?? "")
                    } else {
                        Text(hint(app))
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                if on, app.sitesCounterpart != nil {
                    Picker("Count", selection: Binding(get: { measured.countsSites(app) },
                                                       set: { measured.setCountsSites($0, for: app) })) {
                        Text("Pages").tag(false)
                        Text("Different websites").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .help("Pages counts every page you open. Different websites counts each site once a day, however many of its pages you open.")
                }
            }
            Spacer()
            if on {
                Button("Change…") { measured.choose(app) }
                Button("Turn Off") {
                    measured.turnOff(app)
                    Task { await model.refresh() }
                }
            } else {
                Button("Choose…") { measured.choose(app) }
            }
        }
    }

    private func hint(_ app: HabitApp) -> String {
        switch app {
        case .scrivener: "Words written per day, from your projects' writing history."
        case .chrome: "Pages visited per day, from every Chrome profile."
        case .safari: "Pages visited per day on this Mac. Needs Full Disk Access."
        case .messages: "Messages you send per day. Needs Full Disk Access."
        case .cotypist: "Words Cotypist completes per day, from its own stats."
        case .fluidVoice: "Words you dictate per day, from FluidVoice's history."
        default: ""
        }
    }
}
