import AppKit

/// The menu bar menu, when "Show in menu bar" is on. Rebuilt each time it opens, so the
/// update item is current. The menu holds actions; preferences live in Settings.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        // Enabled state is set by hand below; auto-enabling would override it.
        menu.autoenablesItems = false
        statusItem.menu = menu
        statusItem.button?.image = MenuBarIcon.weekStrip()
        // Settings can hide the icon, and ToolHUD can take the menu into its own while it runs.
        statusItem.isVisible = MenuHub.shared.showsOwnIcon
        NotificationCenter.default.addObserver(forName: AppPresence.menuBarDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.statusItem.isVisible = MenuHub.shared.showsOwnIcon }
        }
        MenuHub.shared.start(menu: { [weak self] in
            let menu = NSMenu()
            menu.autoenablesItems = false
            self?.menuNeedsUpdate(menu)
            return menu
        }, icon: { [weak self] in self?.statusItem.button?.image })
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: "Open HabitLens", action: #selector(openWindow), target: self).showIcon("macwindow")
        let refresh = menu.addItem(withTitle: model.isRefreshing ? "Refreshing…" : "Refresh", action: #selector(refresh), target: self)
        refresh.showIcon("arrow.clockwise")
        refresh.isEnabled = !model.isRefreshing
        if !model.status.isEmpty {
            let status = menu.addItem(withTitle: model.status, action: nil, target: nil)
            status.isEnabled = false
        }

        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",", target: self).showIcon("gearshape")
        menu.addItem(withTitle: "HabitLens Help", action: #selector(showHelp), target: self).showIcon("questionmark.circle")
        #if !APPSTORE
        if let staged = AutoUpdater.shared.staged {
            menu.addItem(withTitle: "Update to \(staged.version) Now", action: #selector(installStagedUpdate), target: self)
                .showIcon("arrow.down.circle")
        } else if let pending = UpdateAvailability.shared.pending {
            menu.addItem(withTitle: "Update to \(pending)…", action: #selector(checkForUpdates), target: self)
                .showIcon("arrow.down.circle").toolTip = "A newer release is available. Installing it needs your confirmation."
        } else {
            menu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), target: self)
                .showIcon("arrow.down.circle")
        }
        #endif
        menu.addItem(withTitle: "About HabitLens", action: #selector(showAbout), target: self)
        menu.addItem(withTitle: "Our other apps…", action: #selector(showOtherApps), target: self)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit HabitLens", action: #selector(quit), keyEquivalent: "q", target: self)
        menu.addItem(.separator())
        let version = menu.addItem(withTitle: "HabitLens \(AppInfo.displayVersion)", action: nil, target: nil)
        version.isEnabled = false
    }

    @objc private func openWindow() { MainWindow.shared.show() }
    @objc private func refresh() { Task { await model.refresh() } }
    @objc private func showSettings() { SettingsWindow.shared.show() }
    @objc private func showHelp() { HelpWindow.shared.show() }
    @objc private func checkForUpdates() { UpdateController.checkForUpdates() }
    @objc private func installStagedUpdate() { AutoUpdater.shared.installNow() }
    @objc private func showAbout() { AppInfo.showAbout() }
    @objc private func showOtherApps() { AppLinks.openOtherApps() }
    @objc private func quit() { NSApp.terminate(nil) }
}

@MainActor
extension NSMenu {
    /// An item aimed at `target`.
    @discardableResult
    func addItem(withTitle title: String, action: Selector?, keyEquivalent: String = "", target: AnyObject?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = target
        addItem(item)
        return item
    }
}

/// The developer's site: every app, and HabitLens's own page.
enum AppLinks {
    static let otherApps = URL(string: "https://stevemanke.com/")!
    static let website = URL(string: "https://stevemanke.com/habitlens/")!

    @MainActor static func openOtherApps() { NSWorkspace.shared.open(otherApps) }
    @MainActor static func openWebsite() { NSWorkspace.shared.open(website) }
}

@MainActor
enum MenuBarIcon {
    /// The menu bar icon: a week of days as seven rounded bars that grow toward today.
    /// A template, so macOS colors it for light and dark menu bars.
    static func weekStrip() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.setFill()
            let tops: [CGFloat] = [11, 9, 10, 7, 5, 6, 3]
            for (i, top) in tops.enumerated() {
                let rect = NSRect(x: 1 + CGFloat(i) * 2.4, y: top, width: 1.8, height: 15 - top)
                NSBezierPath(roundedRect: rect, xRadius: 0.9, yRadius: 0.9).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "HabitLens"
        return image
    }
}
