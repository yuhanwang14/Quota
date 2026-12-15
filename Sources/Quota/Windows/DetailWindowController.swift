import AppKit
import Darwin
import SwiftUI

@MainActor
final class DetailWindowController: NSObject, NSWindowDelegate {
    private static let defaultSize = NSSize(width: 1000, height: 680)
    private static let minSize = NSSize(width: 720, height: 500)

    private let store: AppStore
    private var window: NSWindow?
    private var savedFrame: NSRect?

    init(store: AppStore) {
        self.store = store
        super.init()
    }

    var isWindowVisible: Bool {
        window?.isVisible == true
    }

    func show(selecting item: DetailSidebarItem? = nil) {
        if let item {
            store.selectedDetailSidebar = item
        } else if window == nil, store.selectedDetailSidebar == .settings {
            store.selectedDetailSidebar = .overview
        }

        if let existing = window {
            refreshLocalization()
            NSApp.activate()
            existing.makeKeyAndOrderFront(nil)
            store.onDetailWindowOpened()
            return
        }

        let contentRect = NSRect(origin: .zero, size: Self.defaultSize)
        let newWindow = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        newWindow.title = windowTitle()
        newWindow.titleVisibility = .hidden
        newWindow.toolbarStyle = .unified
        newWindow.minSize = Self.minSize
        newWindow.isReleasedWhenClosed = false
        newWindow.tabbingMode = .disallowed
        newWindow.delegate = self

        let hosting = NSHostingController(rootView: LocalizedRootView(store: store) { DetailWindowRootView(store: self.store) })
        hosting.sizingOptions = []
        newWindow.contentViewController = hosting

        if let savedFrame {
            newWindow.setFrame(savedFrame, display: false)
        } else {
            newWindow.setFrame(NSRect(origin: .zero, size: Self.defaultSize), display: false)
            newWindow.center()
        }

        self.window = newWindow
        NSApp.activate()
        newWindow.makeKeyAndOrderFront(nil)
        store.onDetailWindowOpened()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if store.selectedDetailSidebar == .settings {
            store.refreshLaunchAtLoginStatus()
            store.refreshUpdateEligibility()
        }
    }

    func windowWillClose(_ notification: Notification) {
        HoverCardPresenter.shared.hide()
        if let closingWindow = notification.object as? NSWindow {
            savedFrame = closingWindow.frame
            closingWindow.orderOut(nil)
            closingWindow.contentViewController = nil
            closingWindow.contentView = nil
            closingWindow.delegate = nil
        }
        window = nil
        store.onDetailWindowClosed()
        DispatchQueue.main.async {
            Darwin.malloc_zone_pressure_relief(nil, 0)
        }
    }

    func refreshLocalization() {
        window?.title = windowTitle()
    }

    private func windowTitle() -> String {
        QuotaL10n.format(
            "window.detail.title_format",
            locale: store.locale,
            store.selectedDetailSidebar.displayTitle(locale: store.locale)
        )
    }
}
