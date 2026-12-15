import Foundation

public struct WatchSummary: Codable, Equatable, Sendable {
    public static let contextKey = "quota.watch.v1"
    public let generatedAt: Date
    public let quotaUpdatedAt: Date?
    public let usageUpdatedAt: Date?
    public let timeZoneIdentifier: String
    public let rings: [CompanionRing]
    public let todayTokens: Int64?
    public let requests: Int?
    public let cacheHitRate: Double?
    public let isExample: Bool
    public let languageCode: String?

    public init(snapshot: CompanionSnapshot, isExample: Bool, languageCode: String? = nil) {
        let today = snapshot.usage(for: .today)
        generatedAt = snapshot.generatedAt
        quotaUpdatedAt = snapshot.quotaUpdatedAt
        usageUpdatedAt = snapshot.usageUpdatedAt
        timeZoneIdentifier = snapshot.timeZoneIdentifier
        rings = snapshot.rings.filter { $0.family != .other }
        todayTokens = today?.totalTokens
        requests = today?.requests
        cacheHitRate = today?.cacheHitRate
        self.isExample = isExample
        self.languageCode = languageCode
    }

    public func isToday(at date: Date) -> Bool {
        CompanionSnapshot.isSameMacDay(generatedAt, as: date, timeZoneIdentifier: timeZoneIdentifier)
    }

    public static func context(snapshot: CompanionSnapshot?, isExample: Bool, languageCode: String? = nil) throws -> [String: Data] {
        let payload = try snapshot.map { try JSONEncoder().encode(Self(snapshot: $0, isExample: isExample, languageCode: languageCode)) }
        return [contextKey: payload ?? Data()]
    }

    public static func read(_ context: [String: Any]) -> Self? {
        guard let data = context[contextKey] as? Data, !data.isEmpty, data.count <= 8192 else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}
