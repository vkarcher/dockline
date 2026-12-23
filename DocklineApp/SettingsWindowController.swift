import AppKit
import DocklineKit
import SwiftUI

enum SettingsTab: Int, CaseIterable {
    case general, widgets, batteries

    var title: String {
        switch self {
        case .general: String(localized: "Général")
        case .widgets: String(localized: "Widgets")
        case .batteries: String(localized: "Batteries")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .widgets: "widget.small"
        case .batteries: "battery.75percent"
        }
    }
}

/// The window is dropped when closed, so nothing of the settings runs without it.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let widgets: DockWidgets
    private var window: NSWindow?
    private weak var tabs: NSTabViewController?

    init(widgets: DockWidgets) { self.widgets = widgets }

    func windowWillClose(_ notification: Notification) { window = nil }

    func show(_ tab: SettingsTab) {
        if window == nil { open() }
        tabs?.selectedTabViewItemIndex = tab.rawValue
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        // macOS may refuse the activation of an app without a Dock icon: the window would open behind the frontmost app.
        window?.orderFrontRegardless()
    }

    private func open() {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        for tab in SettingsTab.allCases {
            let host = NSHostingController(rootView: SettingsPage(tab: tab, widgets: widgets).frame(width: 600, height: 620))
            host.title = tab.title
            let item = NSTabViewItem(viewController: host)
            item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        (self.window, self.tabs) = (window, tabs)
    }
}
