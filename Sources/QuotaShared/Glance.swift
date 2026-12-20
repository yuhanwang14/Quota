import Foundation

public enum GlanceDestination: String, Sendable {
    case quota
    case usage
    case week

    public var url: URL {
        URL(string: "yuhan-quota://\(rawValue)")!
    }

    public init?(url: URL) {
        guard let match = [Self.quota, .usage, .week].first(where: { $0.url == url }) else { return nil }
        self = match
    }
}

public extension CompanionSnapshot {
    static func isSameMacDay(_ timestamp: Date, as date: Date, timeZoneIdentifier: String) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .gmt
        return calendar.isDate(timestamp, inSameDayAs: date)
    }

    func currentDay(at date: Date) -> CompanionUsageSummary? {
        guard Self.isSameMacDay(generatedAt, as: date, timeZoneIdentifier: timeZoneIdentifier) else {
            return nil
        }
        return usage(for: .today)
    }

    func usage(for range: CompanionUsageRange, at date: Date) -> CompanionUsageSummary? {
        switch range {
        case .today:
            currentDay(at: date)
        case .sevenDays, .thirtyDays, .all:
            usage(for: range)
        }
    }

    func sevenDaySummary(at date: Date) -> CompanionUsageSummary? {
        guard Self.isSameMacDay(generatedAt, as: date, timeZoneIdentifier: timeZoneIdentifier) else {
            return nil
        }
        return usage(for: .sevenDays)
    }

    func desktopProjection() -> Self {
        let reports = usage.filter { $0.range == .today || $0.range == .sevenDays }.map {
            CompanionUsageSummary(
                range: $0.range, requests: $0.requests, totalTokens: $0.totalTokens,
                inputTokens: $0.inputTokens, outputTokens: $0.outputTokens, cacheReadTokens: 0, cacheHitRate: $0.cacheHitRate,
                estimatedCostUsd: nil, unpricedTokens: 0,
                daily: $0.daily.suffix(7).map { point in
                    CompanionDailyPoint(
                        date: point.date, totalTokens: point.totalTokens, estimatedCostUsd: nil,
                        claudeTokens: point.claudeTokens, gptTokens: point.gptTokens,
                        geminiTokens: point.geminiTokens, qwenTokens: point.qwenTokens,
                        glmTokens: point.glmTokens, kimiTokens: point.kimiTokens,
                        minimaxTokens: point.minimaxTokens, grokTokens: point.grokTokens,
                        additionalTokens: point.extraFamilyTokens?.values ?? [:],
                        otherTokens: point.otherTokens
                    )
                },
                models: []
            )
        }
        return Self(
            generatedAt: generatedAt, timeZoneIdentifier: timeZoneIdentifier,
            quotaUpdatedAt: quotaUpdatedAt, usageUpdatedAt: usageUpdatedAt,
            rings: rings, overallAlertLevel: overallAlertLevel, groups: [], usage: reports
        )
    }
}

#if os(macOS)
public enum DesktopWidgetCache {
    public static let group = "H757XFW8A9.com.yuhanwang.quota.widgets"
    public static let languageKey = "appLanguage"

    private static var location: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appending(path: "Glance-v1.lzfse")
    }

    public static func read() -> CompanionSnapshot? {
        guard let location, let data = try? Data(contentsOf: location) else { return nil }
        return try? CompanionSnapshotCodec.decode(data)
    }

    public static func write(_ snapshot: CompanionSnapshot) throws {
        guard let location else { throw CocoaError(.fileNoSuchFile) }
        try CompanionSnapshotCodec.encode(snapshot.desktopProjection()).write(to: location, options: .atomic)
    }

    public static func readLanguageCode(defaults: UserDefaults? = UserDefaults(suiteName: group)) -> String? {
        defaults?.string(forKey: languageKey)
    }

    public static func writeLanguageCode(_ code: String, defaults: UserDefaults? = UserDefaults(suiteName: group)) {
        defaults?.set(code, forKey: languageKey)
    }
}
#endif
