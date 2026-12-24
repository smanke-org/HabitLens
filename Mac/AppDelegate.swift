import AppKit

/// Quits HabitLens without asking: for quitting itself (installing an update).
@MainActor
enum QuitConfirmation {
    private(set) static var confirmed = false

    static func quitNow() {
        confirmed = true
        NSApp.terminate(nil)
    }
}

/// Owns the long-lived objects and starts them at launch.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private let launchAtLogin = LaunchAtLogin()
    private var statusItem: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        SettingsWindow.shared.launchAtLogin = launchAtLogin
        SettingsWindow.shared.model = model
        MainWindow.shared.model = model
        // Renders pages to PNGs and quits, starting nothing else and changing no settings.
        if Snapshot.runIfAsked() { return }

        // Before anything saves a setting: an empty domain means a brand-new install, unless
        // the sandboxed 1.0.0 left settings to bring over.
        var newInstall = SettingsSync.domainIsEmpty()
        if SandboxMigration.run() { newInstall = false }
        Diagnostics.note("launch \(AppInfo.displayVersion) from \(Bundle.main.bundlePath)")
        AppAppearance.start()
        NSApp.mainMenu = makeMainMenu()
        statusItem = StatusItemController(model: model)
        AppPresence.followWindows()
        AppPresence.applyDock()
        listenForDebugCommands()

        MeasuredApps.shared.start()
        FrontTimeTracker.shared.start()
        #if !APPSTORE
        AudibleSource.shared.start()
        #endif
        AppleMusicSource.shared.start()
        Task { await model.refresh() }

        // An automatic update must not restart HabitLens while it's reading an app's files or
        // waiting for the person to pick some.
        AutoUpdater.shared.appBusyReason = {
            if MeasuredApps.shared.status.values.contains(where: \.counting) { return "HabitLens is counting" }
            if NSApp.modalWindow != nil { return "a HabitLens dialog is open" }
            return nil
        }
        SettingsSync.shared.onApply = { [model] in
            AppSettings.shared.reload()
            MeasuredApps.shared.reloadSyncedChoices()
            FrontTimeTracker.shared.reloadSyncedChoices()
            model.reloadFactors()
            MenuHub.shared.reload()
        }
        if newInstall { SettingsSync.shared.adoptOnNewInstall() }
        SettingsSync.shared.start()
        AutoUpdater.shared.start(newInstall: newInstall)

        // Opened at login ("Open HabitLens at login, hidden"): count without a window.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !atLogin { MainWindow.shared.show() }
        // Notice the agent starting or stopping, so only one of the two counts.
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            Task { @MainActor in CountingMode.shared.refresh() }
        }
    }

    // MARK: Menus

    /// About, Check for Updates…, Our other apps…, Settings…, Hide and Quit; Edit for the
    /// Settings fields; Window; Help with ⌘? and the website.
    private func makeMainMenu() -> NSMenu {
        let mainMenu = AppPresence.mainMenu(appName: "HabitLens", settingsTitle: "Settings…",
                                            target: self, settings: #selector(showSettings))
        // Right below About in the app menu.
        let appMenu = mainMenu.items.first?.submenu
        #if APPSTORE
        let otherAppsIndex = 1
        #else
        let updates = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        updates.target = self
        appMenu?.insertItem(updates, at: 1)
        let otherAppsIndex = 2
        #endif
        let otherApps = NSMenuItem(title: "Our other apps…", action: #selector(showOtherApps), keyEquivalent: "")
        otherApps.target = self
        appMenu?.insertItem(otherApps, at: otherAppsIndex)

        // Edit, so ⌘C, ⌘V and ⌘A work in text fields.
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        mainMenu.insertItem(editItem, at: 1)

        // The window back, from the Window menu.
        if let windowMenu = NSApp.windowsMenu {
            windowMenu.addItem(.separator())
            let open = NSMenuItem(title: "HabitLens", action: #selector(showMainWindow), keyEquivalent: "0")
            open.target = self
            windowMenu.addItem(open)
        }

        // Help menu, with the standard ⌘? (macOS adds its search field).
        let helpItem = NSMenuItem()
        let help = NSMenu(title: "Help")
        let helpOpen = NSMenuItem(title: "HabitLens Help", action: #selector(showHelp), keyEquivalent: "?")
        helpOpen.target = self
        help.addItem(helpOpen)
        let website = NSMenuItem(title: "HabitLens Website", action: #selector(showWebsite), keyEquivalent: "")
        website.target = self
        help.addItem(website)
        helpItem.submenu = help
        mainMenu.addItem(helpItem)
        NSApp.helpMenu = help
        return mainMenu
    }

    // MARK: App events

    /// Quitting asks first while "Ask before quitting" is on — not when macOS is logging out,
    /// restarting or shutting down, and not when HabitLens quits itself to install an update.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let systemQuit = NSAppleEventManager.shared().currentAppleEvent?
            .attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
        guard AppSettings.shared.confirmQuit, !QuitConfirmation.confirmed, !systemQuit else { return .terminateNow }

        // Without a Dock icon the app must be a regular one for the alert to come to the front;
        // the old policy goes back a runloop turn later, once the alert is gone.
        let previousPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.regular)
        defer { DispatchQueue.main.async { NSApp.setActivationPolicy(previousPolicy) } }

        let alert = NSAlert()
        alert.messageText = "Quit HabitLens?"
        alert.informativeText = "Timed apps and meetings stop being counted, and measured apps stop updating, until you open HabitLens again. Closing the window keeps it counting."
        // Quit has no key, so Return does nothing: quitting takes a click, never a stray keystroke.
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit").keyEquivalent = ""
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don't ask again"
        alert.layout()
        NSApp.activate(ignoringOtherApps: true)
        alert.window.makeKeyAndOrderFront(nil)

        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        if alert.suppressionButton?.state == .on { AppSettings.shared.confirmQuit = false }
        return .terminateNow
    }

    /// Closing the window keeps HabitLens running, so it keeps counting.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// The Dock icon's right-click menu, when "Show in Dock" is on.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        AppPresence.dockMenu(title: "Settings…", target: self, action: #selector(showSettings))
    }

    /// Clicking the Dock icon, or opening the app again from Applications or Spotlight,
    /// brings the window back — the way back when both icons are hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { MainWindow.shared.show() }
        return true
    }

    @objc func showSettings() { SettingsWindow.shared.show() }
    @objc func showMainWindow() { MainWindow.shared.show() }
    @objc func showHelp() { HelpWindow.shared.show() }
    @objc func checkForUpdates() { UpdateController.checkForUpdates() }
    @objc func showWebsite() { AppLinks.openWebsite() }

    /// The app menu's About item (`AppPresence.mainMenu`).
    @objc func showAbout() { AppInfo.showAbout() }

    /// The developer's site, which lists every app.
    @objc func showOtherApps() { AppLinks.openOtherApps() }

    // MARK: Debugging

    /// Development affordance, only with HABITLENS_DEBUG=1. A distributed notification
    /// `com.smanke.HabitLensMac.debug` whose object is a command runs it in the running app;
    /// results go to ~/Library/Logs/HabitLens.log. Commands: `show:settings|help|about|main|<tab>`,
    /// `help:<topic>`, `sync:on|off`.
    private func listenForDebugCommands() {
        guard Diagnostics.isEnabled else { return }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.smanke.HabitLensMac.debug"), object: nil, queue: .main
        ) { note in
            let command = note.object as? String ?? ""
            MainActor.assumeIsolated { [weak self] in self?.runDebugCommand(command) }
        }
        Diagnostics.note("debug commands on")
    }

    private func runDebugCommand(_ command: String) {
        let parts = command.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return Diagnostics.note("debug: bad command \(command)") }
        switch (parts[0], parts[1]) {
        case ("show", "settings"): SettingsWindow.shared.show()
        case ("show", "help"): HelpWindow.shared.show()
        case ("show", "about"): AppInfo.showAbout()
        case ("show", "main"): MainWindow.shared.show()
        case ("help", let topic): HelpWindow.shared.show(topic: topic)
        case ("show", let tab): SettingsWindow.shared.show(tab: tab)
        case ("sync", "on"): SettingsSync.shared.isEnabled = true
        case ("sync", "off"): SettingsSync.shared.isEnabled = false
        default: Diagnostics.note("debug: unknown command \(command)")
        }
    }
}
