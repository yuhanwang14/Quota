import Foundation
import QuotaShared

public struct AgyAccountIdentity: Equatable, Sendable {
    public static let primaryFallbackName = "agy"

    public let name: String
    public let plan: String?

    public init(name: String, plan: String?) {
        self.name = name
        self.plan = plan
    }

    public static func fallbackName(forAccount account: String) -> String {
        account == AgyAccountDiscovery.reservedPrimaryName ? primaryFallbackName : TextSanitizer.sanitizeField(account)
    }

    public static func resolve(accounts: [String], planRecord: (String) -> AgyPlanRecord?) -> [String: AgyAccountIdentity] {
        let entries = accounts.map { account in
            let record = planRecord(account)
            return (
                account: account,
                safeAccountName: TextSanitizer.sanitizeField(account),
                name: record?.maskedEmail ?? fallbackName(forAccount: account),
                plan: record?.plan
            )
        }
        let nameCounts = entries.reduce(into: [String: Int]()) { counts, entry in
            counts[entry.name, default: 0] += 1
        }
        return entries.reduce(into: [:]) { identities, entry in
            let isDuplicate = nameCounts[entry.name, default: 0] > 1
            identities[entry.account] = AgyAccountIdentity(
                name: isDuplicate ? "\(entry.name) · \(entry.safeAccountName)" : entry.name,
                plan: entry.plan
            )
        }
    }
}

public enum AgyQuotaMapper {
    private static let geminiGroupNames: Set<String> = ["gemini models", "gemini"]

    private struct RawResponse: Decodable {
        let status: String?
        let command: RawCommand?
    }

    private struct RawCommand: Decodable {
        let name: String?
        let data: RawData?
    }

    private struct RawData: Decodable {
        let groups: LossyDecodableArray<RawGroup>?
    }

    private struct RawGroup: Decodable {
        let name: String?
        let description: String?
        let buckets: LossyDecodableArray<RawBucket>?
    }

    private struct RawBucket: Decodable {
        let id: String?
        let name: String?
        let description: String?
        let window: String?
        let disabled: Bool?
        let remaining_fraction: Double?
        let reset_time: FlexibleTimestamp?
    }

    public static func map(jsonData: Data, fetchedAt: Date? = nil, extraAccount: AgyExtraAccount? = nil) throws -> [QuotaAccount] {
        let decoded: RawResponse
        do {
            decoded = try JSONDecoder().decode(RawResponse.self, from: jsonData)
        } catch {
            throw SourceError.decodeFailed(summary: TextSanitizer.sanitizeErrorSummary("agy usage decode failed: \(error.localizedDescription)"))
        }

        if let status = decoded.status, status.uppercased() != "SUCCESS" {
            throw SourceError.nonZeroExit(code: 1, summary: TextSanitizer.sanitizeErrorSummary("agy status: \(status)"))
        }

        let groups = (decoded.command?.data?.groups?.elements ?? []).filter { group in
            guard let name = group.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                return false
            }
            return true
        }

        let accountIDPrefix = extraAccount.map { "agy-\(TextSanitizer.safeAccountIDComponent($0.name))" } ?? "agy"
        let accountName = AgyAccountIdentity.fallbackName(forAccount: extraAccount?.name ?? AgyAccountDiscovery.reservedPrimaryName)

