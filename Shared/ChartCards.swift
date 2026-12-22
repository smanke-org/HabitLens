import Charts
import SwiftUI

/// The kinds of chart a card can show. Every card picks its own, and its own data.
enum ChartKind: String, Codable, CaseIterable, Identifiable {
    case stackedWeeks, mix, glance, yearOverYear, weekdays, streaks, compare, line, heatmap, rhythm

    var id: String { rawValue }

    var name: String {
        switch self {
        case .stackedWeeks: "Where your days go"
        case .mix: "How your mix changed"
        case .glance: "Every app at a glance"
        case .yearOverYear: "This year vs last year"
        case .weekdays: "Your week, per app"
        case .streaks: "Streaks"
        case .compare: "What goes together"
        case .line: "Trend"
        case .heatmap: "Heat map"
        case .rhythm: "Weekly rhythm"
        }
    }

    var symbol: String {
        switch self {
        case .stackedWeeks: "chart.bar.xaxis"
        case .mix: "chart.bar.fill"
        case .glance: "list.bullet.rectangle"
        case .yearOverYear: "chart.line.uptrend.xyaxis"
        case .weekdays: "tablecells"
        case .streaks: "chart.bar.doc.horizontal"
        case .compare: "chart.dots.scatter"
        case .line: "chart.xyaxis.line"
        case .heatmap: "square.grid.3x3.fill"
        case .rhythm: "calendar.day.timeline.left"
        }
    }

    /// Whether the chart shows several apps at once (and so offers "All apps").
    var allowsAllApps: Bool { self != .compare && self != .yearOverYear }

    /// Charts that always show every app (no app menu).
    var alwaysAllApps: Bool { self == .mix || self == .glance || self == .weekdays }
}

/// One chart on the Charts page: its kind, which app (nil = all apps), a second app for
/// "What goes together", and how far back it looks.
struct ChartCard: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: ChartKind
    var app: String?
    var other: String?
    var days: Int = 182
    /// Spans two columns when the Charts page has room for two or more.
    var wide = false

    init(id: UUID = UUID(), kind: ChartKind, app: String? = nil, other: String? = nil, days: Int = 182, wide: Bool = false) {
        self.id = id; self.kind = kind; self.app = app; self.other = other; self.days = days; self.wide = wide
    }

    // Cards saved before `wide` existed (and by older versions on other devices) have no such key.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(ChartKind.self, forKey: .kind)
        app = try c.decodeIfPresent(String.self, forKey: .app)
        other = try c.decodeIfPresent(String.self, forKey: .other)
        days = try c.decodeIfPresent(Int.self, forKey: .days) ?? 182
        wide = try c.decodeIfPresent(Bool.self, forKey: .wide) ?? false
    }

    static let ranges: [(days: Int, name: String)] = [(30, "30 days"), (91, "3 months"), (182, "6 months"), (365, "1 year")]
}

/// The cards, kept in the App Group and synced through iCloud, so every Mac and iPhone shows
/// the same charts set the same way. The newest change wins.
enum ChartCardStore {
    static let key = "charts.cards"
    static let updatedKey = "charts.cards.updated"
    static let cloudApp = "settings.charts"
    /// Posted on the main queue when cards arrive from another device.
    static let changedRemotely = Notification.Name("HabitLens.chartCardsChangedRemotely")

    static func load() -> [ChartCard] {
        // HL_DEFAULT_CHARTS=1: the default cards, for screenshots, whatever this Mac has saved.
        if ProcessInfo.processInfo.environment["HL_DEFAULT_CHARTS"] == nil,
           let data = HabitStore.defaults.data(forKey: key), let cards = try? JSONDecoder().decode([ChartCard].self, from: data) {
            return cards
        }
        // HL_DEFAULT_CHARTS=wide: the same, with the first card wide (for screenshots).
        let wideFirst = ProcessInfo.processInfo.environment["HL_DEFAULT_CHARTS"] == "wide"
        return [ChartCard(kind: .stackedWeeks, wide: wideFirst), ChartCard(kind: .glance, days: 91), ChartCard(kind: .mix, days: 365),
                ChartCard(kind: .yearOverYear, app: HabitApp.scrivener.rawValue, days: 365), ChartCard(kind: .weekdays, days: 91),
                ChartCard(kind: .streaks, days: 91),
                ChartCard(kind: .compare, app: HabitApp.steps.rawValue, other: HabitApp.scrivener.rawValue, days: 182)]
    }

    static func save(_ cards: [ChartCard]) {
        if saveLocal(cards) { push() }
    }

    /// Keeps the cards on this device; true when they changed.
    @discardableResult
    static func saveLocal(_ cards: [ChartCard]) -> Bool {
        guard let data = try? JSONEncoder().encode(cards), data != HabitStore.defaults.data(forKey: key) else { return false }
        HabitStore.defaults.set(data, forKey: key)
        HabitStore.defaults.set(Date.now, forKey: updatedKey)
        return true
    }

