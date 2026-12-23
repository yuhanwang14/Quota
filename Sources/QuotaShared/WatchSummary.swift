import Foundation

public struct WatchModelUsage: Codable, Equatable, Sendable {
    private static let maximumNameBytes = 256
    public let displayName: String
    private let legacyFamily: CompanionModelFamily
    private let usageFamily: CompanionModelFamily?
    private let usageBrand: CompanionModelFamily?
    public var family: CompanionModelFamily { usageBrand ?? usageFamily ?? legacyFamily }
    public let totalTokens: Int64
    public let requests: Int
    public let requestCountIncomplete: Bool?
    public var completeRequests: Int? { requestCountIncomplete == false ? requests : nil }

    private enum CodingKeys: String, CodingKey {
        case displayName, usageFamily, usageBrand, requests, requestCountIncomplete, totalTokens
        case legacyFamily = "family"
    }

    init(_ row: CompanionModelRow) {
        displayName = Self.compactName(row.displayName)
        legacyFamily = row.family.legacyFamily
        usageBrand = row.family.usageBrand
        usageFamily = row.family == .qwen ? row.family : nil
        totalTokens = row.totalTokens
        requests = row.requests
        requestCountIncomplete = row.requestCountIncomplete
    }

    private static func compactName(_ name: String) -> String {
        guard name.utf8.count > maximumNameBytes else { return name }
        var shortened = ""
        let suffix = "…"
        var budget = maximumNameBytes - suffix.utf8.count
        for character in name {
            let bytes = character.utf8.count
            guard bytes <= budget else { break }
            shortened.append(character)
            budget -= bytes
        }
        return shortened + suffix
    }

    private static func validName(_ name: String) -> Bool {
        !name.isEmpty && (try? CompanionSnapshotCodec.checkText(name, field: "model.displayName")) != nil
    }

    static func canDisplay(_ row: CompanionModelRow) -> Bool {
        row.totalTokens >= 0 && row.requests >= 0 && validName(row.displayName)
    }

    var isValid: Bool {
        displayName.utf8.count <= Self.maximumNameBytes && totalTokens >= 0 && requests >= 0 && Self.validName(displayName)
    }
}

public struct WatchSummary: Codable, Equatable, Sendable {
    private static let maximumPayloadBytes = 8192
    public static let contextKey = "quota.watch.v1"
    public let generatedAt: Date
    public let quotaUpdatedAt: Date?
    public let usageUpdatedAt: Date?
    public let timeZoneIdentifier: String
    public let rings: [CompanionRing]
    public let todayTokens: Int64?
    public let requests: Int?
    public let requestCountIncomplete: Bool?
    public var completeRequests: Int? { requestCountIncomplete == false ? requests : nil }
    public let cacheHitRate: Double?
    public let inputTokens: Int64?
    public let outputTokens: Int64?
    public let estimatedCostUsd: Double?
    public let topModels: [WatchModelUsage]?
    private let legacyFamilies: [FamilyUsage]?
    private let extraFamilyTokens: AdditionalFamilyTokens?
    public var families: [FamilyUsage]? { FamilyUsage.restored(legacyFamilies, extra: extraFamilyTokens) }
    public let remainingModelCount: Int?
    public let remainingModelTokens: Int64?
    public let isExample: Bool
    public let languageCode: String?

    private enum CodingKeys: String, CodingKey {
        case generatedAt, quotaUpdatedAt, usageUpdatedAt, timeZoneIdentifier, rings
        case todayTokens, requests, requestCountIncomplete, cacheHitRate, inputTokens, outputTokens, estimatedCostUsd
        case topModels, remainingModelCount, remainingModelTokens, isExample, languageCode, extraFamilyTokens
        case legacyFamilies = "families"
    }

    public init(snapshot: CompanionSnapshot, isExample: Bool, languageCode: String? = nil) {
        let today = snapshot.usage(for: .today)
        generatedAt = snapshot.generatedAt
        quotaUpdatedAt = snapshot.quotaUpdatedAt
        usageUpdatedAt = snapshot.usageUpdatedAt
        timeZoneIdentifier = snapshot.timeZoneIdentifier
        rings = snapshot.rings.filter { CompanionModelFamily.ringFamilies.contains($0.family) }
        todayTokens = today?.totalTokens
        requests = today?.completeRequests
        requestCountIncomplete = today?.requestCountIncomplete
        cacheHitRate = today?.cacheHitRate
        inputTokens = today?.inputTokens
        outputTokens = today?.outputTokens
        estimatedCostUsd = today?.estimatedCostUsd
        let ranking = today.map { CompanionModelRanking(models: $0.allModels.filter(WatchModelUsage.canDisplay)) }
        topModels = ranking?.top.map(WatchModelUsage.init)
        let totals = today?.familyUsage
        legacyFamilies = FamilyUsage.legacyTotals(totals)
        extraFamilyTokens = AdditionalFamilyTokens(totals)
        remainingModelCount = ranking?.remaining.count
        remainingModelTokens = ranking?.remainingTokens
        self.isExample = isExample
        self.languageCode = languageCode
    }

    public func isToday(at date: Date) -> Bool {
        CompanionSnapshot.isSameMacDay(generatedAt, as: date, timeZoneIdentifier: timeZoneIdentifier)
    }

    public static func context(snapshot: CompanionSnapshot?, isExample: Bool, languageCode: String? = nil) throws -> [String: Data] {
        let payload = try snapshot.map { try JSONEncoder().encode(Self(snapshot: $0, isExample: isExample, languageCode: languageCode)) }
        if let payload, payload.count > maximumPayloadBytes {
            throw CompanionSnapshotError.tooLarge(bytes: payload.count)
        }
        return [contextKey: payload ?? Data()]
    }

    public static func read(_ context: [String: Any]) -> Self? {
        guard let data = context[contextKey] as? Data, !data.isEmpty, data.count <= maximumPayloadBytes,
              let summary = try? JSONDecoder().decode(Self.self, from: data),
              !summary.isExample,
              FamilyUsage.isValid(summary.legacyFamilies),
              summary.extraFamilyTokens?.fits(summary.legacyFamilies) != false,
              (summary.topModels?.count ?? 0) <= CompanionModelRanking.visibleCount,
              summary.topModels?.allSatisfy(\.isValid) != false else { return nil }
        return summary
    }
}
