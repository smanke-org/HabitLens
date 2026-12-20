import AppKit
import SwiftUI

/// The HabitLens window (`MacContentView`). Closing it leaves HabitLens running and counting;
/// the Dock icon, the menu bar menu or opening the app again brings it back.
@MainActor
final class MainWindow: NSObject, NSWindowDelegate {
    static let shared = MainWindow()

    /// Set at launch, before the window is first shown.
    var model: AppModel!

    private(set) var window: NSWindow?

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: MacContentView().environment(model))
            // The content has a fixed width and its own height: the window follows it.
            hosting.sizingOptions = [.preferredContentSize]
            let window = NSWindow(contentViewController: hosting)
            window.title = "HabitLens"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("HabitLensMain")
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
