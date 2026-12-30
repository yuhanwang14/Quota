import AppKit
import SwiftUI

@MainActor
final class HoverCardPresenter {
    static let shared = HoverCardPresenter()

    private static let showDelay: Duration = .milliseconds(450)
    private static let hideDelay: Duration = .milliseconds(80)
    private static let maxCardWidth: CGFloat = 340
    private static let cornerRadius: CGFloat = 12
    private static let maskCapInset: CGFloat = 19
    private static let cursorGap = CGSize(width: 12, height: 20)

    private var cardWindow: NSPanel?
    private var hostingController: NSHostingController<AnyView>?
    private var pendingTask: Task<Void, Never>?
    private var followTimer: Timer?
    private var cardSize: CGSize = .zero
    private var lastCursor: NSPoint?
    private var ownerID: UUID?
    private weak var anchorView: NSView?
    private var contentProvider: (@MainActor () -> AnyView?)?
    var localeProvider: (@MainActor () -> Locale)?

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

    func refreshIfVisible() {
        guard cardWindow?.isVisible == true else { return }
        showCurrentContent()
    }

    static func contentChangeKey(_ base: String, locale: Locale) -> String {
        "\(base)|\(locale.identifier)"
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
        let previousSize = cardSize
        let nextSize = fittedSize(controller, content: content)
        cardSize = nextSize

        let cursor = NSEvent.mouseLocation
        window.setFrame(NSRect(origin: windowOrigin(for: cursor), size: nextSize), display: true)
        lastCursor = cursor
        window.orderFront(nil)
        if nextSize != previousSize {
            window.invalidateShadow()
        }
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
            x: min(max(preferredX, visibleFrame.minX), visibleFrame.maxX - cardSize.width),
            y: min(max(preferredY, visibleFrame.minY), visibleFrame.maxY - cardSize.height)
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
        var resolvedContent = content
        controller.rootView = wrappedContent(resolvedContent, size: nil)
        let unbounded = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        var size = controller.sizeThatFits(in: unbounded)
        if size.width > Self.maxCardWidth {
            resolvedContent = AnyView(content.environment(\.hoverCardCompact, true))
            controller.rootView = wrappedContent(resolvedContent, size: nil)
            size = controller.sizeThatFits(in: CGSize(width: Self.maxCardWidth, height: .greatestFiniteMagnitude))
        }
        let fitted = CGSize(width: ceil(size.width), height: ceil(size.height))
        controller.rootView = wrappedContent(resolvedContent, size: fitted)
        return fitted
    }

    private func wrappedContent(_ content: AnyView, size: CGSize?) -> AnyView {
        let locale = localeProvider?() ?? .current
        return AnyView(
            HoverCardOverlay(content: content, cornerRadius: Self.cornerRadius, size: size)
                .environment(\.locale, locale)
        )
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
        window.hasShadow = true
        window.level = .popUpMenu
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.animationBehavior = .none

        let controller = NSHostingController(rootView: AnyView(EmptyView()))
        controller.sizingOptions = []

        let effectView = NSVisualEffectView(frame: window.contentLayoutRect)
        effectView.material = .popover
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.maskImage = Self.makeMaskImage()
        effectView.autoresizingMask = [.width, .height]

        controller.view.frame = effectView.bounds
        controller.view.autoresizingMask = [.width, .height]
        effectView.addSubview(controller.view)
        window.contentView = effectView

        cardWindow = window
        hostingController = controller
        return (window, controller)
    }

    private static func makeMaskImage() -> NSImage {
        let inset = maskCapInset
        let side = inset * 2 + 1
        let size = NSSize(width: side, height: side)
        let path = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .path(in: CGRect(origin: .zero, size: size))
            .cgPath
        let image = NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(CGColor.black)
            context.addPath(path)
            context.fillPath()
            return true
        }
        image.capInsets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
        image.resizingMode = .stretch
        return image
    }
}

