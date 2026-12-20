import SwiftUI

/// What one widget shows: shared so the app can preview every size too.
struct WidgetData {
    var days: HabitDays
    var app: HabitApp?
    var macName: String?
    var isSample: Bool
    var factors: [HabitApp: Double]
    var date: Date

    init(snapshot: HabitSnapshot, app: HabitApp?, deviceID: String?, factors: [HabitApp: Double], date: Date = .now) {
        self.days = snapshot.days(app: app, deviceID: deviceID)
        self.app = app
        self.macName = deviceID.flatMap { id in snapshot.macs.first { $0.id == id }?.name }
        self.isSample = snapshot.isSample
        self.factors = factors
        self.date = date
    }

    var today: Int { days.total(date) }
    var streak: Int { days.currentStreak(today: date) }
    var average: Double { days.dailyAverage(today: date) }
    /// Today against an average active day (1.0 = average), fair across apps' units.
    var ratio: Double { days.todayVersusAverage(today: date) }
    /// One app: its count. All apps: today as a percent of a usual day, since a paste
    /// and an autocompleted word can't be added up.
    var todayValue: String { app == nil ? "\(Int((ratio * 100).rounded()))%" : Format.count(today) }
    /// "141% vs. usual" or "38 pastes today", short enough for the Lock Screen.
    var todayPhrase: String { app == nil ? "\(todayValue) vs. usual" : "\(todayValue) \(unit) today" }
    var savedThisWeek: Double { days.secondsSaved(days: 7, factors: factors, today: date) }
    var tint: Color { app?.color ?? Color(red: 0.98, green: 0.55, blue: 0.22) }
    var title: String { app?.name ?? "All apps" }
    var unit: String { app?.unit ?? "actions" }
    var subtitle: String { [title, macName].compactMap { $0 }.joined(separator: " · ") }
}

enum HabitWidgetSize { case small, medium, large, circular, rectangular, inline }

struct HabitWidgetContent: View {
    var data: WidgetData
    var size: HabitWidgetSize

    var body: some View {
        switch size {
        case .small: small
        case .medium: medium
        case .large: large
        case .circular: circular
        case .rectangular: rectangular
        case .inline: inline
        }
    }

