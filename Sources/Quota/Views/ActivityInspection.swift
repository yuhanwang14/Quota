import Charts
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

struct BarInspection<Bucket: Identifiable>: ViewModifier where Bucket.ID == String {
    let buckets: [Bucket]
    let start: KeyPath<Bucket, Date>
    let value: String
    @Binding var selection: String?
    @State private var pinned = false

    func body(content: Content) -> some View {
        content
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let plot = proxy.plotFrame {
                        let frame = geometry[plot]
                        Rectangle()
                            .fill(.clear)
                            .frame(width: frame.width, height: frame.height)
                            .contentShape(Rectangle())
                            .onContinuousHover { phase in
                                guard !pinned else { return }
                                switch phase {
                                case .active(let location):
                                    let id = bucket(at: location.x, proxy: proxy)
                                    if id != selection { selection = id }
                                case .ended:
                                    selection = nil
                                }
                            }
                            .onTapGesture { location in
                                guard let id = bucket(at: location.x, proxy: proxy) else { return }
                                if pinned && id == selection {
                                    clear()
                                } else {
                                    pinned = true
                                    selection = id
                                }
                            }
                            .position(x: frame.midX, y: frame.midY)
                    }
                }
            }
            .modifier(ActivityInspection(
                value: value,
                hasSelection: selection != nil,
                step: { distance in
                    selection = ActivitySelection.adjacent(in: buckets, selected: selection, step: distance)?.id
                    pinned = selection != nil
                },
                clear: clear
            ))
            .onChange(of: selection) { _, current in
                if current == nil { pinned = false }
            }
            .onChange(of: buckets.first?.id) { clear() }
    }

    private func bucket(at x: CGFloat, proxy: ChartProxy) -> String? {
        guard let date = proxy.value(atX: x, as: Date.self) else { return nil }
        return buckets.last { $0[keyPath: start] <= date }?.id
    }

    private func clear() {
        pinned = false
        selection = nil
    }
}
