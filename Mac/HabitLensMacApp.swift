import SwiftUI
import WidgetKit

/// The Mac host for the HabitLens widget: fetches the counts, previews every size, and
/// explains how to add the widget to the desktop or Notification Center.
@main
struct HabitLensMacApp: App {
    @State private var model = AppModel()

    init() {
        // `HabitLens --snapshot <path.png> [light|dark]` renders the window to a picture and
        // quits, for checking the layout without capturing the screen.
        let args = CommandLine.arguments
        // `HabitLens --dump` prints every published record read from iCloud as JSON and quits.
        if args.contains("--dump") {
            Task.detached {
                FileHandle.standardError.write(Data("fetching from \(HabitRecord.containerID)…\n".utf8))
                do {
                    let devices = try await HabitCloud.shared.fetchAll()
                    let data = try JSONEncoder.habit.encode(devices.sorted { $0.app.rawValue < $1.app.rawValue })
                    print(String(decoding: data, as: UTF8.self))
                    exit(0)
                } catch {
                    print("error: \(error)")
                    exit(1)
                }
            }
            dispatchMain()
        }
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let dark = args.dropFirst(i + 2).first == "dark"
            MainActor.assumeIsolated { Self.snapshot(to: URL(fileURLWithPath: args[i + 1]), dark: dark) }
            exit(0)
        }
    }

    @MainActor
    private static func snapshot(to url: URL, dark: Bool) {
        let renderer = ImageRenderer(content: MacContentView()
            .environment(AppModel())
            .background(dark ? Color(white: 0.12) : Color(white: 0.96))
            .environment(\.colorScheme, dark ? .dark : .light))
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    var body: some Scene {
        WindowGroup("HabitLens") {
            MacContentView()
                .environment(model)
                .task {
                    MeasuredApps.shared.start()
                    FrontTimeTracker.shared.start()
                    await model.refresh()
                }
        }
        .windowResizability(.contentSize)

        Settings {
            MeasuredAppsSettings()
                .environment(model)
        }
    }
}

struct MacContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let data = model.widgetData()
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Picker("App", selection: Binding(get: { model.app }, set: { model.app = $0 })) {
                    Text("All apps").tag(HabitApp?.none)
                    ForEach(HabitApp.allCases) { Text($0.name).tag(HabitApp?.some($0)) }
                }
                .frame(width: 200)
                Picker("Mac", selection: Binding(get: { model.deviceID }, set: { model.deviceID = $0 })) {
                    Text("All Macs").tag(String?.none)
                    ForEach(model.snapshot.macs, id: \.id) { Text($0.name).tag(String?.some($0.id)) }
                }
                .frame(width: 200)
                Spacer()
                SettingsLink { Label("Add Apps…", systemImage: "plus") }
                    .help("Count Scrivener, Chrome, Safari, Messages and Cotypist, or time any other app")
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

            HStack(alignment: .top, spacing: 18) {
                MacWidgetFrame(width: 344, height: 344) { HabitWidgetContent(data: data, size: .large) }
                VStack(alignment: .leading, spacing: 18) {
                    MacWidgetFrame(width: 344, height: 160) { HabitWidgetContent(data: data, size: .medium) }
                    HStack(alignment: .top, spacing: 18) {
                        MacWidgetFrame(width: 160, height: 160) { HabitWidgetContent(data: data, size: .small) }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Add the widget").font(.headline)
                            Text("Right-click the desktop and choose Edit Widgets…, then search for HabitLens. Each widget can show all apps or one, and all Macs or one.")
                                .font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(width: 166, alignment: .leading)
                    }
                }
            }

            if !model.status.isEmpty {
                Text(model.status).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(width: 754)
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
