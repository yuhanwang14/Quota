import AppKit
import SwiftUI

@MainActor
final class HoverCardPresenter {
    static let shared = HoverCardPresenter()

    private static let showDelay: Duration = .milliseconds(450)
    private static let hideDelay: Duration = .milliseconds(80)
    private static let maxCardWidth: CGFloat = 340
    private static let cornerRadius: CGFloat = 12
    private static let shadowPadding: CGFloat = 28
    private static let cursorGap = CGSize(width: 12, height: 20)

    private var cardWindow: NSPanel?
    private var hostingController: NSHostingController<AnyView>?
    private var shadowView: NSView?
    private var pendingTask: Task<Void, Never>?
    private var followTimer: Timer?
    private var cardSize: CGSize = .zero
    private var lastCursor: NSPoint?
    private var ownerID: UUID?
    private weak var anchorView: NSView?
    private var contentProvider: (@MainActor () -> AnyView?)?

    func hoverBegan(ownerID: UUID, anchor: NSView, content: @escaping @MainActor () -> AnyView?) {
        self.ownerID = ownerID
        anchorView = anchor
        contentProvider = content
        scheduleShow()
    }

    func contentChanged(ownerID: UUID, content: @escaping @MainActor () -> AnyView?) {
        guard self.ownerID == ownerID else { return }
        contentProvider = content
        scheduleShow()
    }

    func hoverEnded(ownerID: UUID) {
        guard self.ownerID == ownerID else { return }
        self.ownerID = nil
        contentProvider = nil
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            try? await Task.sleep(for: Self.hideDelay)
            guard !Task.isCancelled else { return }
            self?.orderOutCard()
        }
    }

    func hide() {
        pendingTask?.cancel()
        ownerID = nil
        contentProvider = nil
        orderOutCard()
    }

    private func scheduleShow() {
        pendingTask?.cancel()
        let delay: Duration = cardWindow?.isVisible == true ? .zero : Self.showDelay
        pendingTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.showCurrentContent()
        }
    }

    private func orderOutCard() {
        followTimer?.invalidate()
        followTimer = nil
        lastCursor = nil
        cardWindow?.orderOut(nil)
    }

    private func showCurrentContent() {
        guard let anchorView,
              let hostWindow = anchorView.window,
              hostWindow.isVisible,
              let content = contentProvider?() else {
            orderOutCard()
            return
        }
        let (window, controller) = ensureCardWindow()
        cardSize = fittedSize(controller, content: content)

        let cursor = NSEvent.mouseLocation
        let padding = Self.shadowPadding
        window.setFrame(NSRect(origin: windowOrigin(for: cursor), size: cardSize).insetBy(dx: -padding, dy: -padding), display: true)
        lastCursor = cursor
        shadowView?.layer?.shadowPath = CGPath(
            roundedRect: CGRect(origin: CGPoint(x: padding, y: padding), size: cardSize),
            cornerWidth: Self.cornerRadius,
            cornerHeight: Self.cornerRadius,
            transform: nil
        )
        window.orderFront(nil)
        startFollowingCursor()
    }

    private func windowOrigin(for cursor: NSPoint) -> NSPoint {
        let screen = NSScreen.screens.first { NSMouseInRect(cursor, $0.frame, false) } ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSRect(origin: .zero, size: cardSize)
        let belowCursorY = cursor.y - Self.cursorGap.height - cardSize.height
        let preferredY = belowCursorY >= visibleFrame.minY ? belowCursorY : cursor.y + Self.cursorGap.width
        let rightOfCursorX = cursor.x + Self.cursorGap.width
        let preferredX = rightOfCursorX + cardSize.width <= visibleFrame.maxX
            ? rightOfCursorX
            : cursor.x - Self.cursorGap.width - cardSize.width
        return NSPoint(
            x: min(max(preferredX, visibleFrame.minX), visibleFrame.maxX - cardSize.width) - Self.shadowPadding,
            y: min(max(preferredY, visibleFrame.minY), visibleFrame.maxY - cardSize.height) - Self.shadowPadding
        )
    }

    private func startFollowingCursor() {
        guard followTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.followCursor()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        followTimer = timer
    }

    private func followCursor() {
        let cursor = NSEvent.mouseLocation
        guard let cardWindow, cardWindow.isVisible, cursor != lastCursor else { return }
        lastCursor = cursor
        cardWindow.setFrameOrigin(windowOrigin(for: cursor))
    }

    private func fittedSize(_ controller: NSHostingController<AnyView>, content: AnyView) -> CGSize {
        controller.rootView = content
        let unbounded = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        var size = controller.sizeThatFits(in: unbounded)
        if size.width > Self.maxCardWidth {
            controller.rootView = AnyView(content.environment(\.hoverCardCompact, true))
            size = controller.sizeThatFits(in: CGSize(width: Self.maxCardWidth, height: .greatestFiniteMagnitude))
        }
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    private func ensureCardWindow() -> (NSPanel, NSHostingController<AnyView>) {
        if let cardWindow, let hostingController {
            return (cardWindow, hostingController)
        }
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .popUpMenu
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.animationBehavior = .none

        let controller = NSHostingController(rootView: AnyView(EmptyView()))
        controller.sizingOptions = []

        let glass = NSGlassEffectView(frame: window.contentLayoutRect)
        glass.style = .clear
        glass.tintColor = NSColor.windowBackgroundColor.withAlphaComponent(0.35)
        glass.cornerRadius = Self.cornerRadius
        glass.autoresizingMask = [.width, .height]
        controller.view.frame = glass.bounds
        controller.view.autoresizingMask = [.width, .height]
        glass.contentView = controller.view

        let padding = Self.shadowPadding
        let outer = NSView(frame: window.contentLayoutRect)
        outer.wantsLayer = true
        outer.layer?.masksToBounds = false
        outer.layer?.shadowColor = NSColor.black.cgColor
        outer.layer?.shadowOpacity = 0.55
        outer.layer?.shadowRadius = 20
        outer.layer?.shadowOffset = CGSize(width: 0, height: -8)

        let container = NSView(frame: outer.bounds.insetBy(dx: padding, dy: padding))
        container.wantsLayer = true
        container.layer?.cornerRadius = Self.cornerRadius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 0.5
        container.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        container.autoresizingMask = [.width, .height]
        glass.frame = container.bounds
        container.addSubview(glass)
        outer.addSubview(container)
        window.contentView = outer

        cardWindow = window
        hostingController = controller
        shadowView = outer
        return (window, controller)
    }
}