private struct HoverCardOverlay: View {
    let content: AnyView
    let cornerRadius: CGFloat
    let size: CGSize?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    var body: some View {
        content
            .frame(width: size?.width, height: size?.height)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: borderWidth)
            }
    }

    private var borderColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.15) : Color.black.opacity(0.10)
    }

    private var borderWidth: CGFloat {
        colorSchemeContrast == .increased ? 1 : 0.5
    }
}

final class HoverCardAnchorView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

@MainActor
final class HoverCardAnchorBox {
    weak var view: HoverCardAnchorView?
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
    let sharedAnchor: HoverCardAnchorBox?
    let contentKey: String
    let card: @MainActor () -> AnyView?

    @State private var ownerID = UUID()
    @State private var anchorBox = HoverCardAnchorBox()
    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        let resolvedContentKey = HoverCardPresenter.contentChangeKey(contentKey, locale: locale)
        let localizedCard: @MainActor () -> AnyView? = {
            card().map { AnyView($0.environment(\.locale, locale)) }
        }
        content
            .background {
                if sharedAnchor == nil { HoverCardAnchor(box: anchorBox) }
            }
            .onHover { isHovering in
                if isHovering, let anchorView = (sharedAnchor ?? anchorBox).view {
                    HoverCardPresenter.shared.hoverBegan(ownerID: ownerID, anchor: anchorView, content: localizedCard)
                } else {
                    HoverCardPresenter.shared.hoverEnded(ownerID: ownerID)
                }
            }
            .onChange(of: resolvedContentKey) {
                HoverCardPresenter.shared.contentChanged(ownerID: ownerID, content: localizedCard)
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
    func hoverCardAnchor(_ box: HoverCardAnchorBox) -> some View {
        background(HoverCardAnchor(box: box).frame(width: 1, height: 1))
    }

    func hoverCard(_ text: String, anchor: HoverCardAnchorBox? = nil) -> some View {
        modifier(HoverCardModifier(sharedAnchor: anchor, contentKey: text) {
            text.isEmpty ? nil : AnyView(TooltipCardView(text: text))
        })
        .accessibilityHint(Text(verbatim: text))
    }

    func hoverCard<Card: View>(id: String, @ViewBuilder card: @escaping @MainActor () -> Card) -> some View {
        modifier(HoverCardModifier(sharedAnchor: nil, contentKey: id) {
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
    @Environment(\.locale) private var locale

    var body: some View {
        lineList(pairsInColumns: !isCompact)
        .font(.system(size: 12))
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func lineList(pairsInColumns: Bool) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 5) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                switch line {
                case .title(let title):
                    GridRow {
                        Text(verbatim: title)
                            .font(.system(size: 13, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 2)
                            .gridCellColumns(2)
                    }
                case .plain(let plain):
                    GridRow {
                        Text(verbatim: plain)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .gridCellColumns(2)
                    }
                case .section(let section):
                    GridRow {
                        Text(verbatim: section)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 3)
                            .gridCellColumns(2)
                    }
                case .pair(let label, let value):
                    if pairsInColumns {
                        GridRow {
                            Text(verbatim: label)
                                .foregroundStyle(.secondary)
                            Text(verbatim: value)
                                .fontWeight(.medium)
                                .monospacedDigit()
                                .gridColumnAlignment(.trailing)
                        }
                    } else {
                        GridRow {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: label)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(verbatim: value)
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
        let localizedText = QuotaL10n.localizeSanitized(text, locale: locale)
        let rawLines = localizedText.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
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
            if let separator = line.range(of: ": ") {
                let label = String(line[..<separator.lowerBound])
                let value = String(line[separator.upperBound...]).trimmingCharacters(in: .whitespaces)
                if value.contains(": ") {
                    return .plain(line)
                }
                return value.isEmpty ? .section(label) : .pair(label: label, value: value)
            }
            if line.hasSuffix(":"), !line.dropLast().contains(":") {
                return .section(String(line.dropLast()))
            }
            return index == 0 && rawLines.count > 1 ? .title(line) : .plain(line)
        }
    }
}
