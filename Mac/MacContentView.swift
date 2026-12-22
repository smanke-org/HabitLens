import SwiftUI

/// The HabitLens window: fetches the counts, previews every size, and explains how to add the
/// widget to the desktop or Notification Center. The app itself starts in main.swift.
struct MacContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let data = model.widgetData()
        ScrollView {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                AppPopUp(items: [(nil, "All apps", nil)] + HabitApp.alphabetical.map { ($0.rawValue, $0.name, $0) },
                         selection: Binding(get: { model.app?.rawValue }, set: { model.app = $0.map(HabitApp.init(rawValue:)) }))
                .frame(width: 200)
                Picker("Device", selection: Binding(get: { model.deviceID }, set: { model.deviceID = $0 })) {
                    Text("All devices").tag(String?.none)
                    ForEach(model.snapshot.macs, id: \.id) { Text($0.name).tag(String?.some($0.id)) }
                }
                .frame(width: 200)
                Spacer()
                Button { SettingsWindow.shared.show(tab: "Apps") } label: { Label("Add Apps…", systemImage: "plus") }
                    .help("Count apps like Scrivener, Chrome and Cotypist, or time any other app")
                if model.snapshot.isSample {
                    Text("Sample data").font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                }
                Button {
                    Task { await model.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(model.isRefreshing)
            }

            // The previews take the top left; charts fill any columns beside them, then the rest.
            ChartsSection(snapshot: model.snapshot, deviceID: model.deviceID, leadWidth: 344 + 18 + 344) {
                widgetPreviews(data)
            }

            HStack {
                Text(model.status).font(.footnote).foregroundStyle(.secondary)
                Spacer()
                HelpButton(topic: "getting-started").fixedSize()
            }
        }
        .padding(24)
        .frame(minWidth: 754, maxWidth: .infinity, alignment: .leading)
        .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.automatic)
        .contentMargins(.trailing, 4, for: .scrollIndicators)
        .frame(minWidth: 770, idealWidth: 770, minHeight: 480, idealHeight: 860)
    }

    private func widgetPreviews(_ data: WidgetData) -> some View {
        HStack(alignment: .top, spacing: 18) {
            MacWidgetFrame(width: 344, height: 344) { HabitWidgetContent(data: data, size: .large) }
            VStack(alignment: .leading, spacing: 18) {
                MacWidgetFrame(width: 344, height: 160) { HabitWidgetContent(data: data, size: .medium) }
                HStack(alignment: .top, spacing: 18) {
                    MacWidgetFrame(width: 160, height: 160) { HabitWidgetContent(data: data, size: .small) }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Add the widget").font(.headline)
                        Text("Right-click the desktop and choose Edit Widgets…, then search for HabitLens. Each widget can show all apps or one, and all devices or one.")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: 166, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 6)
    }
}

/// A widget-sized box with the system's padding and look, for the previews.
struct MacWidgetFrame<Content: View>: View {
    var width: CGFloat
    var height: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
            .frame(width: width, height: height)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.background.secondary))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
    }
}
