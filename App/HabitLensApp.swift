import SwiftUI
import WidgetKit

@main
struct HabitLensApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
                .task { delegate.onPush = { [model] in await model.refresh() } }
                .onOpenURL { url in
                    // habitlens://today, or habitlens://day/2026-12-18
                    if url.host() == "day", let key = url.pathComponents.last, let date = DayKey.date(key) {
                        model.selected = date
                    } else {
                        model.selected = Calendar.current.startOfDay(for: .now)
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await PhoneSources.shared.refresh()
                    await model.refresh()
                }
            }
        }
    }
}