    /// Sends this device's cards to iCloud for the other devices.
    static func push() {
        #if !WIDGET_EXTENSION
        if HabitCloud.isEnabled, let data = HabitStore.defaults.data(forKey: key) {
            Task { await HabitCloud.shared.saveChartCards(data) }
        }
        #endif
    }

    /// Cards from iCloud: taken when they're newer than this device's last change.
    static func applyFromCloud(_ data: Data, updated: Date) {
        let local = HabitStore.defaults.object(forKey: updatedKey) as? Date ?? .distantPast
        guard updated > local.addingTimeInterval(1), data != HabitStore.defaults.data(forKey: key),
              (try? JSONDecoder().decode([ChartCard].self, from: data)) != nil else { return }
        HabitStore.defaults.set(data, forKey: key)
        HabitStore.defaults.set(updated, forKey: updatedKey)
        DispatchQueue.main.async { NotificationCenter.default.post(name: changedRemotely, object: nil) }
    }
}

/// The Charts page: cards packed into as many columns as fit (each card drops into the shortest
/// column), in the user's order. Drag a card to move it; the order syncs like the cards do.
///
/// `lead` (the Mac's widget previews) sits at the top left. When the page has columns to spare
/// beside it, the Charts heading and the first cards go there; otherwise they start below it.
struct ChartsSection<Lead: View>: View {
    var snapshot: HabitSnapshot
    var deviceID: String?
    /// The width `lead` needs.
    var leadWidth: CGFloat = 0
    /// Told the cards at first and on every change (the iPhone's jump bar lists them).
    var onCards: ([ChartCard]) -> Void = { _ in }
    @ViewBuilder var lead: Lead
    /// The narrowest a column may get before the page uses one column fewer.
    var minColumnWidth: CGFloat = 340
    private let spacing: CGFloat = 12
    private let maxColumns = 6
    @State private var cards = ChartCardStore.load()
    @State private var width: CGFloat = 0
    @State private var dragging: UUID?
    @State private var pendingSave: Task<Void, Never>?

    private var columns: Int {
        guard width > 0 else { return 1 }
        return min(maxColumns, max(1, Int((width + spacing) / (minColumnWidth + spacing))))
    }

