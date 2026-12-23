import AppKit
import Foundation
import Observation
import QuotaCore
import SwiftUI

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let store: AppStore
    private let panelController: PanelController
    private let statusItem: NSStatusItem
    private var tooltipTask: Task<Void, Never>?
    private let statusHoverID = UUID()

    var button: NSStatusBarButton? {
        statusItem.button
    }

    init(store: AppStore, panelController: PanelController) {
        self.store = store
        self.panelController = panelController
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        configureButton()
        render()

        self.tooltipTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60), tolerance: .seconds(15))
                guard !Task.isCancelled else { break }
                self?.updateTooltipOnly()
            }
        }
    }

    deinit {
        tooltipTask?.cancel()
    }

    private let statusItemFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
        button.font = statusItemFont
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.target = self
        button.action = #selector(handleStatusButtonClick(_:))
        button.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) {
        guard let button = statusItem.button else { return }
        HoverCardPresenter.shared.hoverBegan(ownerID: statusHoverID, anchor: button) { [weak self] in
            self.map { AnyView(TooltipCardView(text: $0.statusCardText())) }
        }
    }

    @objc(mouseExited:) func mouseExited(with event: NSEvent) {
        HoverCardPresenter.shared.hoverEnded(ownerID: statusHoverID)
    }

    private var otherFocusedAccounts: [QuotaAccount] {
        let ids = store.focusStatus.resolvedPinnedIDs
        return FocusAggregator.visibleQuotaAccounts(store.snapshot.allQuotaAccounts).filter {
            ids.contains($0.id) && MenuBarIconRenderer.ringLabel(for: $0) == nil
        }
    }

    private func statusCardText() -> String {
        let locale = store.locale
        return MenuBarIconRenderer.statusCardText(
            content: store.menuBarContent(),
            backupHints: store.focusStatus.localizedBackupHints(locale: locale),
            otherAccounts: otherFocusedAccounts,
            updatedAt: store.snapshot.lastQuotaUpdatedAt,
            locale: locale
        )
    }

    func render() {
        withObservationTracking {
            renderCurrentState()
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.render()
            }
        }
    }

    private func renderCurrentState() {
        guard let button = statusItem.button else { return }
        let content = store.menuBarContent()
        let mode = store.preferences.menuBarMode
        button.image = MenuBarIconRenderer.image(for: mode, content: content)
        button.title = MenuBarIconRenderer.title(for: mode, content: content)
        updateTooltipAndAccessibility(
            button: button,
            content: content,
            focus: store.focusStatus
        )
    }

    private func l(_ key: String) -> String {
        AppLocalization.string(key, bundle: .module, languageCode: store.resolvedLanguageCode)
    }

    func refreshLocalization() {
        updateTooltipOnly()
        if let menu = statusItem.menu {
            let rebuilt = buildActionMenu()
            for item in menu.items {
                menu.removeItem(item)
            }
            for item in rebuilt.items {
                rebuilt.removeItem(item)
                menu.addItem(item)
            }
        }
    }

    private func updateTooltipOnly() {
        guard let button = statusItem.button else { return }
        updateTooltipAndAccessibility(
            button: button,
            content: store.menuBarContent(),
            focus: store.focusStatus
        )
    }

    private func updateTooltipAndAccessibility(
        button: NSStatusBarButton,
        content: MenuBarContent,
        focus: FocusStatus
    ) {
        let locale = store.locale
        let summary = MenuBarIconRenderer.accessibilityValue(
            content: content,
            focus: focus,
            otherAccounts: otherFocusedAccounts,
            updatedAt: store.snapshot.lastQuotaUpdatedAt,
            locale: locale
        )
        button.setAccessibilityLabel(l("status_bar.accessibility.label"))
        button.setAccessibilityValue(summary)
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        HoverCardPresenter.shared.hide()
        let event = NSApp.currentEvent
        let isContextClick = event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)

        if isContextClick {
            panelController.dismiss(animated: false)
            presentContextMenu()
        } else {
            panelController.toggle()
        }
    }

    private func presentContextMenu() {
        let menu = buildActionMenu()
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
    }

    func buildActionMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let languageCode = store.resolvedLanguageCode

        let refreshItem = NSMenuItem(
            title: AppLocalization.string("menu.status.refresh_now", bundle: .module, languageCode: languageCode),
            action: #selector(triggerNormalRefresh(_:)),
            keyEquivalent: "r"
        )
        refreshItem.keyEquivalentModifierMask = [.command]
        refreshItem.target = self
        menu.addItem(refreshItem)

        let cooldown = store.snapshot.deepProbeCooldownRemaining()
        let deepTitle: String
        if cooldown > 0 {
            let remaining = max(0, SaturatingMath.clampedInt(from: ceil(max(0, cooldown))))
            deepTitle = AppLocalization.format(
                "menu.status.deep_probe_cooldown",
                bundle: .module,
                languageCode: languageCode,
                Int64(remaining)
            )
        } else {
            deepTitle = AppLocalization.string("menu.status.deep_probe", bundle: .module, languageCode: languageCode)
        }
        let deepItem = NSMenuItem(
            title: deepTitle,
            action: #selector(triggerDeepRefresh(_:)),
            keyEquivalent: "r"
        )
        deepItem.keyEquivalentModifierMask = [.option, .command]
        deepItem.target = self
        deepItem.isEnabled = cooldown <= 0
        menu.addItem(deepItem)

        menu.addItem(NSMenuItem.separator())

        menu.addItem(settingsMenuItem())

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: AppLocalization.string("menu.status.quit", bundle: .module, languageCode: languageCode),
            action: #selector(quitApp(_:)),
            keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    private func settingsMenuItem() -> NSMenuItem {
        let item = NSMenuItem(
            title: l("menu.app.settings"),
            action: #selector(openDetailSettings(_:)),
            keyEquivalent: ","
        )
        item.keyEquivalentModifierMask = [.command]
        item.target = self
        return item
    }

    func buildPanelMoreMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let languageCode = store.resolvedLanguageCode

        let cooldown = store.snapshot.deepProbeCooldownRemaining()
        let deepTitle: String
        if cooldown > 0 {
            let remaining = max(0, SaturatingMath.clampedInt(from: ceil(max(0, cooldown))))
            deepTitle = QuotaL10n.format(
                "menu.status.deep_probe_cooldown",
                languageCode: languageCode,
                Int64(remaining)
            )
        } else {
            deepTitle = QuotaL10n.string("menu.status.deep_probe", languageCode: languageCode)
        }
        let deepItem = NSMenuItem(
            title: deepTitle,
            action: #selector(triggerDeepRefresh(_:)),
            keyEquivalent: "r"
        )
        deepItem.keyEquivalentModifierMask = [.option, .command]
        deepItem.target = self
        deepItem.isEnabled = cooldown <= 0
        menu.addItem(deepItem)

        menu.addItem(NSMenuItem.separator())

        menu.addItem(settingsMenuItem())

        let checkUpdatesItem = NSMenuItem(
            title: QuotaL10n.string("menu.panel.check_for_updates", languageCode: languageCode),
            action: #selector(checkForUpdates(_:)),
            keyEquivalent: ""
        )
        checkUpdatesItem.target = self
        menu.addItem(checkUpdatesItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: QuotaL10n.string("menu.status.quit", languageCode: languageCode),
            action: #selector(quitApp(_:)),
            keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func triggerNormalRefresh(_ sender: Any?) {
        store.refreshNow(deepProbe: false)
    }

    @objc private func triggerDeepRefresh(_ sender: Any?) {
        store.refreshNow(deepProbe: true)
    }

    @objc private func openDetailSettings(_ sender: Any?) {
        panelController.dismiss(animated: false)
        store.openDetailWindow(selecting: .settings)
    }

    @objc private func checkForUpdates(_ sender: Any?) {
        panelController.dismiss(animated: false)
        store.openDetailWindow(selecting: .settings)
        store.checkForUpdatesManually()
    }

    @objc private func quitApp(_ sender: Any?) {
        NSApp.terminate(nil)
    }
}
