import Foundation
import QuotaShared

struct SplashDateEvidence {
    private struct Volume: Hashable {
        let input: Int64
        let output: Int64
    }

    private var byVolume: [Volume: [String]] = [:]
    private var byDay: [String: UsageModelRow] = [:]

    init(reports: [UsageReport?], timeZone: TimeZone) {
        var covered = Set<String>()
        for report in reports.compactMap({ $0 }).sorted(by: { $0.generatedAt > $1.generatedAt }) {
            guard report.surface == .all, !report.mayBeTruncated,
                  report.generatedTimeZoneIdentifier == nil || report.generatedTimeZoneIdentifier == timeZone.identifier else { continue }
            let grouped = Dictionary(grouping: report.days, by: \.date)
            for (day, points) in grouped where covered.insert(day).inserted {
                guard points.count == 1, let point = points.first else { continue }
                let rows = point.models.filter(SplashUsage.isProxyCopy)
                guard rows.count == 1, let row = rows.first, row.totalTokens > 0, row.requests > 0,
                      row.totalTokens <= point.totalTokens, row.requests <= point.requests,
                      row.inputTokens >= 0, row.outputTokens >= 0,
                      SaturatingMath.add(row.inputTokens, row.outputTokens) == row.totalTokens else { continue }
                byDay[day] = row
                byVolume[Volume(input: row.inputTokens, output: row.outputTokens), default: []].append(day)
            }
        }
    }

    func match(_ windows: [LocalModelWindow], excluding occupied: Set<String>, timeZone: TimeZone) -> [Int: String] {
        guard !byDay.isEmpty else { return [:] }
        var matches = [Int: String]()
        var claims = [String: Int]()
        for (index, window) in windows.enumerated() {
            let first = TimestampNormalizer.dayString(from: window.start, timeZone: timeZone)
            let last = TimestampNormalizer.dayString(from: window.end, timeZone: timeZone)
            let volume = Volume(input: window.metrics.inputTokens, output: window.metrics.outputTokens)
            let candidates = byVolume[volume, default: []].filter { first <= $0 && $0 <= last }
            let date: String
            if candidates.count == 1, let only = candidates.first {
                date = only
            } else if candidates.isEmpty, window.startsWithLaunch, let initial = byDay[first],
                      initial.requests == window.metrics.requests, initial.requests > 1 {
                date = first
            } else {
                continue
            }
            guard !occupied.contains(date) else { continue }
            claims[date, default: 0] += 1
            matches[index] = date
        }
        let unique = matches.filter { claims[$0.value] == 1 }
        let ordered = unique.sorted { $0.key < $1.key }.map(\.value)
        return ordered == ordered.sorted() ? unique : [:]
    }
}

extension CoordinatorSnapshot {
    func companionLocalHistory(disabled: Set<DataSourceKind>) -> LocalModelHistory? {
        guard !disabled.contains(.splash), sourceAvailability.isActive(.splash) else { return nil }
        return disabled.contains(.ocx) ? localModel?.history : reconciledLocalHistory
    }

    public var reconciledLocalHistory: LocalModelHistory? {
        guard let local = localModel?.history else { return nil }
        guard sourceAvailability.isActive(.ocx) else { return local }
        return local.dated(using: [ocxUsageAll.value, ocxUsage30d.value, ocxUsage7d.value, ocxUsageToday.value])
    }
}