        return groups.map { group in
            let rawName = group.name ?? "Antigravity"
            let safeGroupID = TextSanitizer.safeAccountIDComponent(rawName)
            let poolMeta = normalizedGroup(rawName)
            let buckets = group.buckets?.elements ?? []

            let windows: [QuotaWindow] = buckets.enumerated().map { idx, bucket in
                let kind = windowKind(for: bucket.window)
                let fallbackLabel: String
                let fallbackKind: QuotaWindowFallbackKind?
                let fallbackIndex: Int?
                if let explicit = bucket.name ?? bucket.id {
                    fallbackLabel = TextSanitizer.sanitize(explicit)
                    fallbackKind = nil
                    fallbackIndex = nil
                } else {
                    fallbackLabel = "window-\(idx + 1)"
                    fallbackKind = kind == .modelScoped || kind == .custom || kind == .balance ? .window : nil
                    fallbackIndex = fallbackKind == nil ? nil : idx + 1
                }
                let label = windowLabel(for: kind, fallback: fallbackLabel)
                let sanitizedDescription = bucket.description.map { TextSanitizer.sanitize($0) }
                let metric: QuotaMetric
                if bucket.disabled == true {
                    metric = .disabled(reason: sanitizedDescription)
                } else if let remaining = bucket.remaining_fraction, remaining.isFinite {
                    let used = max(0, 1.0 - remaining)
                    metric = .utilization(usedFraction: used)
                } else {
                    metric = .unavailable
                }
                let resetAt = bucket.reset_time?.date
                let safeBucketID = bucket.id.map { TextSanitizer.safeAccountIDComponent($0) } ?? "\(safeGroupID)-\(idx)"
                return QuotaWindow(
                    id: safeBucketID,
                    label: label,
                    kind: kind,
                    fallbackKind: fallbackKind,
                    fallbackIndex: fallbackIndex,
                    metric: metric,
                    resetAt: resetAt,
                    humanDescription: sanitizedDescription
                )
            }
            .sorted { $0.kind.sortPriority < $1.kind.sortPriority }

            return QuotaAccount(
                id: "\(accountIDPrefix):\(safeGroupID)",
                source: .agy,
                provider: .antigravity,
                accountKind: .modelGroup,
                displayName: accountName,
                disambiguator: poolMeta.disambiguator,
                poolKind: poolMeta.poolKind,
                slotTag: nil,
                plan: nil,
                isActive: true,
                isPaused: false,
                needsReauth: false,
                health: .healthy,
                priority: nil,
                autoSwitchUsedThreshold: nil,
                quotaUnavailable: windows.isEmpty,
                upstreamUpdatedAt: fetchedAt,
                primaryWindows: windows,
                secondaryWindows: [],
                detailNote: group.description.map { TextSanitizer.sanitize($0) }
            )
        }
    }

    public static func applying(_ identity: AgyAccountIdentity, to accounts: [QuotaAccount]) -> [QuotaAccount] {
        accounts.map { account in
            QuotaAccount(
                id: account.id,
                source: account.source,
                provider: account.provider,
                accountKind: account.accountKind,
                displayName: identity.name,
                disambiguator: account.disambiguator,
                poolKind: account.poolKind,
                slotTag: account.slotTag,
                slotKind: account.slotKind,
                plan: identity.plan,
                isActive: account.isActive,
                isPaused: account.isPaused,
                needsReauth: account.needsReauth,
                health: account.health,
                priority: account.priority,
                autoSwitchUsedThreshold: account.autoSwitchUsedThreshold,
                quotaUnavailable: account.quotaUnavailable,
                upstreamUpdatedAt: account.upstreamUpdatedAt,
                primaryWindows: account.primaryWindows,
                secondaryWindows: account.secondaryWindows,
                detailNote: account.detailNote
            )
        }
    }

    public static func isGeminiPool(_ account: QuotaAccount) -> Bool {
        guard account.source == .agy, account.provider == .antigravity else { return false }
        if let kind = account.poolKind { return kind == .gemini }
        guard let separator = account.id.firstIndex(of: ":") else { return false }
        return geminiGroupNames.contains(account.id[account.id.index(after: separator)...].lowercased())
    }

    private static func normalizedGroup(_ rawName: String) -> (disambiguator: String?, poolKind: CompanionPoolKind?) {
        let lower = rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if geminiGroupNames.contains(lower) {
            return ("Gemini", .gemini)
        }
        if lower == "claude and gpt models" || lower == "claude & gpt" {
            return (nil, .claudeAndGPT)
        }
        return (TextSanitizer.sanitize(rawName), nil)
    }

    private static func windowKind(for rawWindow: String?) -> QuotaWindowKind {
        switch rawWindow?.lowercased() {
        case "5h", "five_hour", "fivehour":
            return .fiveHour
        case "weekly", "week", "7d":
            return .weekly
        case "monthly", "month", "30d":
            return .monthly
        case "daily", "day", "1d", "24h":
            return .daily
        default:
            return .custom
        }
    }

    private static func windowLabel(for kind: QuotaWindowKind, fallback: String) -> String {
        switch kind {
        case .fiveHour: return "5h"
        case .weekly: return "week"
        case .monthly: return "month"
        case .daily: return "day"
        case .modelScoped, .custom, .balance: return fallback
        }
    }
}
