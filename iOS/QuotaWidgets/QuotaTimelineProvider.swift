import Foundation
import QuotaShared
import WidgetKit

struct QuotaEntry: TimelineEntry {
    let date: Date
    let snapshot: CompanionSnapshot?
}

struct QuotaTimelineProvider: TimelineProvider {
    private static let refreshInterval: TimeInterval = 30 * 60
    private static let entrySpacing: TimeInterval = 10 * 60

    func placeholder(in context: Context) -> QuotaEntry {
        let now = Date()
        return QuotaEntry(date: now, snapshot: .demo(now: now))
    }

    func getSnapshot(in context: Context, completion: @escaping (QuotaEntry) -> Void) {
        let now = Date()
        let snapshot = context.isPreview ? CompanionSnapshot.demo(now: now) : Self.currentSnapshot(now: now)
        completion(QuotaEntry(date: now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuotaEntry>) -> Void) {
        let now = Date()
        let snapshot = Self.currentSnapshot(now: now)
        var entryDates = stride(from: 0, to: Self.refreshInterval, by: Self.entrySpacing).map { offset in
            now.addingTimeInterval(offset)
        }
        if let staleAt = snapshot?.staleAt, staleAt > now {
            entryDates.append(staleAt)
        }
        let entries = entryDates.sorted().map { QuotaEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(Self.refreshInterval))))
    }

    private static func currentSnapshot(now: Date) -> CompanionSnapshot? {
        CompanionPreferences.showsDemoSnapshot ? .demo(now: now) : CompanionSnapshotCache.load(for: CompanionPreferences.cachedUserHash)
    }
}