    var body: some View {
        MasonryLayout(columns: columns, spacing: spacing, leadWidth: leadWidth) {
            lead.layoutValue(key: MasonryRole.self, value: .lead)
            HStack {
                Text("Charts").font(.title3.weight(.semibold))
                Spacer()
                Menu {
                    ForEach(ChartKind.allCases) { kind in
                        Button { add(kind) } label: { Label(kind.name, systemImage: kind.symbol) }
                    }
                } label: {
                    Label("Add Chart", systemImage: "plus")
                }
                .fixedSize()
            }
            .layoutValue(key: MasonryRole.self, value: .header)
            ForEach($cards) { $card in
                let index = cards.firstIndex { $0.id == card.id } ?? 0
                ChartCardView(card: $card, snapshot: snapshot, deviceID: deviceID, columns: columns,
                              position: (index, cards.count), onMove: { move(card.id, to: $0) }) {
                    withAnimation(.snappy) { cards.removeAll { $0.id == card.id } }
                }
                .id(card.id)
                .layoutValue(key: MasonryRole.self, value: card.wide ? .wideCard : .card)
                .opacity(dragging == card.id ? 0.4 : 1)
                .onDrag {
                    dragging = card.id
                    return NSItemProvider(object: card.id.uuidString as NSString)
                }
                .onDrop(of: [.text], delegate: CardDropDelegate(target: card.id, dragging: $dragging) { move($0, to: index) })
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // A drop on the gaps between cards (or a drag that ends anywhere in the page) still ends the drag.
        .onDrop(of: [.text], isTargeted: nil) { _ in dragging = nil; return true }
        .onChange(of: cards, initial: true) { _, new in onCards(new) }
        .onChange(of: cards) { _, new in
            // Saved here at once; sent to iCloud once a drag or a run of changes settles.
            guard ChartCardStore.saveLocal(new) else { return }
            pendingSave?.cancel()
            pendingSave = Task {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                ChartCardStore.push()
                pendingSave = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ChartCardStore.changedRemotely)) { _ in
            guard dragging == nil else { return }
            let fresh = ChartCardStore.load()
            if fresh != cards { withAnimation(.snappy) { cards = fresh } }
        }
        .onDisappear {
            if pendingSave != nil { pendingSave?.cancel(); pendingSave = nil; ChartCardStore.push() }
        }
    }

    /// Moves a card to `index` in the order (its index after the move).
    private func move(_ id: UUID, to index: Int) {
        guard let from = cards.firstIndex(where: { $0.id == id }) else { return }
        let to = max(0, min(index, cards.count - 1))
        guard from != to else { return }
        withAnimation(.snappy) {
            let card = cards.remove(at: from)
            cards.insert(card, at: to)
        }
    }

    private func add(_ kind: ChartKind) {
        let apps = snapshot.activeApps
        var card = ChartCard(kind: kind)
        if kind == .compare {
            card.app = apps.first?.rawValue
            card.other = apps.dropFirst().first?.rawValue
        }
        cards.append(card)
    }
}

extension ChartsSection where Lead == EmptyView {
    init(snapshot: HabitSnapshot, deviceID: String?, onCards: @escaping ([ChartCard]) -> Void = { _ in }) {
        self.init(snapshot: snapshot, deviceID: deviceID, leadWidth: 0, onCards: onCards) { EmptyView() }
    }
}

/// What a view is in `MasonryLayout`. A wide card spans two columns.
enum MasonryRole: LayoutValueKey {
    case lead, header, card, wideCard
    static let defaultValue = MasonryRole.card
}

/// Cards in `columns` equal columns, in order, each going where it sits highest: the shortest
/// column, or for a wide card the pair of neighboring columns whose taller one is shortest.
/// A lead view comes first, over as many columns as it needs; the header and cards then use the
/// columns left beside it, or start below it when there are none.
struct MasonryLayout: Layout {
    var columns: Int
    var spacing: CGFloat
    var leadWidth: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 720
        let frames = place(subviews, width: width)
        return CGSize(width: width, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, place(subviews, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func place(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        let n = max(1, columns)
        let column = max(0, (width - spacing * CGFloat(n - 1)) / CGFloat(n))
        var heights = Array(repeating: CGFloat(0), count: n)
        func spanWidth(of span: Int) -> CGFloat { column * CGFloat(span) + spacing * CGFloat(span - 1) }
        func height(_ subview: LayoutSubview, _ width: CGFloat) -> CGFloat {
            subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        var leadSpan = 0
        var frames: [CGRect] = []
        for subview in subviews {
            let role: MasonryRole = subview[MasonryRole.self]
            var start = 0, span = 1
            switch role {
            case .lead:
                leadSpan = (1...n).first { spanWidth(of: $0) >= leadWidth } ?? n
                span = leadSpan
            case .header:
                start = leadSpan < n ? leadSpan : 0
                span = n - start
            case .card, .wideCard:
                span = role == .wideCard && n > 1 ? 2 : 1
                var bestTop = CGFloat.infinity
                for candidate in 0...(n - span) {
                    let top: CGFloat = heights[candidate..<(candidate + span)].max() ?? 0
                    if top < bestTop - 0.5 { start = candidate; bestTop = top }
                }
            }
            let top: CGFloat = heights[start..<(start + span)].max() ?? 0
            let w = spanWidth(of: span)
            let h = height(subview, w)
            for i in start..<(start + span) { heights[i] = top + h + spacing }
            frames.append(CGRect(x: CGFloat(start) * (column + spacing), y: top, width: w, height: h))
        }
        return frames
    }
}

/// Moves the card being dragged to the place of the card under the pointer, as it passes over.
struct CardDropDelegate: DropDelegate {
    var target: UUID
    @Binding var dragging: UUID?
    var move: (UUID) -> Void

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != target else { return }
        move(dragging)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

extension HabitSnapshot {
    /// Apps with any counts, by name.
    var activeApps: [HabitApp] {
        Set(devices.filter { !$0.days.isEmpty }.map(\.app)).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// A chart's legend that wraps to the card's width (the built-in one ran past the card's edge
/// when the names were long).
struct SeriesLegend: View {
    var series: [(String, Color)]

    var body: some View {
        FlowLayout(spacing: 10, lineSpacing: 4) {
            ForEach(series, id: \.0) { name, color in
                HStack(spacing: 4) {
                    Circle().fill(color).frame(width: 7, height: 7)
                    // A plain color: inside a chart's legend `.secondary` takes the tint and turns blue.
                    Text(name).font(.caption2).foregroundStyle(Color.secondary).lineLimit(1)
                }
            }
        }
    }
}

/// One card: a header with the chart-type menu and data pickers, then the chart.
struct ChartCardView: View {
    @Binding var card: ChartCard
    var snapshot: HabitSnapshot
    var deviceID: String?
    /// How many columns the Charts page has now: "Wide" only shows when there are two or more.
    var columns = 1
    /// This card's place in the order, and how many cards there are.
    var position: (index: Int, count: Int) = (0, 1)
    var onMove: (Int) -> Void = { _ in }
    var onRemove: () -> Void

    private var app: HabitApp? { card.app.map(HabitApp.init(rawValue:)) }
    private var other: HabitApp? { card.other.map(HabitApp.init(rawValue:)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Menu {
                    Picker("Chart", selection: $card.kind) {
                        ForEach(ChartKind.allCases) { Label($0.name, systemImage: $0.symbol).tag($0) }
                    }
                    Picker("Range", selection: $card.days) {
                        ForEach(ChartCard.ranges, id: \.days) { Text($0.name).tag($0.days) }
                    }
                    Divider()
                    if columns > 1 {
                        Toggle("Wide", isOn: $card.wide)
                    }
                    Menu("Move") {
                        Button("Move to Start") { onMove(0) }.disabled(position.index == 0)
                        Button("Move Earlier") { onMove(position.index - 1) }.disabled(position.index == 0)
                        Button("Move Later") { onMove(position.index + 1) }.disabled(position.index >= position.count - 1)
                        Button("Move to End") { onMove(position.count - 1) }.disabled(position.index >= position.count - 1)
                    }
                    Divider()
                    Button("Remove Chart", role: .destructive, action: onRemove)
                } label: {
                    Label(card.kind.name, systemImage: card.kind.symbol).font(.headline)
                }
                .menuStyle(.borderlessButton)
                #if os(macOS)
                .fixedSize()
                #else
                .lineLimit(1).minimumScaleFactor(0.7)
                #endif
                .layoutPriority(1)
                Spacer(minLength: 4)
                if !card.kind.alwaysAllApps && !pickersBelow { appPickers }
            }
            if pickersBelow { HStack(spacing: 6) { appPickers; Spacer(minLength: 0) } }
            chart
                .frame(minHeight: 160)
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.background.secondary))
        .onChange(of: card.kind) { _, kind in
            if kind == .yearOverYear, card.app == nil { card.app = snapshot.activeApps.first?.rawValue }
            if kind == .compare {
                if card.app == nil { card.app = snapshot.activeApps.first?.rawValue }
                if card.other == nil { card.other = snapshot.activeApps.first { $0.rawValue != card.app }?.rawValue }
            }
        }
    }

    /// Two app pickers beside the title are wider than a narrow column (or an iPhone), and the
    /// card then spilled over its neighbor, so they get their own row.
    private var pickersBelow: Bool { card.kind == .compare }

    @ViewBuilder
    private var appPickers: some View {
        appMenu(selection: $card.app, allowAll: card.kind.allowsAllApps)
        if card.kind == .compare {
            Text("vs").font(.caption).foregroundStyle(.secondary)
            appMenu(selection: $card.other, allowAll: false)
        }
    }

    @ViewBuilder
    private func appMenu(selection: Binding<String?>, allowAll: Bool) -> some View {
        #if HABITLENS_MAC_APP
        AppPopUp(items: (allowAll ? [(nil, "All apps", nil)] : []) + menuApps(selection.wrappedValue).map { ($0.rawValue, $0.name, $0) },
                 selection: selection)
            .frame(minWidth: 80, maxWidth: 220)
        #else
        Picker("App", selection: selection) {
            if allowAll { Text("All apps").tag(String?.none) }
            ForEach(menuApps(selection.wrappedValue)) { Label($0.name, systemImage: $0.symbol).tag(String?.some($0.rawValue)) }
        }
        .labelsHidden()
        // Not fixedSize: two long app names plus the chart menu made the header wider than a
        // narrow window, and the card then spilled out under the sidebar.
        .frame(minWidth: 80, maxWidth: 220)
        #endif
    }

    private func menuApps(_ chosen: String?) -> [HabitApp] {
        var apps = snapshot.activeApps
        if let chosen, !apps.contains(where: { $0.rawValue == chosen }) { apps.append(HabitApp(rawValue: chosen)) }
        return apps
    }

    private var caption: String { ChartContent.caption(kind: card.kind, app: app, days: card.days) }

    private var chart: some View {
        ChartContent(kind: card.kind, app: app, other: other, days: card.days, snapshot: snapshot, deviceID: deviceID)
    }
}

/// One chart, drawn the same in a chart card and in the Charts widget.
struct ChartContent: View {
    var kind: ChartKind
    var app: HabitApp?
    var other: HabitApp?
    /// The range in days (ChartCard.ranges).
    var days: Int
    var snapshot: HabitSnapshot
    var deviceID: String?
    /// Smaller fixed-height charts (heatmap, rhythm) take the room they're given in a widget.
    var fill = false
    /// Most rows for the per-app charts (a widget has room for only so many).
    var rowLimit: Int? = nil

    static func caption(kind: ChartKind, app: HabitApp?, days: Int) -> String {
        let range = ChartCard.ranges.first { $0.days == days }?.name ?? "\(days) days"
        switch kind {
        case .mix: return "Each month's share by app, last \(range), in usual days so different counts compare."
        case .glance: return "Each app per day, last \(range), each line on its own scale. Right: daily average since its first counted day."
        case .yearOverYear: return "Running total since January 1, this year against last year."
        case .weekdays: return "Average by weekday, last 12 weeks. Each row is shaded on its own scale."
        case .stackedWeeks: return app == nil ? "Each week's apps, in usual days, last \(range). The biggest six are named; the rest are Other." : "\(app!.name) per week, last \(range)."
        case .streaks: return "Runs of days in a row with any use, last \(range). Longer runs are darker."
        case .compare: return "One dot per day, last \(range). A pattern shows two habits move together, not that one causes the other."
        case .line: return "Per week, last \(range)."
        case .heatmap: return "Each square is a day, last \(range)."
        case .rhythm: return "Average by weekday, last 12 weeks."
        }
    }

    private var habitDays: HabitDays { snapshot.days(app: kind == .compare ? nil : app, deviceID: deviceID) }

    var body: some View {
        switch kind {
        case .stackedWeeks: StackedWeeksChart(days: habitDays, weeks: max(4, days / 7), single: app)
        case .mix: MixChart(days: snapshot.days(deviceID: deviceID), months: max(2, days / 30))
        case .glance: GlanceChart(snapshot: snapshot, deviceID: deviceID, days: days, limit: rowLimit)
        case .yearOverYear:
            if let app { YearOverYearChart(days: snapshot.days(app: app, deviceID: deviceID), app: app) }
            else { Text("Choose an app.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
        case .weekdays: WeekdaysChart(snapshot: snapshot, deviceID: deviceID, limit: rowLimit)
        case .streaks: StreaksChart(snapshot: snapshot, deviceID: deviceID, app: app, days: days)
        case .compare:
            if let app, let other {
                CompareChart(a: snapshot.days(app: app, deviceID: deviceID), b: snapshot.days(app: other, deviceID: deviceID),
                             aApp: app, bApp: other, days: days)
            } else {
                Text("Choose two apps.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .line: TrendChart(days: habitDays, weeks: max(4, days / 7), app: app)
        case .heatmap:
            HeatmapGrid(days: habitDays, weeks: max(5, days / 7), gap: 2, singleColor: app?.color)
                .frame(height: fill ? nil : 120)
        case .rhythm: WeekdayStrip(averages: habitDays.weekdayAverages(), color: app?.color ?? .orange).frame(height: fill ? nil : 120)
        }
    }
}

// MARK: - Charts

/// An app's icon beside its name in a chart: the real icon in the Mac app when it's
/// installed, otherwise (and in widgets and on iPhone) the app's symbol in its color.
struct AppIconView: View {
    var app: HabitApp
    var size: CGFloat = 16
    var body: some View {
        #if HABITLENS_MAC_APP
        Image(nsImage: AppIcons.icon(app)).resizable().scaledToFit().frame(width: size, height: size)
        #else
        Image(systemName: app.symbol).font(.system(size: size * 0.75)).foregroundStyle(app.color).frame(width: size, height: size)
        #endif
    }
}

extension Array {
    /// The `limit` elements with the highest `score`, in their original order; all if nil.
    func limitedToMostUsed(_ limit: Int?, score: (Element) -> Int) -> [Element] {
        guard let limit, count > limit else { return self }
        let keep = Set(enumerated().sorted { score($0.element) > score($1.element) }.prefix(limit).map(\.offset))
        return enumerated().filter { keep.contains($0.offset) }.map(\.element)
    }
}

extension HabitDays {
    /// Days with any count in the last `days` days.
    func activeDays(in days: Int) -> Int {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        return (0..<days).filter { total(cal.date(byAdding: .day, value: -$0, to: today)!) > 0 }.count
    }
}

/// Start of the week `weeksAgo` weeks back.
private func weekStart(_ weeksAgo: Int, calendar: Calendar = .current) -> Date {
    let today = calendar.startOfDay(for: .now)
    let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
    return calendar.date(byAdding: .weekOfYear, value: -weeksAgo, to: thisWeek)!
}

/// 1. Weekly totals per app, stacked. All apps: in usual days (comparable across apps);
/// one app: its own count.
struct StackedWeeksChart: View {
    var days: HabitDays
    var weeks: Int
    var single: HabitApp?

    private struct Point: Identifiable {
        var id: String { "\(week.timeIntervalSince1970)-\(series)" }
        var week: Date
        var series: String
        var value: Double
    }

    private var data: (points: [Point], series: [(String, Color)]) {
        let cal = Calendar.current
        var perWeek: [(Date, [HabitApp: Double])] = []
        var total: [HabitApp: Double] = [:]
        for w in (0..<weeks).reversed() {
            let start = weekStart(w)
            var sums: [HabitApp: Double] = [:]
            for d in 0..<7 {
                let date = cal.date(byAdding: .day, value: d, to: start)!
                guard date <= .now else { continue }
                for (app, n) in days.perApp(date) {
                    let v = single == nil ? Double(n) / (days.typical[app] ?? 1) : Double(n)
                    sums[app, default: 0] += v
                    total[app, default: 0] += v
                }
            }
            perWeek.append((start, sums))
        }
        let top = total.sorted { $0.value > $1.value }.prefix(6).map(\.key)
        var points: [Point] = []
        for (week, sums) in perWeek {
            var other = 0.0
            for (app, v) in sums { if top.contains(app) { points.append(Point(week: week, series: app.name, value: v)) } else { other += v } }
            if other > 0 { points.append(Point(week: week, series: "Other", value: other)) }
        }
        var series = single == nil ? SeriesPalette.colors(for: top) : top.map { ($0.name, $0.color) }
        if points.contains(where: { $0.series == "Other" }) { series.append(("Other", .gray.opacity(0.5))) }
        return (points, series)
    }

    var body: some View {
        let d = data
        Chart(d.points) { p in
            BarMark(x: .value("Week", p.week, unit: .weekOfYear), y: .value(single == nil ? "Usual days" : (single?.unit ?? ""), p.value))
                .foregroundStyle(by: .value("App", p.series))
        }
        .chartForegroundStyleScale(domain: d.series.map(\.0), range: d.series.map(\.1))
        .chartLegend(position: .bottom, alignment: .leading) { SeriesLegend(series: d.series) }
        .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
    }
}

/// 6. Runs of active days per app, as bars along the range.
struct StreaksChart: View {
    var snapshot: HabitSnapshot
    var deviceID: String?
    var app: HabitApp?
    var days: Int

    private struct Run: Identifiable {
        let id = UUID()
        var app: String
        var start: Date
        var end: Date
        var length: Int
    }

    private var runs: [Run] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let apps = app.map { [$0] } ?? snapshot.activeApps
        var out: [Run] = []
        var ranked: [(HabitApp, Int)] = []
        for a in apps {
            let d = snapshot.days(app: a, deviceID: deviceID)
            var runStart: Date?
            var active = 0
            for i in (0..<days).reversed() {
                let date = cal.date(byAdding: .day, value: -i, to: today)!
                if d.total(date) > 0 {
                    active += 1
                    if runStart == nil { runStart = date }
                } else if let s = runStart {
                    let len = cal.dateComponents([.day], from: s, to: date).day ?? 0
                    out.append(Run(app: a.name, start: s, end: date, length: len))
                    runStart = nil
                }
            }
            if let s = runStart {
                let end = cal.date(byAdding: .day, value: 1, to: today)!
                out.append(Run(app: a.name, start: s, end: end, length: cal.dateComponents([.day], from: s, to: end).day ?? 0))
            }
            ranked.append((a, active))
        }
        // Keep the eight apps used on the most days, so the chart stays readable.
        let keep = Set(ranked.sorted { $0.1 > $1.1 }.prefix(8).map(\.0.name))
        return out.filter { keep.contains($0.app) }
    }

    var body: some View {
        let r = runs
        let names = Array(Set(r.map(\.app))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let start = Calendar.current.date(byAdding: .day, value: -days, to: .now)!
        VStack(spacing: 6) {
            ForEach(names, id: \.self) { name in
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        if let app = (app.map { [$0] } ?? snapshot.activeApps).first(where: { $0.name == name }) { AppIconView(app: app) }
                        Text(name).font(.caption).lineLimit(1)
                    }.frame(width: 130, alignment: .leading)
                    GeometryReader { geo in
                        let span = Date.now.timeIntervalSince(start)
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 3).fill(Color.secondary.opacity(0.1))
                            ForEach(r.filter { $0.app == name }) { run in
                                let x = max(0, run.start.timeIntervalSince(start)) / span * geo.size.width
                                let w = max(2, min(run.end, .now).timeIntervalSince(max(run.start, start)) / span * geo.size.width)
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color.accentColor.opacity(run.length >= 14 ? 1 : run.length >= 5 ? 0.7 : 0.4))
                                    .frame(width: w).offset(x: x)
                                    .help("\(name): \(run.length) days in a row")
                            }
                        }
                    }
                    .frame(height: 12)
                }
            }
        }
    }
}

/// 7. One app against another, one dot per day.
struct CompareChart: View {
    var a: HabitDays
    var b: HabitDays
    var aApp: HabitApp
    var bApp: HabitApp
    var days: Int

    private struct Dot: Identifiable {
        var id: Date { date }
        var date: Date
        var x: Int
        var y: Int
    }

    private var dots: [Dot] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        return (1...days).compactMap { i in
            let date = cal.date(byAdding: .day, value: -i, to: today)!
            let x = a.total(date), y = b.total(date)
            return x > 0 || y > 0 ? Dot(date: date, x: x, y: y) : nil
        }
    }

    /// Which of the two apps a day had: told apart by color and shape, so the days of one
    /// app don't blur into the other's (one color for every dot read as one app).
    private func group(_ d: Dot) -> String {
        if d.x > 0 && d.y > 0 { return "Both" }
        return d.x > 0 ? "Only \(aApp.name)" : "Only \(bApp.name)"
    }

    var body: some View {
        let groups = ["Only \(aApp.name)", "Only \(bApp.name)", "Both"]
        Chart(dots) { d in
            PointMark(x: .value("\(aApp.name) (\(aApp.unit))", d.x), y: .value("\(bApp.name) (\(bApp.unit))", d.y))
                .foregroundStyle(by: .value("Day", group(d)))
                .symbol(by: .value("Day", group(d)))
                .symbolSize(36)
                .opacity(0.8)
        }
        .chartForegroundStyleScale(domain: groups, range: [Color.blue, Color.orange, Color.green])
        .chartSymbolScale(domain: groups, range: [BasicChartSymbolShape.circle, .square, .diamond])
        .chartLegend(position: .bottom, alignment: .leading)
        .chartXAxisLabel("\(aApp.name), \(aApp.unit)")
        .chartYAxisLabel("\(bApp.name), \(bApp.unit)")
    }
}

/// A line per week, for one app (its count) or all apps (usual days).
struct TrendChart: View {
    var days: HabitDays
    var weeks: Int
    var app: HabitApp?

    var body: some View {
        let cal = Calendar.current
        let points: [(Date, Double)] = (0..<weeks).reversed().map { w in
            let start = weekStart(w)
            let sum = (0..<7).reduce(0.0) { acc, d in
                let date = cal.date(byAdding: .day, value: d, to: start)!
                return acc + (app == nil ? days.score(date) : Double(days.total(date)))
            }
            return (start, sum)
        }
        Chart(points, id: \.0) { p in
            LineMark(x: .value("Week", p.0, unit: .weekOfYear), y: .value(app?.unit ?? "Usual days", p.1))
                .foregroundStyle(app?.color ?? .orange)
                .interpolationMethod(.stepEnd)
            AreaMark(x: .value("Week", p.0, unit: .weekOfYear), y: .value(app?.unit ?? "Usual days", p.1))
                .foregroundStyle((app?.color ?? .orange).opacity(0.12))
                .interpolationMethod(.stepEnd)
        }
        .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
    }
}

/// Eight clearly different colors for charts that show several apps at once, where the
/// apps' own colors (several oranges and greens) would blur together.
enum SeriesPalette {
    static let colors: [Color] = [
        Color(red: 0.15, green: 0.49, blue: 0.88),  // blue
        Color(red: 0.96, green: 0.45, blue: 0.19),  // orange
        Color(red: 0.00, green: 0.72, blue: 0.58),  // aqua
        Color(red: 0.95, green: 0.65, blue: 0.00),  // yellow
        Color(red: 0.42, green: 0.30, blue: 0.89),  // violet
        Color(red: 0.93, green: 0.27, blue: 0.28),  // red
        Color(red: 0.00, green: 0.54, blue: 0.09),  // green
        Color(red: 0.93, green: 0.50, blue: 0.67),  // pink
    ]

    /// Colors for the apps shown, given in name order so an app keeps its color while the
    /// same apps are shown, whatever their rank.
    static func colors(for apps: [HabitApp]) -> [(String, Color)] {
        let byName = apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return apps.map { app in (app.name, colors[(byName.firstIndex(of: app) ?? 0) % colors.count]) }
    }
}

/// The top apps by usual days in a set of days; the rest become "Other".
private func topApps(_ days: HabitDays, _ dates: [Date], limit: Int = 6) -> [HabitApp] {
    var total: [HabitApp: Double] = [:]
    for date in dates { for (app, n) in days.perApp(date) { total[app, default: 0] += Double(n) / (days.typical[app] ?? 1) } }
    return total.sorted { $0.value > $1.value }.prefix(limit).map(\.key)
}

private func lastDays(_ n: Int) -> [Date] {
    let cal = Calendar.current
    let today = cal.startOfDay(for: .now)
    return (0..<n).reversed().map { cal.date(byAdding: .day, value: -$0, to: today)! }
}

/// 2. Each month's share by app, 100% stacked.
struct MixChart: View {
    var days: HabitDays
    var months: Int

    private struct Slice: Identifiable {
        var id: String { "\(month.timeIntervalSince1970)-\(series)" }
        var month: Date
        var series: String
        var share: Double
    }

    private var data: (slices: [Slice], series: [(String, Color)]) {
        let cal = Calendar.current
        let thisMonth = cal.dateInterval(of: .month, for: .now)!.start
        let top = topApps(days, lastDays(months * 30))
        var slices: [Slice] = []
        var hasOther = false
        for m in (0..<months).reversed() {
            let start = cal.date(byAdding: .month, value: -m, to: thisMonth)!
            let count = cal.range(of: .day, in: .month, for: start)!.count
            var sums: [String: Double] = [:]
            for d in 0..<count {
                let date = cal.date(byAdding: .day, value: d, to: start)!
                guard date <= .now else { break }
                for (app, n) in days.perApp(date) {
                    let key = top.contains(app) ? app.name : "Other"
                    sums[key, default: 0] += Double(n) / (days.typical[app] ?? 1)
                }
            }
            let total = sums.values.reduce(0, +)
            guard total > 0 else { continue }
            for (k, v) in sums { slices.append(Slice(month: start, series: k, share: v / total)); if k == "Other" { hasOther = true } }
        }
        var series = SeriesPalette.colors(for: top)
        if hasOther { series.append(("Other", .gray.opacity(0.5))) }
        return (slices, series)
    }

    var body: some View {
        let d = data
        Chart(d.slices) { s in
            BarMark(x: .value("Month", s.month, unit: .month), y: .value("Share", s.share))
                .foregroundStyle(by: .value("App", s.series))
        }
        .chartForegroundStyleScale(domain: d.series.map(\.0), range: d.series.map(\.1))
        .chartYAxis { AxisMarks(values: [0, 0.25, 0.5, 0.75, 1]) { v in AxisGridLine(); AxisValueLabel("\(Int((v.as(Double.self) ?? 0) * 100))%") } }
        .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.narrow)) } }
        .chartLegend(position: .bottom, alignment: .leading) { SeriesLegend(series: d.series) }
    }
}