private final class HoverCardAnchorView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

private final class HoverCardAnchorBox {
    weak var view: NSView?
}

private struct HoverCardAnchor: NSViewRepresentable {
    let box: HoverCardAnchorBox

    func makeNSView(context: Context) -> HoverCardAnchorView {
        let view = HoverCardAnchorView()
        box.view = view
        return view
    }

    func updateNSView(_ nsView: HoverCardAnchorView, context: Context) {
        box.view = nsView
    }
}

private struct HoverCardModifier: ViewModifier {
    let contentKey: String
    let card: @MainActor () -> AnyView?

    @State private var ownerID = UUID()
    @State private var anchorBox = HoverCardAnchorBox()

    func body(content: Content) -> some View {
        content
            .background(HoverCardAnchor(box: anchorBox))
            .onHover { isHovering in
                if isHovering, let anchorView = anchorBox.view {
                    HoverCardPresenter.shared.hoverBegan(ownerID: ownerID, anchor: anchorView, content: card)
                } else {
                    HoverCardPresenter.shared.hoverEnded(ownerID: ownerID)
                }
            }
            .onChange(of: contentKey) {
                HoverCardPresenter.shared.contentChanged(ownerID: ownerID, content: card)
            }
            .onDisappear {
                HoverCardPresenter.shared.hoverEnded(ownerID: ownerID)
            }
    }
}

extension EnvironmentValues {
    @Entry var hoverCardCompact = false
}

extension View {
    func hoverCard(_ text: String) -> some View {
        modifier(HoverCardModifier(contentKey: text) {
            text.isEmpty ? nil : AnyView(TooltipCardView(text: text))
        })
        .accessibilityHint(Text(verbatim: text))
    }

    func hoverCard<Card: View>(id: String, @ViewBuilder card: @escaping @MainActor () -> Card) -> some View {
        modifier(HoverCardModifier(contentKey: id) {
            AnyView(card())
        })
    }
}

struct TooltipCardView: View {
    let text: String

    private enum Line {
        case title(String)
        case plain(String)
        case section(String)
        case pair(label: String, value: String)
    }

    @Environment(\.hoverCardCompact) private var isCompact

    var body: some View {
        lineList(pairsInColumns: !isCompact)
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func lineList(pairsInColumns: Bool) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 5) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                switch line {
                case .title(let title):
                    GridRow {
                        Text(title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                            .gridCellColumns(2)
                    }
                case .plain(let plain):
                    GridRow {
                        Text(plain)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .gridCellColumns(2)
                    }
                case .section(let section):
                    GridRow {
                        Text(section)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 3)
                            .gridCellColumns(2)
                    }
                case .pair(let label, let value):
                    if pairsInColumns {
                        GridRow {
                            Text(label)
                                .foregroundStyle(.secondary)
                            Text(value)
                                .fontWeight(.medium)
                                .monospacedDigit()
                                .gridColumnAlignment(.trailing)
                        }
                    } else {
                        GridRow {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(label)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(value)
                                    .fontWeight(.medium)
                                    .monospacedDigit()
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .gridCellColumns(2)
                        }
                    }
                }
            }
        }
    }

    private var lines: [Line] {
        let rawLines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        return rawLines.enumerated().map { index, rawLine in
            let line = rawLine.hasPrefix("• ") ? String(rawLine.dropFirst(2)) : rawLine
            if let separator = line.range(of: "：") {
                let label = String(line[..<separator.lowerBound])
                let value = String(line[separator.upperBound...]).trimmingCharacters(in: .whitespaces)
                if value.contains("：") {
                    return .plain(line)
                }
                return value.isEmpty ? .section(label) : .pair(label: label, value: value)
            }
            return index == 0 && rawLines.count > 1 ? .title(line) : .plain(line)
        }
    }
}
