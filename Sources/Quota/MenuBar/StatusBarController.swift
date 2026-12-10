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

    private func statusCardText() -> String {
        let content = store.menuBarContent()
        let direction = store.preferences.displayDirection
        var lines = [direction == .remaining ? "AI 额度剩余（按套餐容量加权）" : "AI 额度已用（按套餐容量加权）"]
        for provider in MenuBarIconRenderer.providerGroups {
            lines.append("\(provider.label)：\(MetricFormatters.formatPercent(content.providerFractions[provider.group]))")
        }
        lines.append("三家平均：\(MetricFormatters.formatPercent(content.averageFraction))")
        if let todayTokens = content.todayTokens {
            lines.append("今日 token：\(MetricFormatters.formatTokens(todayTokens))")
        }
        lines.append(contentsOf: store.focusStatus.backupHints)
        if let updatedAt = store.snapshot.lastQuotaUpdatedAt {
            lines.append("更新：\(MetricFormatters.formatRelativeAge(since: updatedAt, now: Date()))")
        }
        return lines.joined(separator: "\n")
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
            focus: store.focusStatus,
            direction: store.preferences.displayDirection
        )
    }

    private func updateTooltipOnly() {
        guard let button = statusItem.button else { return }
        updateTooltipAndAccessibility(
            button: button,
            focus: store.focusStatus,
            direction: store.preferences.displayDirection
        )
    }

    private func updateTooltipAndAccessibility(
        button: NSStatusBarButton,
        focus: FocusStatus,
        direction: QuotaDisplayDirection
    ) {
        let summary = focus.summaryText(
            direction: direction,
            updatedAt: store.snapshot.lastQuotaUpdatedAt
        )
        button.setAccessibilityLabel("Quota AI 额度")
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

        let refreshItem = NSMenuItem(
            title: "立即刷新",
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
            deepTitle = "深度探测上游（冷却 \(remaining)s）"
        } else {
            deepTitle = "深度探测上游"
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

        let detailItem = NSMenuItem(
            title: "打开详情",
            action: #selector(openDetailSettings(_:)),
            keyEquivalent: ","
        )
        detailItem.keyEquivalentModifierMask = [.command]
        detailItem.target = self
        menu.addItem(detailItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: "退出",
            action: #selector(quitApp(_:)),
            keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    func buildPanelMoreMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let cooldown = store.snapshot.deepProbeCooldownRemaining()
        let deepTitle: String
        if cooldown > 0 {
            let remaining = max(0, SaturatingMath.clampedInt(from: ceil(max(0, cooldown))))
            deepTitle = "深度探测上游（冷却 \(remaining)s）"
        } else {
            deepTitle = "深度探测上游"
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

        let checkUpdatesItem = NSMenuItem(
            title: "检查更新…",
            action: #selector(checkForUpdates(_:)),
            keyEquivalent: ""
        )
        checkUpdatesItem.target = self
        menu.addItem(checkUpdatesItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: "退出",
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