/// 3. A small line per app, each on its own scale, with its daily average.
struct GlanceChart: View {
    var snapshot: HabitSnapshot
    var deviceID: String?
    var days: Int
    /// At most this many rows (a widget): the apps used on the most days.
    var limit: Int? = nil

    var body: some View {
        let dates = lastDays(days)
        let rows: [(HabitApp, [Int])] = snapshot.activeApps.map { app in
            let d = snapshot.days(app: app, deviceID: deviceID)
            return (app, dates.map { d.total($0) })
        }
        .filter { $0.1.contains { $0 > 0 } }
        .limitedToMostUsed(limit) { $0.1.filter { $0 > 0 }.count }
        VStack(spacing: 4) {
            ForEach(rows, id: \.0) { app, values in
                // Averaged from the first day with a count, so an app that only began counting
                // lately (new clicks, a just-timed app) isn't shown near zero.
                let counted = values.drop { $0 == 0 }
                let avg = counted.reduce(0, +) / max(1, counted.count)
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        AppIconView(app: app)
                        Text(app.name).font(.caption).lineLimit(1)
                    }.frame(width: 130, alignment: .leading)
                    Chart(Array(values.enumerated()), id: \.offset) { i, v in
                        LineMark(x: .value("Day", i), y: .value("Count", v))
                            .foregroundStyle(app.color)
                            .interpolationMethod(.stepCenter)
                            .lineStyle(StrokeStyle(lineWidth: 1.2))
                    }
                    .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
                    .frame(height: 20)
                    Text("\(Format.count(avg)) \(app.unit)").font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(1).frame(width: 110, alignment: .trailing)
                }
            }
        }
    }
}

