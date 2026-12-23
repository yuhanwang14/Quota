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
        let sample = CompanionSnapshot.demo(now: now)
        #if os(macOS)
        return QuotaEntry(date: now, snapshot: sample.desktopProjection())
        #else
        return QuotaEntry(date: now, snapshot: sample)
        #endif
    }

    func getSnapshot(in context: Context, completion: @escaping (QuotaEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        let hidden = WidgetOptions.hidden
        completion(QuotaEntry(
            date: Date(),
            snapshot: hidden ? nil : Self.currentSnapshot(),
            hidden: hidden,
            weekly: WidgetOptions.weekly
        ))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuotaEntry>) -> Void) {
        let now = Date()
        let hidden = WidgetOptions.hidden
        let snapshot = hidden ? nil : Self.currentSnapshot()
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
               midnight <= now.addingTimeInterval(Self.refreshInterval) {
                entryDates.append(midnight)
            }
        }
        let weekly = WidgetOptions.weekly
        let entries = Set(entryDates).sorted().map {
            QuotaEntry(date: $0, snapshot: snapshot, hidden: hidden, weekly: weekly)
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(Self.refreshInterval))))
    }

    private static func currentSnapshot() -> CompanionSnapshot? {
        #if os(macOS)
        DesktopWidgetCache.read()
        #else
        guard !CompanionPreferences.legacyDemoEnabled,
              let userHash = CompanionPreferences.cachedUserHash else { return nil }
        return CompanionSnapshotCache.load(for: userHash)
        #endif
    }
}
