import AppKit
import Foundation
import QuotaCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var pendingDestination: GlanceDestination?
    private let store = AppStore()
    private var panelController: PanelController?
    private var statusBarController: StatusBarController?
    private var detailWindowController: DetailWindowController?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var defaultObservers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        HoverCardPresenter.shared.localeProvider = { [weak self] in
            self?.store.locale ?? .current
        }
        store.onLanguageDidChange = { [weak self] in
            self?.handleLanguageDidChange()
        }
        NSApp.mainMenu = buildMinimalMainMenu()

        let panelController = PanelController(store: store)
        let statusBarController = StatusBarController(store: store, panelController: panelController)
        let detailWindowController = DetailWindowController(store: store)

        panelController.statusItemButtonProvider = { [weak statusBarController] in
            statusBarController?.button
        }
        panelController.moreMenuProvider = { [weak statusBarController] in
            statusBarController?.buildPanelMoreMenu()
        }

        store.onOpenDetailWindow = { [weak self] item in
            self?.openDetailWindow(selecting: item)
        }
        store.onDetailSidebarDidChange = { [weak self] in
            self?.detailWindowController?.refreshLocalization()
        }
        store.isDetailWindowVisibleProvider = { [weak detailWindowController] in
            detailWindowController?.isWindowVisible ?? false
        }

        self.panelController = panelController
        self.statusBarController = statusBarController
        self.detailWindowController = detailWindowController

        registerSystemObservers()
        store.start()
        if let pendingDestination { navigate(to: pendingDestination) }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let destination = urls.compactMap(GlanceDestination.init(url:)).first {
            navigate(to: destination)
        }
    }

    private func navigate(to destination: GlanceDestination) {
        guard let panelController else {
            pendingDestination = destination
            return
        }
        pendingDestination = nil
        if !store.isPanelVisible { panelController.present() }
        if destination == .quota {
            store.selectTab(.quota)
        } else {
            store.selectUsageRange(destination == .week ? .sevenDays : .today)
            store.selectTab(.usage)
        }
    }

    @objc private func openDetailWindow(_ sender: Any?) {
        openDetailWindow(selecting: nil)
    }

    @objc private func openDetailSettings(_ sender: Any?) {
        openDetailWindow(selecting: .settings)
    }

    private func openDetailWindow(selecting item: DetailSidebarItem?) {
        panelController?.dismiss(animated: false)
        detailWindowController?.show(selecting: item)
    }

    @objc private func selectDetailSidebarSection(_ sender: NSMenuItem) {
        let items = DetailSidebarItem.allCases
        guard sender.tag >= 0 && sender.tag < items.count else { return }
        let selected = items[sender.tag]
        let target: DetailSidebarItem = store.isSidebarItemVisible(selected) ? selected : .overview
        panelController?.dismiss(animated: false)
        detailWindowController?.show(selecting: target)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let sections = DetailSidebarItem.allCases
        for row in menu.items where row.action == #selector(selectDetailSidebarSection(_:)) {
            guard sections.indices.contains(row.tag) else { continue }
            row.isHidden = !store.isSidebarItemVisible(sections[row.tag])
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(selectDetailSidebarSection(_:)) {
            let items = DetailSidebarItem.allCases
            guard menuItem.tag >= 0 && menuItem.tag < items.count else { return false }
            return store.isSidebarItemVisible(items[menuItem.tag])
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stop()
        let workspaceNC = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            workspaceNC.removeObserver(observer)
        }
        for observer in defaultObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        defaultObservers.removeAll()
    }

    private func registerSystemObservers() {
        let workspaceNC = NSWorkspace.shared.notificationCenter

        workspaceObservers.append(
            workspaceNC.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.store.handleSystemWillSleep()
                }
            }
        )

        workspaceObservers.append(
            workspaceNC.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.store.handleSystemWake()
                }
            }
        )

        workspaceObservers.append(
            workspaceNC.addObserver(
                forName: NSWorkspace.screensDidSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.store.setScreenAsleep(true)
                }
            }
        )

        workspaceObservers.append(
            workspaceNC.addObserver(
                forName: NSWorkspace.screensDidWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.store.setScreenAsleep(false)
                }
            }
        )

        workspaceObservers.append(
            workspaceNC.addObserver(
                forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.store.refreshAccessibilityFlags()
                }
            }
        )

        defaultObservers.append(
            NotificationCenter.default.addObserver(
                forName: Notification.Name.NSProcessInfoPowerStateDidChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.store.updatePowerCondition()
                }
            }
        )

        defaultObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSNotification.Name.NSSystemTimeZoneDidChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.store.handleSystemTimeZoneDidChange()
                }
            }
        )

        defaultObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSLocale.currentLocaleDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.store.syncSystemLocaleChange()
                }
            }
        )
    }

    private func handleLanguageDidChange() {
        NSApp.mainMenu = buildMinimalMainMenu()
        statusBarController?.refreshLocalization()
        detailWindowController?.refreshLocalization()
        HoverCardPresenter.shared.refreshIfVisible()
    }

    private func buildMinimalMainMenu() -> NSMenu {
        let languageCode = store.resolvedLanguageCode
        func l(_ key: String) -> String {
            AppLocalization.string(key, bundle: .module, languageCode: languageCode)
        }

        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Quota")
        let settingsMenuItem = NSMenuItem(
            title: l("menu.app.settings"),
            action: #selector(openDetailSettings(_:)),
            keyEquivalent: ","
        )
        settingsMenuItem.keyEquivalentModifierMask = [.command]
        settingsMenuItem.target = self
        appMenu.addItem(settingsMenuItem)
        appMenu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: l("menu.app.quit"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = [.command]
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: l("menu.edit.title"))
        let editCutMenuItem = NSMenuItem(
            title: l("menu.edit.cut"),
            action: #selector(NSText.cut(_:)),
            keyEquivalent: "x"
        )
        editCutMenuItem.keyEquivalentModifierMask = [.command]
        let editCopyMenuItem = NSMenuItem(
            title: l("menu.edit.copy"),
            action: #selector(NSText.copy(_:)),
            keyEquivalent: "c"
        )
        editCopyMenuItem.keyEquivalentModifierMask = [.command]
        let editPasteMenuItem = NSMenuItem(
            title: l("menu.edit.paste"),
            action: #selector(NSText.paste(_:)),
            keyEquivalent: "v"
        )
        editPasteMenuItem.keyEquivalentModifierMask = [.command]
        let editSelectAllMenuItem = NSMenuItem(
            title: l("menu.edit.select_all"),
            action: #selector(NSText.selectAll(_:)),
            keyEquivalent: "a"
        )
        editSelectAllMenuItem.keyEquivalentModifierMask = [.command]
        editMenu.addItem(editCutMenuItem)
        editMenu.addItem(editCopyMenuItem)
        editMenu.addItem(editPasteMenuItem)
        editMenu.addItem(editSelectAllMenuItem)
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: l("menu.window.title"))
        let detailMenuItem = NSMenuItem(
            title: l("menu.window.open_details"),
            action: #selector(openDetailWindow(_:)),
            keyEquivalent: ""
        )
        detailMenuItem.target = self
        windowMenu.addItem(detailMenuItem)
        windowMenu.addItem(NSMenuItem.separator())
        windowMenu.delegate = self
        let shortcuts: [DetailSidebarItem] = [.overview, .ocx, .codex, .claude, .antigravity, .cursor, .diagnostics]
        for (idx, item) in DetailSidebarItem.allCases.enumerated() {
            guard item != .settings else { continue }
            let sectionItem = NSMenuItem(
                title: item.displayTitle(locale: Locale(identifier: languageCode)),
                action: #selector(selectDetailSidebarSection(_:)),
                keyEquivalent: shortcuts.firstIndex(of: item).map { String($0 + 1) } ?? ""
            )
            sectionItem.keyEquivalentModifierMask = [.command]
            sectionItem.tag = idx
            sectionItem.target = self
            windowMenu.addItem(sectionItem)
        }
        windowMenu.addItem(NSMenuItem.separator())
        let closeItem = NSMenuItem(
            title: l("menu.window.close"),
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        closeItem.keyEquivalentModifierMask = [.command]
        windowMenu.addItem(closeItem)
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        return mainMenu
    }
}