    // MARK: Home Screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                streakLabel
                Spacer(minLength: 0)
                sampleBadge
            }
            HeatmapGrid(days: data.days, weeks: 0, today: data.date, gap: 2, singleColor: data.app?.color)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(data.todayValue).font(.system(.subheadline, design: .rounded).weight(.bold)).monospacedDigit()
                Text(data.app == nil ? "vs. usual" : "today").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                trendArrow
            }
        }
    }

    private var medium: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                Text(data.subtitle).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                StatLabel(value: "\(data.streak)", caption: "day streak", symbol: "flame.fill", tint: .orange)
                StatLabel(value: data.todayValue, caption: todayCaption, symbol: "sun.max.fill", tint: data.tint)
                StatLabel(value: Format.duration(data.savedThisWeek), caption: "saved this week", symbol: "clock.fill", tint: .green)
            }
            .frame(width: 96, alignment: .leading)
            HeatmapGrid(days: data.days, weeks: 0, today: data.date, gap: 2, singleColor: data.app?.color)
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(data.subtitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                sampleBadge
                Spacer(minLength: 0)
                Text("6 months").font(.caption2).foregroundStyle(.secondary)
            }
            HeatmapGrid(days: data.days, weeks: 0, today: data.date, gap: 2, singleColor: data.app?.color)
                .frame(height: 96)
            Spacer(minLength: 0)
            HStack {
                StatLabel(value: "\(data.streak)", caption: "day streak", symbol: "flame.fill", tint: .orange)
                Spacer(minLength: 0)
                StatLabel(value: "\(data.days.bestStreak())", caption: "best streak", symbol: "trophy.fill", tint: .yellow)
                Spacer(minLength: 0)
                StatLabel(value: data.todayValue, caption: todayCaption, symbol: "sun.max.fill", tint: data.tint)
                Spacer(minLength: 0)
                StatLabel(value: Format.duration(data.savedThisWeek), caption: "saved / week", symbol: "clock.fill", tint: .green)
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Weekly rhythm").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    WeekdayStrip(averages: data.days.weekdayAverages(today: data.date), color: data.tint)
                        .frame(height: 64)
                }
                .frame(width: 120)
                if data.app == nil {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last 7 days").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(topApps.prefix(Self.listedApps), id: \.0) { app, n in
                            HStack(spacing: 4) {
                                Circle().fill(app.color).frame(width: 6, height: 6)
                                Text(app.name).font(.caption2).lineLimit(1)
                                Spacer(minLength: 0)
                                Text("\(Format.count(n)) \(app.unit)").font(.caption2).foregroundStyle(.secondary)
                                    .monospacedDigit().lineLimit(1)
                            }
                        }
                        if topApps.count > Self.listedApps {
                            Text("+ \(topApps.count - Self.listedApps) more apps").font(.caption2).foregroundStyle(.tertiary)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last 30 days").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        Text("\(Format.count(data.days.appTotals(days: 30, today: data.date).values.reduce(0, +))) \(data.unit)")
                            .font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
                        Text("about \(Format.duration(data.days.secondsSaved(days: 30, factors: data.factors, today: data.date))) saved")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: Lock Screen

    private var circular: some View {
        Gauge(value: min(data.ratio, 1), in: 0...1) {
            Image(systemName: "flame.fill")
        } currentValueLabel: {
            Text(data.app == nil ? "\(Int((data.ratio * 100).rounded()))" : Format.count(data.today)).monospacedDigit()
        }
        .gaugeStyle(.accessoryCircular)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                Image(systemName: "flame.fill")
                Text("\(data.streak)-day streak").font(.headline).lineLimit(1)
            }
            Text(data.todayPhrase).font(.caption).lineLimit(1)
            RecentBars(days: data.days, count: 14, today: data.date)
                .frame(height: 16)
        }
    }

    private var inline: some View {
        Label("\(data.streak) days · \(data.todayValue) today", systemImage: "flame.fill")
    }

    // MARK: Pieces

    private var streakLabel: some View {
        HStack(spacing: 3) {
            Image(systemName: "flame.fill").foregroundStyle(.orange)
            Text("\(data.streak)").font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
            Text("days").font(.caption2).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var sampleBadge: some View {
        if data.isSample {
            Text("SAMPLE").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary)
                .padding(.horizontal, 3).padding(.vertical, 1)
                .background(Capsule().strokeBorder(.secondary.opacity(0.5), lineWidth: 0.5))
        }
    }

    private var todayCaption: String {
        if data.app == nil { return "vs. a usual day" }
        return "\(data.unit) today"
    }

    @ViewBuilder private var trendArrow: some View {
        if data.average > 0 {
            let up = data.ratio >= 1
            Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
                .font(.caption2.weight(.bold))
                .foregroundStyle(up ? .green : .secondary)
        }
    }

    /// How many apps the large widget lists: as many as fit beside the weekly rhythm.
    static let listedApps = 4

    /// The week's apps, busiest first. Apps count different things (a step vs. a capture),
    /// so they're ranked by how far above their usual the week was, not by raw counts.
    private var topApps: [(HabitApp, Int)] {
        let typical = data.days.typical
        return data.days.appTotals(days: 7, today: data.date)
            .sorted { Double($0.value) / (typical[$0.key] ?? 1) > Double($1.value) / (typical[$1.key] ?? 1) }
            .map { ($0.key, $0.value) }
    }
}

/// The last few days as bars, today on the right: legible at Lock Screen sizes.
struct RecentBars: View {
    var days: HabitDays
    var count: Int
    var today: Date

    var body: some View {
        let cal = Calendar.current
        let start = cal.startOfDay(for: today)
        let scores = (0..<count).reversed().map { days.score(cal.date(byAdding: .day, value: -$0, to: start)!) }
        let peak = max(scores.max() ?? 1, 0.001)
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(scores.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(.primary.opacity(i == scores.count - 1 ? 1 : 0.6))
                        .frame(height: max(1.5, geo.size.height * scores[i] / peak))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
    }
}
