import AppKit
import QuotaCore

@MainActor
final class QuotaPanel: NSPanel {
    var onClearInspection: (() -> Bool)?
    var onDismissRequest: (() -> Void)?
    var onSelectTab: ((PanelTabKind) -> Void)?
    var onRefreshRequest: ((Bool) -> Void)?
    var onOpenDetailSettingsRequest: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isMovableByWindowBackground = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        if onClearInspection?() == true { return }
        onDismissRequest?()
    }

    override func performClose(_ sender: Any?) {
        onDismissRequest?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            cancelOperation(self)
            return true
        }

        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased()

        if mods == .command {
            switch key {
            case "1":
                onSelectTab?(.quota)
                return true
            case "2":
                onSelectTab?(.usage)
                return true
            case "r":
                onRefreshRequest?(false)
                return true
            case "w":
                onDismissRequest?()
                return true
            case ",":
                onOpenDetailSettingsRequest?()
                return true
            default:
                break
            }
        } else if mods == [.command, .option], key == "r" {
            onRefreshRequest?(true)
            return true
        }

        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            cancelOperation(self)
            return
        }
        super.keyDown(with: event)
    }
}
