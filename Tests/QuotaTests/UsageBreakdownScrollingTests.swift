import AppKit
import SwiftUI
import Testing

@testable import Quota
@testable import QuotaCore

@MainActor
@Suite("Usage report scrolling", .serialized)
struct UsageBreakdownScrollingTests {
    private let order = [KeyPathComparator(\OverviewTableItem.totalTokens, order: .reverse)]

    private func item(_ index: Int) -> OverviewTableItem {
        let name = "model-\(index)"
        let row = OverviewBreakdownRow(
            id: "model:\(index)", key: name, displayName: name, family: .gpt,
            shareRatio: 0.01, totalTokens: Int64(50_000 - index), estimatedCostUsd: 1,
            excludedRequests: 0, requests: 12, measuredRequests: 12
        )
        return OverviewTableItem.make(from: row, sortOrder: order, locale: Locale(identifier: "en"))
    }

    private func descendants<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        let here = (view as? T).map { [$0] } ?? []
        return here + view.subviews.flatMap { descendants(type, in: $0) }
    }

    @Test("Show All defers distant rows and preserves the report's scroll extent", arguments: [414, 720, 1040])
    func expansion(width: Int) async throws {
        _ = NSApplication.shared
        let rows = (0..<51).map { item($0) }
        let short = Array(rows.prefix(10))
        var visited = Set<String>()
        func report(_ items: [OverviewTableItem]) -> some View {
            ScrollView {
                UsageBreakdownTable(
                    rows: items, tab: .models, width: CGFloat(width),
                    available: BreakdownColumnVisibility(
                        showRequests: true, showMeasuredRequests: true, showThroughput: true
                    ),
                    showLogos: false, filtered: false, sortOrder: .constant(order),
                    canExpand: { row in
                        visited.insert(row.id)
                        return false
                    },
                    expanded: { _ in false }, toggle: { _ in }
                )
            }
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 340),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: report(short))
        host.sizingOptions = []
        window.contentView = host
        func layout() {
            window.layoutIfNeeded()
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            CATransaction.flush()
        }
        func layoutUntil(_ ready: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(2)
            layout()
            while !ready(), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
                layout()
            }
        }

        try await layoutUntil { visited.contains(short[0].id) }
        let scrolls = descendants(NSScrollView.self, in: host)
        try #require(scrolls.count == 1)
        let scroll = scrolls[0]
        let document = try #require(scroll.documentView)
        let clip = scroll.contentView
        let anchors = descendants(HoverCardAnchorView.self, in: host)
        try #require(anchors.count == 1)
        let anchor = anchors[0]
        #expect(anchor.window === window)
        let initialHeight = document.frame.height
        visited.removeAll()
        host.rootView = report(rows)
        try await layoutUntil { document.frame.height > initialHeight }
        let expandedHeight = document.frame.height
        let rowHeight: CGFloat = width < 900 ? 52 : 60
        #expect(expandedHeight - initialHeight == CGFloat(rows.count - short.count) * rowHeight)
        #expect(!visited.contains(rows[50].id))

        clip.scroll(to: NSPoint(x: 0, y: expandedHeight - clip.bounds.height))
        scroll.reflectScrolledClipView(clip)
        try await layoutUntil { visited.contains(rows[50].id) }
        #expect(visited.contains(rows[50].id))
        #expect(document.frame.height == expandedHeight)
        #expect(clip.bounds.maxY == expandedHeight)
        #expect(descendants(HoverCardAnchorView.self, in: host) == [anchor])

        host.rootView = report(short)
        try await layoutUntil { document.frame.height == initialHeight && clip.bounds.maxY <= initialHeight }
        #expect(document.frame.height == initialHeight)
        #expect(clip.bounds.maxY <= initialHeight)
    }
}
