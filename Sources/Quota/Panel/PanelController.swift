import AppKit
import QuartzCore
import QuotaCore
import SwiftUI

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private static let panelWidth: CGFloat = 360
    private static let topGap: CGFloat = 6
    private static let edgeMargin: CGFloat = 8
    private static let defaultIdealHeight: CGFloat = 460

    private let store: AppStore
    private var panel: QuotaPanel?
    private var glassView: NSGlassEffectView?
    private var hostingView: NSHostingView<LocalizedRootView<PanelRootView>>?

    private var idealContentHeight: CGFloat = defaultIdealHeight
    private var requestedFrame: NSRect?
    private var isOpen = false
    private var isPresentingMenu = false
    private var presentationToken: UInt64 = 0

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?

    var statusItemButtonProvider: (() -> NSStatusBarButton?)?
    var moreMenuProvider: (() -> NSMenu?)?

    init(store: AppStore) {
        self.store = store
        super.init()
    }

    func toggle() {
        if isOpen {
            dismiss(animated: true)
        } else {
            present()
        }
    }

    func present() {
        ensurePanelCreated()
        guard let panel else { return }

        presentationToken &+= 1
        let token = presentationToken
        isOpen = true

        store.onPanelWillOpen()
        if !store.reduceMotion {
            store.panelContentOffsetY = -6
        } else {
            store.panelContentOffsetY = 0
        }

        hostingView?.layoutSubtreeIfNeeded()
        let targetFrame = computeTargetFrame(forIdealHeight: idealContentHeight)
        panel.alphaValue = 0
        panel.setFrame(targetFrame, display: true)
        requestedFrame = targetFrame
        panel.makeKeyAndOrderFront(nil)

        installEventMonitors()

        let fadeDuration: TimeInterval = store.reduceMotion ? 0.12 : 0.18
        NSAnimationContext.runAnimationGroup { context in
            context.duration = fadeDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1.0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.presentationToken == token else { return }
                panel.alphaValue = 1.0
                panel.invalidateShadow()
            }
        }

        if !store.reduceMotion {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.presentationToken == token else { return }
                withAnimation(.spring(response: 0.3, dampingFraction: 1)) {
                    self.store.panelContentOffsetY = 0
                }
            }
        }
    }

    func dismiss(animated: Bool = true) {
        guard isOpen, let panel else { return }
        isOpen = false
        presentationToken &+= 1
        let token = presentationToken

        uninstallEventMonitors()
        HoverCardPresenter.shared.hide()
        store.onPanelDidClose()

        guard animated else {
            panel.orderOut(nil)
            panel.alphaValue = 1.0
            store.panelContentOffsetY = 0
            return
        }

        let fadeDuration: TimeInterval = store.reduceMotion ? 0.12 : 0.18
        if !store.reduceMotion {
            withAnimation(.spring(response: 0.24, dampingFraction: 1)) {
                store.panelContentOffsetY = -6
            }
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = fadeDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0.0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.presentationToken == token else { return }
                panel.orderOut(nil)
                panel.alphaValue = 1.0
                self.store.panelContentOffsetY = 0
            }
        }
    }

    func showMoreMenu(from anchorView: NSView?) {
        guard let menu = moreMenuProvider?(), let panel else { return }
        isPresentingMenu = true
        defer { isPresentingMenu = false }

        if let anchorView {
            let point = NSPoint(x: 0, y: anchorView.bounds.maxY + 4)
            menu.popUp(positioning: nil, at: point, in: anchorView)
        } else if let contentView = panel.contentView {
            let point = NSPoint(x: contentView.bounds.maxX - 24, y: 40)
            menu.popUp(positioning: nil, at: point, in: contentView)
        }
    }

    private func ensurePanelCreated() {
        if panel != nil { return }

        let initialRect = NSRect(x: 0, y: 0, width: Self.panelWidth, height: Self.defaultIdealHeight)
        let newPanel = QuotaPanel(contentRect: initialRect)
        newPanel.delegate = self
        newPanel.onDismissRequest = { [weak self] in
            self?.dismiss(animated: true)
        }
        newPanel.onClearInspection = { [weak self] in
            guard let self, self.store.selectedTab == .usage, self.store.inspectedPanelBar != nil else { return false }
            self.store.inspectedPanelBar = nil
            return true
        }
        newPanel.onSelectTab = { [weak self] tab in
            self?.store.selectTab(tab)
        }
        newPanel.onRefreshRequest = { [weak self] deepProbe in
            self?.store.refreshNow(deepProbe: deepProbe)
        }
        newPanel.onOpenDetailSettingsRequest = { [weak self] in
            self?.store.openDetailWindow(selecting: .settings)
        }

        let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: initialRect.size))
        glass.style = .regular
        glass.cornerRadius = 20
        glass.autoresizingMask = [.width, .height]

        let rootView = PanelRootView(
            store: store,
            onIdealHeightChange: { [weak self] newHeight in
                self?.updateIdealHeight(newHeight)
            },
            onMoreButtonClick: { [weak self] view in
                self?.showMoreMenu(from: view)
            }
        )
        let hosting = NSHostingView(rootView: LocalizedRootView(store: store) { rootView })
        hosting.frame = glass.bounds
        hosting.autoresizingMask = [.width, .height]
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor

        glass.contentView = hosting

        let container = NSView(frame: glass.frame)
        container.wantsLayer = true
        container.layer?.cornerRadius = 20
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        container.autoresizingMask = [.width, .height]
        container.addSubview(glass)
        newPanel.contentView = container

        self.panel = newPanel
        self.glassView = glass
        self.hostingView = hosting
    }

    private func updateIdealHeight(_ newHeight: CGFloat) {
        let clamped = max(120, newHeight)
        guard abs(clamped - idealContentHeight) > 0.5 else { return }
        idealContentHeight = clamped

        guard isOpen, let panel else { return }
        let targetFrame = computeTargetFrame(forIdealHeight: clamped)
        let currentTarget = requestedFrame ?? panel.frame
        guard abs(targetFrame.height - currentTarget.height) > 0.5
            || abs(targetFrame.origin.y - currentTarget.origin.y) > 0.5 else {
            return
        }
        requestedFrame = targetFrame

        if store.reduceMotion {
            panel.setFrame(targetFrame, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.2, 1.0)
                panel.animator().setFrame(targetFrame, display: true)
            }
        }
    }

    private func computeTargetFrame(forIdealHeight idealHeight: CGFloat) -> NSRect {
        let button = statusItemButtonProvider?()
        let buttonWindow = button?.window
        let targetScreen = buttonWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let anchorRectInScreen: NSRect
        if let button, let buttonWindow {
            let rectInWindow = button.convert(button.bounds, to: nil)
            anchorRectInScreen = buttonWindow.convertToScreen(rectInWindow)
        } else {
            anchorRectInScreen = NSRect(
                x: visibleFrame.maxX - 100,
                y: visibleFrame.maxY,
                width: 60,
                height: 24
            )
        }

        let idealX = anchorRectInScreen.midX - Self.panelWidth / 2
        let minX = visibleFrame.minX + Self.edgeMargin
        let maxX = max(minX, visibleFrame.maxX - Self.panelWidth - Self.edgeMargin)
        let originX = min(max(idealX, minX), maxX)

        let visibleHeight = max(0, visibleFrame.height)
        let topY = min(anchorRectInScreen.minY - Self.topGap, visibleFrame.maxY - Self.topGap)
        let rawAvailable = max(0, topY - (visibleFrame.minY + Self.edgeMargin))
        let rawSpecCap = max(0, min(visibleHeight - 80, 640))
        let maxPanelHeight = min(rawAvailable, rawSpecCap)
        let resolvedHeight: CGFloat
        if maxPanelHeight <= 0 {
            resolvedHeight = min(120, visibleHeight)
        } else {
            let comfortableFloor = min(120, maxPanelHeight)
            resolvedHeight = min(max(ceil(idealHeight), comfortableFloor), maxPanelHeight)
        }
        let minY = visibleFrame.minY
        let maxY = max(minY, visibleFrame.maxY - resolvedHeight)
        let originY = min(max(topY - resolvedHeight, minY), maxY)

        return NSRect(x: round(originX), y: round(originY), width: Self.panelWidth, height: resolvedHeight)
    }

    private func installEventMonitors() {
        uninstallEventMonitors()
        let installedToken = presentationToken

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self,
                      self.isOpen,
                      self.presentationToken == installedToken,
                      !self.isPresentingMenu else { return }
                self.dismiss(animated: true)
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            guard let self,
                  self.isOpen,
                  self.presentationToken == installedToken,
                  !self.isPresentingMenu,
                  let panel = self.panel else {
                return event
            }
            if let eventWindow = event.window {
                if eventWindow === panel {
                    return event
                }
                if panel.childWindows?.contains(where: { $0 === eventWindow }) == true {
                    return event
                }
                if let buttonWindow = self.statusItemButtonProvider?()?.window,
                   eventWindow === buttonWindow {
                    return event
                }
                if eventWindow.level == .popUpMenu {
                    return event
                }
            }
            self.dismiss(animated: true)
            return event
        }
    }

    private func uninstallEventMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard isOpen, !isPresentingMenu else { return }
        dismiss(animated: true)
    }
}
