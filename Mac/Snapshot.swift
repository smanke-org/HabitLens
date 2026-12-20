import SwiftUI
import AppKit

/// Snapshot mode, for checking the layout without capturing the screen. Each picture is drawn
/// from HabitLens's own window (`cacheDisplay`), never taken from the screen.
///
///     HabitLens --snapshot <path.png> [light|dark]     the main window
///     HabitLens --snapshot-pages <folder> [pages]      every page, light and dark
///
/// `--snapshot-pages` writes `<page>-light.png` and `<page>-dark.png` for `main`,
/// `settings-<tab>` (each Settings tab, lowercased), `help-<topic>`, `about` and
/// `update-prompt`, plus `checks.txt`; `pages` is an optional comma-separated subset.
/// Nothing else starts: no counting, sync, updates or settings migration.
@MainActor
enum Snapshot {
    static func runIfAsked() -> Bool {
        let args = CommandLine.arguments
        // `--snapshot-menu-icon <png>`: the menu bar icon at 8x.
        if let i = args.firstIndex(of: "--snapshot-menu-icon"), i + 1 < args.count {
            let icon = MenuBarIcon.weekStrip()
            let big = NSImage(size: NSSize(width: 144, height: 144), flipped: false) { r in
                NSColor.white.setFill(); r.fill(); icon.draw(in: r); return true
            }
            if let tiff = big.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: args[i + 1]))
            }
            exit(0)
        }
        // `--snapshot-app-icons <png>`: the app menu's items as drawn, to check their icons.
        if let i = args.firstIndex(of: "--snapshot-app-icons"), i + 1 < args.count {
            let apps = HabitApp.alphabetical
            let rowHeight: CGFloat = 24
            let image = NSImage(size: NSSize(width: 260, height: rowHeight * CGFloat(apps.count) + 8), flipped: true) { rect in
                NSColor.white.setFill(); rect.fill()
                for (n, app) in apps.enumerated() {
                    let item = NSMenuItem(title: app.name, action: nil, keyEquivalent: "").showIcon(AppIcons.icon(app))
                    item.attributedTitle?.draw(at: NSPoint(x: 8, y: 4 + CGFloat(n) * rowHeight))
                }
                return true
            }
            if let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: args[i + 1]))
            }
            exit(0)
        }
        // `--snapshot-charts <folder>`: every chart at the Charts widget's large size.
        if let i = args.firstIndex(of: "--snapshot-charts"), i + 1 < args.count {
            let folder = URL(fileURLWithPath: args[i + 1], isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let snap = HabitStore.load()
            for kind in ChartKind.allCases {
                let app: HabitApp? = kind.allowsAllApps ? nil : snap.activeApps.first
                let other = kind == .compare ? snap.activeApps.first { $0 != app } : nil
                let view = VStack(alignment: .leading, spacing: 6) {
                    Label(kind.name, systemImage: kind.symbol).font(.headline)
                    ChartContent(kind: kind, app: app, other: other, days: 91, snapshot: snap, deviceID: nil, fill: true, rowLimit: 9)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Text(ChartContent.caption(kind: kind, app: app, days: 91)).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
                .padding(16).frame(width: 344, height: 344).background(Color(white: 0.95))
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: folder.appending(path: "\(kind.rawValue).png"))
                }
            }
            exit(0)
        }
        var jobs: [(page: String, url: URL, appearances: [(String, NSAppearance.Name)])] = []
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let dark = args.dropFirst(i + 2).first == "dark"
            jobs = [(args.contains("--full") ? "main-full" : "main", URL(fileURLWithPath: args[i + 1]), [(dark ? "dark" : "light", dark ? .darkAqua : .aqua)])]
        } else if let i = args.firstIndex(of: "--snapshot-pages"), i + 1 < args.count {
            let folder = URL(fileURLWithPath: args[i + 1], isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let wanted = args.dropFirst(i + 2).first.map { Set($0.split(separator: ",").map(String.init)) }
            for page in pages where wanted?.contains(page) ?? true {
                jobs.append((page, folder, [("light", .aqua), ("dark", .darkAqua)]))
            }
        } else {
            return false
        }
        // Windows remember their frames; a snapshot run leaves no trace of that in the settings.
        let keysBefore = Set(UserDefaults.standard.dictionaryRepresentation().keys)
        // Menus for the checks, without starting anything.
        NSApp.mainMenu = AppPresence.mainMenu(appName: "HabitLens", settingsTitle: "Settings…",
                                              target: NSApp, settings: #selector(NSApplication.terminate(_:)))
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            for job in jobs {
                for (suffix, appearance) in job.appearances {
                    NSApp.appearance = NSAppearance(named: appearance)
                    guard let window = await render(job.page) else { continue }
                    let url = job.url.hasDirectoryPath ? job.url.appending(path: "\(job.page)-\(suffix).png") : job.url
                    write(window, to: url)
                }
            }
            if let i = args.firstIndex(of: "--snapshot-pages") {
                let folder = URL(fileURLWithPath: args[i + 1], isDirectory: true)
                try? checks().write(to: folder.appending(path: "checks.txt"), atomically: true, encoding: .utf8)
            }
            for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("NSWindow Frame") && !keysBefore.contains(key) {
                UserDefaults.standard.removeObject(forKey: key)
            }
            UserDefaults.standard.synchronize()
            exit(0)
        }
        return true
    }

    static var pages: [String] {
        ["main", "settings-general", "settings-apps"] + Help.topics.map { "help-\($0.id)" } + ["about", "update-prompt"]
    }

    /// What the pictures can't show: each Settings pane's ? button opens a Help page that exists.
    private static func checks() -> String {
        var lines: [String] = []
        if let tabs = SettingsWindow.shared.debugWindow?.contentViewController as? SettingsTabs {
            lines.append("settings tabs: " + tabs.tabViewItems.map(\.label).joined(separator: ", "))
            for item in tabs.tabViewItems {
                HelpButton(topic: Help.topic(forSettingsTab: item.label)).makeCoordinator().open()
                let opened = HelpWindow.shared.state.selection ?? "-"
                let exists = Help.topics.contains { $0.id == opened }
                lines.append("help button \(item.label) → \(opened) \(exists ? "ok" : "MISSING")")
            }
        }
        lines.append("synced keys: " + (SettingsSync.keys + SettingsSync.groupKeys).joined(separator: ", "))
        return lines.joined(separator: "\n") + "\n"
    }

    /// Shows a page and returns the window to draw once it has drawn.
    private static func render(_ page: String) async -> NSWindow? {
        if page == "main-full" {
            // The whole scrolling page, charts included, in one tall picture.
            // A borderless window isn't held to the screen's height.
            let host = NSHostingView(rootView: MacContentView().environment(MainWindow.shared.model))
            let width = Double(ProcessInfo.processInfo.environment["HL_SNAPSHOT_WIDTH"] ?? "") ?? 754
            let w = NSWindow(contentRect: NSRect(x: -4000, y: 0, width: width, height: 2600), styleMask: [.borderless], backing: .buffered, defer: false)
            w.contentView = host
            w.orderFrontRegardless()
            w.setFrame(NSRect(x: -4000, y: 0, width: width, height: 2600), display: true)
            try? await Task.sleep(for: .milliseconds(1500))
            return w
        }
        if page == "main" {
            MainWindow.shared.show()
            try? await Task.sleep(for: .milliseconds(600))
            return MainWindow.shared.window
        }
        if page.hasPrefix("settings-") {
            let tab = page.dropFirst("settings-".count).capitalized
            SettingsWindow.shared.show(tab: tab)
            // The tab view resizes the window a beat after the switch; fit it now, so the
            // picture is the pane's own size and not the last pane's.
            (SettingsWindow.shared.debugWindow?.contentViewController as? SettingsTabs)?.refit()
            try? await Task.sleep(for: .milliseconds(600))
            return SettingsWindow.shared.debugWindow
        }
        if page.hasPrefix("help-") {
            HelpWindow.shared.show(topic: String(page.dropFirst("help-".count)))
            try? await Task.sleep(for: .milliseconds(500))
            return HelpWindow.shared.window
        }
        if page == "about" {
            AppInfo.showAbout()
            // The release notes come from GitHub.
            try? await Task.sleep(for: .seconds(3))
            return AboutWindow.shared.debugWindow
        }
        if page == "update-prompt" {
            let alert = UpdateController.makeConfirmAlert(
                newVersion: "9.9.9", current: AppInfo.version,
                notes: [ReleaseNotes.Entry(version: "9.9.9", notes: "- An example note\n- Another one", isNew: true)])
            alert.layout()
            alert.window.orderFrontRegardless()
            try? await Task.sleep(for: .milliseconds(500))
            return alert.window
        }
        return nil
    }

    private static func write(_ window: NSWindow, to url: URL) {
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