/// 4. Running total since January 1, this year against last year.
struct YearOverYearChart: View {
    var days: HabitDays
    var app: HabitApp

    private struct Point: Identifiable {
        var id: String { "\(year)-\(day)" }
        var year: String
        var day: Int
        var total: Int
    }

    private var points: [Point] {
        let cal = Calendar.current
        let thisYear = cal.component(.year, from: .now)
        let todayIndex = cal.ordinality(of: .day, in: .year, for: .now) ?? 1
        var out: [Point] = []
        for year in [thisYear - 1, thisYear] {
            let jan1 = cal.date(from: DateComponents(year: year, month: 1, day: 1))!
            let length = cal.range(of: .day, in: .year, for: jan1)!.count
            var running = 0
            for i in 0..<(year == thisYear ? todayIndex : length) {
                running += days.total(cal.date(byAdding: .day, value: i, to: jan1)!)
                if i % 3 == 0 || i == todayIndex - 1 { out.append(Point(year: String(year), day: i + 1, total: running)) }
            }
        }
        return out
    }

    var body: some View {
        let year = Calendar.current.component(.year, from: .now)
        Chart(points) { p in
            LineMark(x: .value("Day of year", p.day), y: .value(app.unit, p.total))
                .foregroundStyle(by: .value("Year", p.year))
                .interpolationMethod(.stepEnd)
        }
        .chartForegroundStyleScale(domain: [String(year - 1), String(year)], range: [Color.gray.opacity(0.6), app.color])
        .chartXScale(domain: 1...366)
        .chartXAxis {
            AxisMarks(values: [1, 91, 182, 274]) { v in
                AxisGridLine()
                AxisValueLabel(["Jan", "Apr", "Jul", "Oct"][[1, 91, 182, 274].firstIndex(of: v.as(Int.self) ?? 1) ?? 0])
            }
        }
        .chartLegend(position: .top, alignment: .leading)
    }
}

