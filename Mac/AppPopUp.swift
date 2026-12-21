import AppKit
import SwiftUI

/// App icons for menus that list apps, so a long list is easy to scan. The real app's icon
/// when it's installed on this Mac; otherwise the app's symbol in its own color.
@MainActor
enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    /// App names to look for, per app key. Apps not listed are looked for by their own name.
    private static let names: [String: [String]] = [
        "m3Distance": ["M3 Tracker"], "m3Clicks": ["M3 Tracker"], "m3Keystrokes": ["M3 Tracker"],
        "chrome": ["Google Chrome"], "chromeSites": ["Google Chrome"], "safariSites": ["Safari"],
        "zoom": ["zoom.us"], "audible": ["Audible", "Books"], "audibleBooks": ["Audible", "Books"],
        "steps": ["Health", "Fitness"],
        "musicMinutes": ["Music"], "musicSongs": ["Music"], "musicArtists": ["Music"],
    ]
    private static let folders = [
        "/Applications", "/System/Applications", "/Applications/Utilities",
        NSHomeDirectory() + "/Applications", "/System/Volumes/Preboot/Cryptexes/App/System/Applications",
    ]

    static func icon(_ app: HabitApp) -> NSImage {
        if let cached = cache[app.rawValue] { return cached }
        let fm = FileManager.default
        var found: NSImage?
        search: for name in names[app.rawValue] ?? [app.name] {
            for folder in folders where fm.fileExists(atPath: "\(folder)/\(name).app") {
                found = NSWorkspace.shared.icon(forFile: "\(folder)/\(name).app")
                break search
            }
        }
        let image = found ?? symbol(app)
        cache[app.rawValue] = image
        return image
    }

    private static func symbol(_ app: HabitApp) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: NSFont.menuFont(ofSize: 0).pointSize, weight: .regular)
            .applying(.init(paletteColors: [NSColor(app.color)]))
        return NSImage(systemSymbolName: app.symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config)
            ?? NSImage(size: NSSize(width: 16, height: 16))
    }
}

/// A pop-up menu of apps with their icons. SwiftUI's Picker can't show them: macOS 27 draws
/// no menu item images, so each icon goes in the item's title (MenuIcon.swift).
struct AppPopUp: NSViewRepresentable {
    /// Items in order; a nil app is an "All apps" style item with no icon.
    var items: [(id: String?, title: String, app: HabitApp?)]
    @Binding var selection: String?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.target = context.coordinator
        button.action = #selector(Coordinator.picked(_:))
        // Shrinks in a narrow window instead of pushing the card wider.
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        (button.cell as? NSPopUpButtonCell)?.lineBreakMode = .byTruncatingTail
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        let key = items.map { $0.id ?? "∅" }
        if context.coordinator.shownKey != key {
            context.coordinator.shownKey = key
            let menu = NSMenu()
            for item in items {
                let menuItem = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
                if let app = item.app { menuItem.showIcon(AppIcons.icon(app)) }
                menu.addItem(menuItem)
            }
            button.menu = menu
        }
        let index = items.firstIndex { $0.id == selection } ?? 0
        if button.indexOfSelectedItem != index { button.selectItem(at: index) }
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: AppPopUp?
        var shownKey: [String] = []
        @objc func picked(_ sender: NSPopUpButton) {
            guard let parent, parent.items.indices.contains(sender.indexOfSelectedItem) else { return }
            parent.selection = parent.items[sender.indexOfSelectedItem].id
        }
    }
}
