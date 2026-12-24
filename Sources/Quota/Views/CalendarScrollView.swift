import QuotaCore
import SwiftUI

struct CalendarScrollView<Content: View>: View {
    let contentWidth: CGFloat
    let pitch: CGFloat
    let model: OverviewHeatmapModel
    @Binding var hoveredDay: OverviewDayPoint?
    var initialAnchor: UnitPoint = .trailing
    var alignment: UnitPoint = .center
    @ViewBuilder let content: (Bool) -> Content

    @State private var position = ScrollPosition()
    @State private var viewport = CGRect.zero
    @State private var scrolling = false
    @GestureState private var dragOrigin: CGFloat?

    var body: some View {
        ScrollView(.horizontal) {
            content(scrolling || dragOrigin != nil)
                .frame(width: contentWidth)
                .contentShape(Rectangle())
        }
        .scrollIndicators(.hidden)
        .scrollPosition($position)
        .defaultScrollAnchor(initialAnchor, for: .initialOffset)
        .defaultScrollAnchor(alignment, for: .alignment)
        .onScrollGeometryChange(for: CGRect.self) { $0.visibleRect } action: { _, rect in
            viewport = rect
        }
        .onScrollPhaseChange { _, phase in
            scrolling = phase == .interacting || phase == .decelerating
            if scrolling { hoveredDay = nil }
        }
        .simultaneousGesture(drag)
        .onChange(of: hoveredDay?.date) { _, day in
            guard let day, let cell = model.cellPosition(of: day), dragOrigin == nil, !scrolling,
                  let offset = CalendarViewport.reveal(column: cell.column, pitch: pitch, viewport: viewport, contentWidth: contentWidth)
            else { return }
            position.scrollTo(x: offset)
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .updating($dragOrigin) { value, origin, _ in
                guard origin == nil, contentWidth > viewport.width,
                      abs(value.translation.width) > abs(value.translation.height) else { return }
                origin = viewport.minX
            }
            .onChanged { value in
                guard viewport.width > 0, contentWidth > viewport.width,
                      dragOrigin != nil || abs(value.translation.width) > abs(value.translation.height) else { return }
                if hoveredDay != nil { hoveredDay = nil }
                position.scrollTo(x: CalendarViewport.drag(
                    from: dragOrigin ?? viewport.minX, translation: value.translation.width,
                    viewportWidth: viewport.width, contentWidth: contentWidth
                ))
            }
    }
}

enum CalendarViewport {
    static func drag(from origin: CGFloat, translation: CGFloat, viewportWidth: CGFloat, contentWidth: CGFloat) -> CGFloat {
        min(max(0, contentWidth - viewportWidth), max(0, origin - translation))
    }

    static func reveal(column: Int, pitch: CGFloat, viewport: CGRect, contentWidth: CGFloat) -> CGFloat? {
        guard viewport.width > 0, contentWidth > viewport.width else { return nil }
        let leading = CGFloat(column) * pitch
        if leading + pitch <= viewport.minX { return max(0, leading - pitch) }
        if leading >= viewport.maxX { return min(contentWidth - viewport.width, leading + 2 * pitch - viewport.width) }
        return nil
    }
}

struct CalendarMonthTitle: View {
    let text: String
    let offset: CGFloat

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .fixedSize()
            .visualEffect { title, proxy in
                title.opacity(CalendarViewport.monthOpacity(
                    width: proxy.size.width,
                    bounds: proxy.bounds(of: .scrollView(axis: .horizontal))
                ))
            }
            .offset(x: offset)
    }
}

extension CalendarViewport {
    static func monthOpacity(width: CGFloat, bounds: CGRect?) -> Double {
        guard let bounds, bounds.width > 0 else { return 1 }
        let inset = min(-bounds.minX, bounds.maxX - width)
        return min(1, max(0, (inset + 1)))
    }
}
