import SwiftUI

/// The heatmap: one column per week, oldest on the left, today in the last column.
/// Each day is tinted by the app used most that day; brighter means more use.
struct HeatmapGrid: View {
    var days: HabitDays
    /// Columns to show; 0 fits as many as the height allows (square cells, full width).
    var weeks: Int
    var today: Date = .now
    var gap: CGFloat = 2
    var cornerFraction: CGFloat = 0.22
    /// One color for every cell instead of each day's top app (for a single-app widget).
    var singleColor: Color?
    var selected: Date?
    var onTap: ((Date) -> Void)?

    private var calendar: Calendar { .current }

    /// Columns of 7 dates; days after today are nil.
    private func columns(_ weeks: Int) -> [[Date?]] {
        let todayStart = calendar.startOfDay(for: today)
        let weekdayIndex = (calendar.component(.weekday, from: todayStart) - calendar.firstWeekday + 7) % 7
        let lastColumnStart = calendar.date(byAdding: .day, value: -weekdayIndex, to: todayStart)!
        let firstColumnStart = calendar.date(byAdding: .day, value: -7 * (weeks - 1), to: lastColumnStart)!
        return (0..<weeks).map { w in
            (0..<7).map { d in
                let date = calendar.date(byAdding: .day, value: w * 7 + d, to: firstColumnStart)!
                return date > todayStart ? nil : date
            }
        }
    }

    var body: some View {
        GeometryReader { geo in
            let fit = weeks <= 0
            let byHeight = max(1, (geo.size.height - gap * 6) / 7)
            let count = fit ? max(1, Int((geo.size.width + gap) / (byHeight + gap))) : weeks
            let cell = fit ? (geo.size.width - gap * CGFloat(count - 1)) / CGFloat(count)
                : max(1, min((geo.size.width - gap * CGFloat(count - 1)) / CGFloat(count), byHeight))
            let cols = columns(count)
            let levels = days.levels(in: cols.flatMap { $0.compactMap { $0 } })
            HStack(alignment: .top, spacing: gap) {
                ForEach(cols.indices, id: \.self) { w in
                    VStack(spacing: gap) {
                        ForEach(0..<7, id: \.self) { d in
                            if let date = cols[w][d] {
                                cellView(date: date, level: levels[date] ?? 0, size: cell)
                            } else {
                                Color.clear.frame(width: cell, height: cell)
                            }
                        }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: fit ? .center : .trailing)
        }
    }

    @ViewBuilder
    private func cellView(date: Date, level: Int, size: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * cornerFraction, style: .continuous)
        let isToday = calendar.isDate(date, inSameDayAs: today)
        let isSelected = selected.map { calendar.isDate($0, inSameDayAs: date) } ?? false
        let base = shape
            .fill(fill(date: date, level: level))
            .frame(width: size, height: size)
            .overlay {
                if isSelected || isToday {
                    shape.strokeBorder(isSelected ? Color.primary : Color.primary.opacity(0.45),
                                       lineWidth: max(1, size * (isSelected ? 0.14 : 0.08)))
                }
            }
        if let onTap {
            base.contentShape(Rectangle()).onTapGesture { onTap(date) }
        } else {
            base
        }
    }

    private func fill(date: Date, level: Int) -> Color {
        guard level > 0 else { return Color.primary.opacity(0.08) }
        let color = singleColor ?? days.dominant(date)?.color ?? .accentColor
        return color.opacity([0, 0.32, 0.52, 0.76, 1][level])
    }
}

/// Average use by weekday as seven small bars, Sunday-first per the calendar.
struct WeekdayStrip: View {
    var averages: [Double]
    var color: Color = .accentColor
    var showLabels = true

    var body: some View {
        let cal = Calendar.current
        let order = (0..<7).map { ($0 + cal.firstWeekday - 1) % 7 }
        let maxValue = max(averages.max() ?? 1, 1)
        let symbols = cal.veryShortWeekdaySymbols
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(order, id: \.self) { i in
                VStack(spacing: 2) {
                    GeometryReader { geo in
                        VStack {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(color.opacity(0.35 + 0.65 * averages[i] / maxValue))
                                .frame(height: max(2, geo.size.height * averages[i] / maxValue))
                        }
                    }
                    if showLabels {
                        Text(symbols[i]).font(.system(size: 8, weight: .medium)).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// Small colored dots naming the apps, for the large widget and the app.
///
/// The names wrap onto as many lines as they need. (In a single row they can't get narrower than
/// their dots, so with enough apps the row made the whole iPhone page wider than the screen.)
struct AppLegend: View {
    var apps: [HabitApp]
    var font: Font = .system(size: 9, weight: .medium)
    /// How many apps show before "+ N more".
    var limit = 10
    @State private var showingAll = false

    var body: some View {
        // Hiding a single app behind "+ 1 more" would save nothing.
        let collapses = apps.count > limit + 1
        FlowLayout(spacing: 10, lineSpacing: 5) {
            ForEach(collapses && !showingAll ? Array(apps.prefix(limit)) : apps) { app in
                HStack(spacing: 4) {
                    Circle().fill(app.color).frame(width: 6, height: 6)
                    Text(app.name).font(font).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if collapses {
                Button(showingAll ? "Show fewer" : "+ \(apps.count - limit) more") {
                    withAnimation(.snappy) { showingAll.toggle() }
                }
                .font(font).buttonStyle(.borderless)
            }
        }
    }
}

/// Views in reading order, wrapping to a new line when the next one doesn't fit.
struct FlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = place(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, place(subviews, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }

    private func place(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0
        return subviews.map { subview in
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            // Half a point of slack: the width that was measured comes back rounded.
            if x > 0, x + size.width > width + 0.5 { x = 0; y += lineHeight + lineSpacing; lineHeight = 0 }
            defer { x += size.width + spacing; lineHeight = max(lineHeight, size.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

/// A number with a caption under it.
struct StatLabel: View {
    var value: String
    var caption: String
    var symbol: String?
    var tint: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                if let symbol { Image(systemName: symbol).font(.caption2.weight(.bold)).foregroundStyle(tint) }
                Text(value).font(.system(.headline, design: .rounded).weight(.bold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            Text(caption).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