/// 5. Average by weekday per app, each row shaded on its own scale.
struct WeekdaysChart: View {
    var snapshot: HabitSnapshot
    var deviceID: String?
    /// At most this many rows (a widget): the apps used on the most days.
    var limit: Int? = nil

    var body: some View {
        let cal = Calendar.current
        let order = (0..<7).map { ($0 + cal.firstWeekday - 1) % 7 }
        let rows: [(HabitApp, [Double])] = snapshot.activeApps.compactMap { app in
            let avgs = snapshot.days(app: app, deviceID: deviceID).weekdayAverages()
            return avgs.contains { $0 > 0 } ? (app, avgs) : nil
        }
        .limitedToMostUsed(limit) { row in snapshot.days(app: row.0, deviceID: deviceID).activeDays(in: 84) }
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            GridRow {
                Text("")
                ForEach(order, id: \.self) { Text(cal.veryShortWeekdaySymbols[$0]).font(.caption2).foregroundStyle(.secondary) }
            }
            ForEach(rows, id: \.0) { app, avgs in
                let top = max(avgs.max() ?? 1, 0.0001)
                GridRow {
                    HStack(spacing: 5) {
                        AppIconView(app: app)
                        Text(app.name).font(.caption).lineLimit(1)
                    }.frame(width: 130, alignment: .leading)
                    ForEach(order, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(avgs[i] <= 0 ? Color.secondary.opacity(0.12) : app.color.opacity(0.2 + 0.8 * avgs[i] / top))
                            .frame(height: 16)
                            .help("\(app.name), \(cal.weekdaySymbols[i]): about \(Format.count(Int(avgs[i].rounded()))) \(app.unit)")
                    }
                }
            }
        }
    }
}
