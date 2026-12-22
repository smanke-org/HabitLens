import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var showingSettings = false
    @State private var showingPhone = false
    /// The chart cards, for the jump bar's Charts menu.
    @State private var charts: [ChartCard] = []
    @AppStorage("phone.last30Collapsed") private var last30Collapsed = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            ScrollViewReader { proxy in
            // Above the page, not a safe-area inset of it: as an inset the bar sometimes came up blank.
            VStack(spacing: 0) {
            jumpBar(proxy)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    filters.id("top")
                    statsRow
                    yearCard.id("year")
                    if let day = model.selected { DayCard(date: day) }
                    rhythmCard.id("rhythm")
                    appsCard.id("apps")
                    ChartsSection(snapshot: model.snapshot, deviceID: model.deviceID, onCards: { charts = $0 }).id("charts")
                    widgetsCard.id("widgets")
                    if !model.status.isEmpty && !CommandLine.arguments.contains("-shot") {
                        Text(model.status).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding()
                // Exactly the screen's width: one part that's too wide can't widen the whole page.
                .containerRelativeFrame(.horizontal, alignment: .leading)
            }
            // Room between the bar and the part it jumped to.
            .safeAreaPadding(.top, 8)
            }
            .onAppear {
                #if DEBUG
                // App Store screenshots: `-shot charts|widgets|apps|phone` opens on that part.
                if let i = CommandLine.arguments.firstIndex(of: "-shot"), i + 1 < CommandLine.arguments.count {
                    let target = CommandLine.arguments[i + 1]
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        if target == "phone" { showingPhone = true } else { proxy.scrollTo(target, anchor: .top) }
                    }
                }
                #endif
            }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("HabitLens")
            // The jump bar sits right under the title, and a large title would hide behind it.
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showingPhone = true } label: { Image(systemName: "iphone") }
                        .accessibilityLabel("Count on this iPhone")
                    Button { showingSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Time saved settings")
                }
            }
            .refreshable { await model.refresh() }
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .sheet(isPresented: $showingPhone, onDismiss: { Task { await model.refresh() } }) { PhoneSourcesView() }
        }
    }

    // MARK: Jump bar

    /// The page's contents, always in reach under the title: tap a part to go to it.
    private func jumpBar(_ proxy: ScrollViewProxy) -> some View {
        func jump(_ id: some Hashable) { withAnimation(.snappy) { proxy.scrollTo(id, anchor: .top) } }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                Button { jump("top") } label: { JumpChip(text: "", symbol: "arrow.up") }.accessibilityLabel("Top")
                Button { jump("year") } label: { JumpChip(text: "52 weeks") }
                Button { jump("rhythm") } label: { JumpChip(text: "Rhythm") }
                Button { jump("apps") } label: { JumpChip(text: "30 days") }
                Menu {
                    Button("All Charts") { jump("charts") }
                    Divider()
                    ForEach(charts) { card in
                        Button { jump(card.id) } label: { Label(chartName(card), systemImage: card.kind.symbol) }
                    }
                } label: { JumpChip(text: "Charts", isMenu: true) }
                .menuOrder(.fixed)
                Button { jump("widgets") } label: { JumpChip(text: "Widgets") }
            }
            .buttonStyle(.plain)
            .padding(.horizontal).padding(.vertical, 8)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The chart's name, with its app when it's set to one, to tell two of a kind apart.
    private func chartName(_ card: ChartCard) -> String {
        guard !card.kind.alwaysAllApps, let app = card.app.map(HabitApp.init(rawValue:)) else { return card.kind.name }
        return "\(card.kind.name): \(app.name)"
    }

    // MARK: Filters

    private var filters: some View {
        HStack {
            Menu {
                Picker("App", selection: Binding(get: { model.app }, set: { model.app = $0 })) {
                    Text("All apps").tag(HabitApp?.none)
                    ForEach(HabitApp.alphabetical) { Label($0.name, systemImage: $0.symbol).tag(HabitApp?.some($0)) }
                }
            } label: {
                FilterChip(text: model.app?.name ?? "All apps", color: model.app?.color)
            }
            Menu {
                Picker("Device", selection: Binding(get: { model.deviceID }, set: { model.deviceID = $0 })) {
                    Text("All devices").tag(String?.none)
                    ForEach(model.snapshot.macs, id: \.id) { Text($0.name).tag(String?.some($0.id)) }
                }
            } label: {
                FilterChip(text: model.snapshot.macs.first { $0.id == model.deviceID }?.name ?? "All devices", color: nil)
            }
            Spacer()
            if model.snapshot.isSample && !CommandLine.arguments.contains("-shot") {
                Text("Sample data").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Stats

    private var statsRow: some View {
        let data = model.widgetData()
        return HStack(spacing: 10) {
            StatCard(value: "\(data.streak)", caption: "day streak", symbol: "flame.fill", tint: .orange)
            StatCard(value: "\(data.days.bestStreak())", caption: "best", symbol: "trophy.fill", tint: .yellow)
            StatCard(value: data.todayValue, caption: data.app == nil ? "vs. usual" : "\(data.unit) today", symbol: "sun.max.fill", tint: data.tint)
            StatCard(value: Format.duration(data.days.secondsSaved(days: 30, factors: model.factors)),
                     caption: "saved / 30 d", symbol: "clock.fill", tint: .green)
        }
    }

    // MARK: Year

    private var yearCard: some View {
        Card(title: "Last 52 weeks", trailing: "Tap a day") {
            ScrollView(.horizontal, showsIndicators: false) {
                HeatmapGrid(days: model.days, weeks: 52, gap: 3, singleColor: model.app?.color,
                            selected: model.selected) { date in
                    withAnimation(.snappy) { model.selected = date }
                }
                .frame(width: 52 * 14 + 51 * 3, height: 7 * 14 + 6 * 3)
            }
            .defaultScrollAnchor(.trailing)
            if model.app == nil { AppLegend(apps: legendApps, font: .caption2).padding(.top, 4) }
        }
    }

    /// The apps with counts in the heat map, the ones used on the most days first.
    private var legendApps: [HabitApp] {
        model.snapshot.activeApps
            .map { ($0, model.snapshot.days(app: $0, deviceID: model.deviceID).activeDays(in: 364)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    // MARK: Rhythm

    private var rhythmCard: some View {
        let data = model.widgetData()
        let avgs = data.days.weekdayAverages()
        let cal = Calendar.current
        let best = avgs.indices.max { avgs[$0] < avgs[$1] } ?? 0
        return Card(title: "Weekly rhythm", trailing: "Last 12 weeks") {
            WeekdayStrip(averages: avgs, color: data.tint).frame(height: 80)
            Text(rhythmText(best: cal.weekdaySymbols[best], score: avgs[best], data: data))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func rhythmText(best: String, score: Double, data: WidgetData) -> String {
        guard let app = data.app, let typical = data.days.typical[app] else { return "You're busiest on \(best)s." }
        return "You're busiest on \(best)s, about \(Int((score * typical).rounded())) \(app.unit) a day."
    }

    // MARK: Apps

    private var appsCard: some View {
        let totals = model.snapshot.days(deviceID: model.deviceID).appTotals(days: 30)
        return Card(title: "Last 30 days", trailing: nil, collapsed: $last30Collapsed) {
            ForEach(HabitApp.alphabetical) { app in
                let n = totals[app] ?? 0
                HStack {
                    Image(systemName: app.symbol).foregroundStyle(app.color).frame(width: 24)
                    VStack(alignment: .leading) {
                        Text(app.name).font(.subheadline.weight(.semibold))
                        Text("\(Format.count(n)) \(app.unit)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(app.savesTime ? Format.duration(Double(n) * (model.factors[app] ?? app.defaultSecondsSaved)) : "")
                        .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
                .onTapGesture { model.app = model.app == app ? nil : app }
                if app != HabitApp.alphabetical.last { Divider() }
            }
        }
    }

    // MARK: Widget previews

    private var widgetsCard: some View {
        let data = model.widgetData()
        return Card(title: "Widgets", trailing: "Long-press the Home Screen to add") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    WidgetFrame(width: 158, height: 158) { HabitWidgetContent(data: data, size: .small) }
                    WidgetFrame(width: 338, height: 158) { HabitWidgetContent(data: data, size: .medium) }
                    WidgetFrame(width: 338, height: 354) { HabitWidgetContent(data: data, size: .large) }
                    VStack(alignment: .leading, spacing: 12) {
                        HabitWidgetContent(data: data, size: .circular).frame(width: 72, height: 72)
                        HabitWidgetContent(data: data, size: .rectangular)
                            .frame(width: 160, height: 72, alignment: .leading)
                        HabitWidgetContent(data: data, size: .inline).font(.caption)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 16).fill(.black.opacity(0.85)))
                    .environment(\.colorScheme, .dark)
                }
            }
        }
    }
}

// MARK: - Pieces

struct DayCard: View {
    @Environment(AppModel.self) private var model
    var date: Date

    var body: some View {
        let perApp = model.days.perApp(date).sorted { $0.value > $1.value }
        Card(title: date.formatted(date: .complete, time: .omitted), trailing: nil) {
            if perApp.isEmpty {
                Text("Nothing recorded.").foregroundStyle(.secondary)
            } else {
                ForEach(perApp, id: \.key) { app, n in
                    HStack {
                        Circle().fill(app.color).frame(width: 8, height: 8)
                        Text(app.name)
                        Spacer()
                        Text("\(n) \(app.unit)").monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
                Text("About \(Format.duration(perApp.filter { $0.key.savesTime }.reduce(0) { $0 + Double($1.value) * (model.factors[$1.key] ?? $1.key.defaultSecondsSaved) })) saved")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button { withAnimation { model.selected = nil } } label: { Image(systemName: "xmark.circle.fill") }
                .foregroundStyle(.secondary).padding(10).accessibilityLabel("Close")
        }
    }
}

struct Card<Content: View>: View {
    var title: String
    var trailing: String?
    /// Set for a card that folds away: its title row then opens and closes it.
    var collapsed: Binding<Bool>? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let collapsed {
                Button { withAnimation(.snappy) { collapsed.wrappedValue.toggle() } } label: {
                    HStack {
                        header
                        Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(collapsed.wrappedValue ? -90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(collapsed.wrappedValue ? "Collapsed" : "Expanded")
            } else {
                HStack { header }
            }
            if collapsed?.wrappedValue != true { content }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    @ViewBuilder
    private var header: some View {
        Text(title).font(.headline)
        Spacer()
        if let trailing { Text(trailing).font(.caption).foregroundStyle(.secondary) }
    }
}

/// One part of the page in the jump bar.
struct JumpChip: View {
    var text: String
    var symbol: String? = nil
    var isMenu = false

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.footnote.weight(.bold)) }
            if !text.isEmpty { Text(text).font(.footnote.weight(.semibold)) }
            if isMenu { Image(systemName: "chevron.down").font(.caption2.weight(.bold)) }
        }
        .foregroundStyle(Color.accentColor)
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
        .contentShape(Capsule())
    }
}

struct StatCard: View {
    var value: String
    var caption: String
    var symbol: String
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: symbol).foregroundStyle(tint).font(.footnote.weight(.bold))
            Text(value).font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(caption).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }
}

struct FilterChip: View {
    var text: String
    var color: Color?

    var body: some View {
        HStack(spacing: 5) {
            if let color { Circle().fill(color).frame(width: 8, height: 8) }
            Text(text).font(.subheadline.weight(.medium))
            Image(systemName: "chevron.down").font(.caption2.weight(.bold))
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Capsule().fill(Color(.secondarySystemGroupedBackground)))
    }
}

/// A widget-sized box with the system's padding and background, for the in-app previews.
struct WidgetFrame<Content: View>: View {
    var width: CGFloat
    var height: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
            .frame(width: width, height: height)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(.tertiarySystemFill)))
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(HabitApp.timeSavers) { app in
                        let value = model.factors[app] ?? app.defaultSecondsSaved
                        Stepper(value: Binding(get: { value }, set: { model.setFactor(max(0.1, $0), for: app) }),
                                step: value < 5 ? 0.1 : 1) {
                            HStack {
                                Label(app.name, systemImage: app.symbol)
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
                    Text("\"Time saved\" multiplies each app's counts by these. One paste, capture, scan, launch or completed word.")
                }
                Section("Data") {
                    LabeledContent("Source", value: model.snapshot.isSample ? "Sample data" : "iCloud")
                    LabeledContent("Devices", value: "\(model.snapshot.macs.count)")
                    if !model.snapshot.isSample {
                        LabeledContent("Updated", value: model.snapshot.fetched.formatted(date: .abbreviated, time: .shortened))
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
