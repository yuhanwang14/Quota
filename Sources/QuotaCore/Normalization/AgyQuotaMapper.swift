import Foundation

public enum AgyQuotaMapper {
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

        return groups.map { group in
            let rawName = group.name ?? "Antigravity"
            let safeGroupID = TextSanitizer.safeAccountIDComponent(rawName)
            let displayName = normalizedGroupDisplayName(rawName)
            let buckets = group.buckets?.elements ?? []

            let windows: [QuotaWindow] = buckets.enumerated().map { idx, bucket in
                let kind = windowKind(for: bucket.window)
                let fallbackLabel = TextSanitizer.sanitize(bucket.name ?? bucket.id ?? "窗口 \(idx + 1)")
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
                displayName: displayName,
                disambiguator: extraAccount?.label,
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

    private static func normalizedGroupDisplayName(_ rawName: String) -> String {
        let lower = rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "gemini models" || lower == "gemini" {
            return "Gemini"
        }
        if lower == "claude and gpt models" || lower == "claude & gpt" {
            return "Claude 与 GPT"
        }
        return TextSanitizer.sanitize(rawName)
    }

    private static func windowKind(for rawWindow: String?) -> QuotaWindowKind {
        switch rawWindow?.lowercased() {
        case "5h", "five_hour", "fivehour":
            return .fiveHour
        case "weekly", "week", "7d":
            return .weekly
        case "monthly", "month", "30d":
            return .monthly
        default:
            return .custom
        }
    }

    private static func windowLabel(for kind: QuotaWindowKind, fallback: String) -> String {
        switch kind {
        case .fiveHour: return "5h"
        case .weekly: return "周"
        case .monthly: return "月"
        case .modelScoped, .custom, .balance: return fallback
        }
    }
}
