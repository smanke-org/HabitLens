import AppKit

/// Where the app shows itself: a Dock icon, a menu bar icon, both, or neither.
///
/// The Dock icon is on and the menu bar icon off by default, which is how
/// HabitLens has always looked. With the Dock icon on, right-clicking it offers the
/// settings window (macOS only shows an app's own Dock-menu items while it is
/// running with a Dock icon). With both off the app runs with no icon at all;
/// opening it again from Applications or Spotlight brings up its window.
@MainActor
enum AppPresence {
    /// Posted when `showInMenuBar` changes, for the status item to follow.
    static let menuBarDidChange = Notification.Name("AppPresence.menuBarDidChange")

    private enum Key {
        static let dock = "showInDock"
        static let menuBar = "showInMenuBar"
    }

    /// HabitLens is a window app first: Dock on, menu bar off until the person changes them.
    static let dockDefault = true
    static let menuBarDefault = false

    static var showInDock: Bool {
        get { AppSettings.store.object(forKey: Key.dock) as? Bool ?? dockDefault }
        set { AppSettings.store.set(newValue, forKey: Key.dock) }
    }

    static var showInMenuBar: Bool {
        get { AppSettings.store.object(forKey: Key.menuBar) as? Bool ?? menuBarDefault }
        set {
            AppSettings.store.set(newValue, forKey: Key.menuBar)
            NotificationCenter.default.post(name: menuBarDidChange, object: nil)
        }
    }

    /// Shown under the two checkboxes while both are off.
    static func hiddenEverywhereNote(appName: String, settingsName: String) -> String {
        "\(appName) will keep running with no icon, still counting. To get back, open it again from Applications or Spotlight; that opens \(settingsName)."
    }

    /// Sets the activation policy to match `showInDock`. With the Dock off, the app still has
    /// its Dock icon while one of its windows is open: macOS gives an app without one no menu
    /// bar, so the window would come up with no HabitLens menus. `keepInFront` is a window to
    /// keep visible if the Dock icon does go away, since leaving the Dock deactivates the app.
    static func applyDock(keepInFront window: NSWindow? = nil) {
        if showInDock || hasOpenWindow {
            NSApp.setActivationPolicy(.regular)
        } else {
            // Going back to .accessory while the app is active doesn't take if
            // done synchronously; a runloop turn later it does.
            DispatchQueue.main.async {
                // A window may have opened since (at launch, the main one does), or a dialog
                // may be up that put the Dock icon there itself and restores it when it ends.
                guard !showInDock, !hasOpenWindow, NSApp.modalWindow == nil else { return }
                NSApp.setActivationPolicy(.accessory)
                guard let window, window.isVisible else { return }
                // macOS refuses a plain activate once the app has left the Dock.
                window.orderFrontRegardless()
                NSApp.activate(ignoringOtherApps: true)
                window.makeKey()
            }
        }
    }

    /// Call before activating the app to show a window, so its menus come up with it.
    static func willShowWindow() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    }

    /// Follows windows opening and closing, for `applyDock`. Call once at launch.
    static func followWindows() {
        let center = NotificationCenter.default
        center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if hasOpenWindow { willShowWindow() } }
        }
        // The closing window still counts as visible until the next runloop turn.
        center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { applyDock() } }
        }
    }

    /// A real window is open: minimized or hidden with ⌘H counts, dialogs and menu bar
    /// panels don't.
    private static var hasOpenWindow: Bool {
        NSApp.windows.contains {
            $0.styleMask.contains(.titled) && !($0 is NSPanel)
                && ($0.isVisible || $0.isMiniaturized || NSApp.isHidden)
        }
    }

    /// The Dock icon's right-click menu: one item that opens the settings window.
    static func dockMenu(title: String, target: AnyObject, action: Selector) -> NSMenu {
        let menu = NSMenu()
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target
        menu.addItem(item)
        return menu
    }

    /// A standard app menu for while the app has a Dock icon (and so a menu
    /// bar of its own): About, settings on ⌘,, Hide and Quit.
    static func mainMenu(appName: String, settingsTitle: String, target: AnyObject, settings: Selector) -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        // Through the app delegate's showAbout, so About shows the recent release notes.
        appMenu.addItem(withTitle: "About \(appName)", action: NSSelectorFromString("showAbout"), keyEquivalent: "")
        appMenu.addItem(.separator())
        let prefs = NSMenuItem(title: settingsTitle, action: settings, keyEquivalent: ",")
        prefs.target = target
        appMenu.addItem(prefs)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let windowItem = NSMenuItem()
        main.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        NSApp.windowsMenu = windowMenu
        return main
    }
}
