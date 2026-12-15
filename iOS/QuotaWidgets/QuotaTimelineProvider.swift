import Foundation
import QuotaShared
import WidgetKit

struct QuotaEntry: TimelineEntry {
    let date: Date
    let snapshot: CompanionSnapshot?
    var hidden = false
    var weekly = false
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
        completion(QuotaEntry(date: now, snapshot: snapshot, hidden: !context.isPreview && WidgetOptions.hidden, weekly: !context.isPreview && WidgetOptions.weekly))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuotaEntry>) -> Void) {
        let now = Date()
        let snapshot = Self.currentSnapshot(now: now)
        var entryDates = stride(from: 0, to: Self.refreshInterval, by: Self.entrySpacing).map { offset in
            now.addingTimeInterval(offset)
        }
        if let snapshot {
            for staleAt in [snapshot.quotaStaleAt, snapshot.usageStaleAt] where staleAt > now {
                entryDates.append(staleAt)
            }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: snapshot.timeZoneIdentifier) ?? .gmt
            if let midnight = calendar.dateInterval(of: .day, for: now)?.end,
               midnight < now.addingTimeInterval(Self.refreshInterval) {
                entryDates.append(midnight)
            }
        }
        let hidden = WidgetOptions.hidden
        let entries = Set(entryDates).sorted().map { QuotaEntry(date: $0, snapshot: hidden ? nil : snapshot, hidden: hidden, weekly: WidgetOptions.weekly) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(Self.refreshInterval))))
    }

    private static func currentSnapshot(now: Date) -> CompanionSnapshot? {
        #if os(macOS)
        DesktopWidgetCache.read()
        #else
        CompanionPreferences.showsDemoSnapshot ? .demo(now: now) : CompanionSnapshotCache.load(for: CompanionPreferences.cachedUserHash)
        #endif
    }
}
