import QuotaCore
import SwiftUI

struct ActivityInspection: ViewModifier {
    let value: String
    let hasSelection: Bool
    let step: (Int) -> Void
    let clear: () -> Void
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused($focused)
            .onKeyPress(.leftArrow) { step(-1); return .handled }
            .onKeyPress(.rightArrow) { step(1); return .handled }
            .onKeyPress(.escape) {
                guard hasSelection else { return .ignored }
                clear()
                return .handled
            }
            .onChange(of: focused) { _, active in
                if !active { clear() }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("usage.trend.activity_title", bundle: .module))
            .accessibilityValue(Text(verbatim: value))
            .accessibilityHint(Text("usage.trend.inspect", bundle: .module))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: step(1)
                case .decrement: step(-1)
                @unknown default: break
                }
            }
    }
}
