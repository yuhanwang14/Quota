import Foundation
import QuotaShared

struct LossyDecodableArray<Element: Decodable>: Decodable {
    let elements: [Element]

    private struct FailableBox: Decodable {
        let value: Element?
        init(from decoder: Decoder) {
            self.value = try? Element(from: decoder)
        }
    }

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var decoded: [Element] = []
        while !container.isAtEnd {
            if let box = try? container.decode(FailableBox.self) {
                if let value = box.value {
                    decoded.append(value)
                }
            } else {
                _ = try? container.decode(DummySkip.self)
            }
        }
        self.elements = decoded
    }

    private struct DummySkip: Decodable {}
}

public enum OcxQuotaMapper {
    private struct RawResponse: Decodable {
        let accounts: LossyDecodableArray<RawAccount>?
    }

    private struct RawAccount: Decodable {
        let provider: String?
        let type: String?
        let id: String?
        let slotKind: String?
        let label: String?
        let masked: String?
        let email: String?
        let plan: String?
        let active: Bool?
        let paused: Bool?
        let needsReauth: Bool?
        let health: String?
        let priority: Int?
        let autoSwitchThresholdOverride: Double?
        let quotaUnavailable: Bool?
        let quotaReadAt: FlexibleTimestamp?
        let quota: RawQuota?
    }

    private struct RawQuota: Decodable {
        let updatedAt: FlexibleTimestamp?
        let fiveHourPercent: Double?
        let fiveHourResetAt: FlexibleTimestamp?
        let weeklyPercent: Double?
        let weeklyResetAt: FlexibleTimestamp?
        let monthlyPercent: Double?
        let monthlyResetAt: FlexibleTimestamp?
        let customWindows: LossyDecodableArray<RawCustomWindow>?
        let displayWindows: LossyDecodableArray<RawDisplayWindow>?
    }

    private struct RawCustomWindow: Decodable {
        let label: String?
        let percent: Double?
        let resetAt: FlexibleTimestamp?
    }

    private struct RawDisplayWindow: Decodable {
        let label: String?
        let scope: String?
        let percent: Double?
        let resetAt: FlexibleTimestamp?
        let weeklyAllowancePercent: Double?
    }

    public static func map(jsonData: Data) throws -> [QuotaAccount] {
        let decoded: RawResponse
        do {
            decoded = try JSONDecoder().decode(RawResponse.self, from: jsonData)
        } catch {
            throw SourceError.decodeFailed(summary: TextSanitizer.sanitizeErrorSummary("ocx quota decode failed: \(error.localizedDescription)"))
        }

        let rawAccounts = (decoded.accounts?.elements ?? []).filter { raw in
            guard let provider = raw.provider, !provider.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let id = raw.id, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                return false
            }
            return true
        }

        var apiKeyCountsByName: [String: Int] = [:]
        for raw in rawAccounts where isApiKey(raw) {
            let provider = ProviderID(rawValue: raw.provider ?? "")
            let name = provider.vendorDisplayName(locale: Locale(identifier: "en"))
            apiKeyCountsByName[name, default: 0] += 1
        }

        var nameCountsByGroup: [String: [String: Int]] = [:]
        let resolvedNames: [(name: String, kind: AccountDisplayNameKind)] = rawAccounts.map { raw in
            let provider = ProviderID(rawValue: TextSanitizer.sanitizeField(raw.provider ?? ""))
            let name = provider.vendorDisplayName(locale: Locale(identifier: "en"))
            let resolved = resolveBaseDisplayName(raw: raw, provider: provider, apiKeyCount: apiKeyCountsByName[name] ?? 0)
            nameCountsByGroup[provider.visualGroupKey, default: [:]][resolved.name, default: 0] += 1
            return resolved
        }

        return zip(rawAccounts, resolvedNames).map { raw, resolvedName in
            let displayName = resolvedName.name
            let provider = ProviderID(rawValue: TextSanitizer.sanitizeField(raw.provider ?? ""))
            let rawID = (raw.id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let safeID = TextSanitizer.safeAccountIDComponent(rawID)
            let groupNameCounts = nameCountsByGroup[provider.visualGroupKey] ?? [:]
            let isDuplicateName = (groupNameCounts[displayName] ?? 0) > 1

            let accountKind = resolveAccountKind(raw: raw, provider: provider)
            let slotKind = resolveSlotKind(raw: raw, provider: provider)

            let disambiguator: String?
            if isApiKey(raw) {
                disambiguator = nil
            } else if isDuplicateName {
                disambiguator = TextSanitizer.sanitize(String(safeID.prefix(6)))
            } else {
                disambiguator = nil
            }

            let health = mapHealth(raw.health)
            let threshold = raw.autoSwitchThresholdOverride.map { value in
                let normalized = value > 1.0 ? value / 100.0 : value
                return min(max(normalized, 0), 1)
            }
            let upstreamUpdatedAt = raw.quota?.updatedAt?.date ?? raw.quotaReadAt?.date

            let (primaryWindows, secondaryWindows) = buildWindows(quota: raw.quota)
            let unavailable = (raw.quotaUnavailable ?? false) || (primaryWindows.isEmpty && secondaryWindows.isEmpty)

            return QuotaAccount(
                id: "ocx:\(provider.rawValue):\(safeID)",
                source: .ocx,
                provider: provider,
                accountKind: accountKind,
                displayName: displayName,
                displayNameKind: resolvedName.kind,
                disambiguator: disambiguator,
                slotTag: nil,
                slotKind: slotKind,
                plan: raw.plan.map { TextSanitizer.sanitizeField($0) },
                isActive: raw.active ?? false,
                isPaused: raw.paused ?? false,
                needsReauth: raw.needsReauth ?? false,
                health: health,
                priority: raw.priority,
                autoSwitchUsedThreshold: threshold,
                quotaUnavailable: unavailable,
                upstreamUpdatedAt: upstreamUpdatedAt,
                primaryWindows: primaryWindows,
                secondaryWindows: secondaryWindows,
                detailNote: nil
            )
        }
    }

    private static func isApiKey(_ raw: RawAccount) -> Bool {
        if raw.type?.lowercased() == "api-key" { return true }
        if let masked = raw.masked, !masked.isEmpty { return true }
        return false
    }

    private static func resolveBaseDisplayName(
        raw: RawAccount,
        provider: ProviderID,
        apiKeyCount: Int
    ) -> (name: String, kind: AccountDisplayNameKind) {
        let vendorName = provider.vendorDisplayName(locale: Locale(identifier: "en"))
        if isApiKey(raw) {
            let base = "\(vendorName) API"
            if apiKeyCount > 1, let id = raw.id {
                let tag = provider.quotaBrand == nil
                    ? String(TextSanitizer.safeAccountIDComponent(id).prefix(4))
                    : TextSanitizer.providerAccountTag(provider: provider, id: id)
                return ("\(base) #\(tag)", .vendorAPIKey)
            }
            return (base, .vendorAPIKey)
        }

        if let maskedEmail = raw.email.flatMap(TextSanitizer.maskedEmailLocalPart)
            ?? raw.label.flatMap(TextSanitizer.maskedEmailLocalPart) {
            return (maskedEmail, .explicit)
        }

        return (vendorName, .vendor)
    }

    private static func resolveAccountKind(raw: RawAccount, provider: ProviderID) -> AccountKind {
        if isApiKey(raw) { return .apiKey }
        if provider == .openai || raw.type?.lowercased() == "codex" {
            if raw.slotKind == "native-main" || raw.id == "__main__" {
                return .codexNative
            }
            return .codexPool
        }
        return .oauth
    }

    private static func resolveSlotKind(raw: RawAccount, provider: ProviderID) -> CompanionSlotKind? {
        if provider == .openai || raw.type?.lowercased() == "codex" {
            if raw.slotKind == "native-main" || raw.id == "__main__" {
                return .native
            }
            if raw.slotKind == "pool" {
                return .pool
            }
            return nil
        }
        if provider == .anthropic { return .slot(1) }
        if provider == .anthropic2 { return .slot(2) }
        return nil
    }

    private static func mapHealth(_ raw: String?) -> AccountHealth {
        guard let raw else { return .unknown }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .unknown }
        let lower = trimmed.lowercased()
        if lower == "healthy" {
            return .healthy
        }
        let sanitized = TextSanitizer.sanitize(trimmed)
        if lower.contains("degrad") || lower.contains("warn") || lower.contains("rate") {
            return .degraded(sanitized)
        }
        if lower.contains("error") || lower.contains("unhealthy") || lower.contains("fail") || lower.contains("invalid") {
            return .error(sanitized)
        }
        return .degraded(sanitized)
    }

    private static func buildWindows(quota: RawQuota?) -> (primary: [QuotaWindow], secondary: [QuotaWindow]) {
        guard let quota else { return ([], []) }
        var primary: [QuotaWindow] = []
        var secondary: [QuotaWindow] = []

        if let pct = quota.fiveHourPercent, pct.isFinite {
            primary.append(QuotaWindow(
                id: "5h",
                label: "5h",
                kind: .fiveHour,
                metric: .utilization(usedFraction: max(0, pct / 100.0)),
                resetAt: quota.fiveHourResetAt?.date
            ))
        }

        if let pct = quota.weeklyPercent, pct.isFinite {
            primary.append(QuotaWindow(
                id: "weekly",
                label: "week",
                kind: .weekly,
                metric: .utilization(usedFraction: max(0, pct / 100.0)),
                resetAt: quota.weeklyResetAt?.date
            ))
        }

        if let pct = quota.monthlyPercent, pct.isFinite {
            primary.append(QuotaWindow(
                id: "monthly",
                label: "month",
                kind: .monthly,
                metric: .utilization(usedFraction: max(0, pct / 100.0)),
                resetAt: quota.monthlyResetAt?.date
            ))
        }

        let rawCustoms = quota.customWindows?.elements ?? []
        var customConverted: [QuotaWindow] = []
        for (idx, item) in rawCustoms.enumerated() {
            let trimmed = item.label?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawLabel = (trimmed?.isEmpty == false ? trimmed : nil) ?? "custom-\(idx + 1)"
            let label = TextSanitizer.sanitize(rawLabel)
            let fallbackKind: QuotaWindowFallbackKind? = (trimmed == nil || trimmed?.isEmpty == true) ? .custom : nil
            let fallbackIndex: Int? = fallbackKind == nil ? nil : idx + 1
            let resetAt = item.resetAt?.date
            let metric = parseCustomMetric(label: label, percent: item.percent)
            let kind: QuotaWindowKind
            if case .balance = metric {
                kind = .balance
            } else {
                kind = .custom
            }
            customConverted.append(QuotaWindow(
                id: "custom-\(idx)-\(label)",
                label: label,
                kind: kind,
                fallbackKind: fallbackKind,
                fallbackIndex: fallbackIndex,
                metric: metric,
                resetAt: resetAt
            ))
        }

        if primary.isEmpty {
            primary.append(contentsOf: customConverted)
        } else {
            secondary.append(contentsOf: customConverted)
        }

        let rawDisplays = quota.displayWindows?.elements ?? []
        for (idx, item) in rawDisplays.enumerated() {
            let trimmed = item.label?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawLabel = (trimmed?.isEmpty == false ? trimmed : nil) ?? "subwindow-\(idx + 1)"
            let label = TextSanitizer.sanitize(rawLabel)
            let fallbackKind: QuotaWindowFallbackKind? = (trimmed == nil || trimmed?.isEmpty == true) ? .subwindow : nil
            let fallbackIndex: Int? = fallbackKind == nil ? nil : idx + 1
            let kind: QuotaWindowKind = (item.scope?.lowercased() == "model") ? .modelScoped : .custom
            let metric: QuotaMetric
            if let pct = item.percent, pct.isFinite {
                metric = .utilization(usedFraction: max(0, pct / 100.0))
            } else {
                metric = .unavailable
            }
            let allowance = item.weeklyAllowancePercent.map { min(max($0 / 100.0, 0), 1) }
            secondary.append(QuotaWindow(
                id: "display-\(idx)-\(label)",
                label: label,
                kind: kind,
                fallbackKind: fallbackKind,
                fallbackIndex: fallbackIndex,
                metric: metric,
                resetAt: item.resetAt?.date,
                weeklyAllowanceFraction: allowance
            ))
        }

        return (primary, secondary)
    }

    static func parseCustomMetric(label: String, percent: Double?) -> QuotaMetric {
        let lower = label.lowercased()
        if lower.contains("unlimited") {
            return .unlimited(label: label)
        }

        let isBalanceLabel = lower.contains("balance") || lower.contains("prepaid")
        if isBalanceLabel {
            let extracted = extractBalanceInfo(from: label)
            return .balance(
                displayAmount: extracted.displayAmount,
                isZero: extracted.isZero,
                currency: extracted.currency,
                amount: extracted.amount,
                grantedAmount: nil
            )
        }

        if let percent, percent.isFinite {
            return .utilization(usedFraction: max(0, percent / 100.0))
        }
        return .unavailable
    }

    private struct BalanceExtraction {
        let displayAmount: String
        let currency: String?
        let amount: Double?
        let isZero: Bool
    }

    private static func extractBalanceInfo(from label: String) -> BalanceExtraction {
        let candidate: String
        if let open = label.firstIndex(of: "("),
           let close = label[open...].firstIndex(of: ")"),
           close > label.index(after: open) {
            candidate = String(label[label.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
        } else {
            candidate = label
        }

        let currency: String?
        if candidate.contains("$") || label.uppercased().contains("USD") {
            currency = "USD"
        } else if candidate.contains("¥") || label.uppercased().contains("CNY") || label.uppercased().contains("RMB") {
            currency = "CNY"
        } else if candidate.contains("€") || label.uppercased().contains("EUR") {
            currency = "EUR"
        } else {
            currency = nil
        }

        let numericChars = candidate.filter { ($0 >= "0" && $0 <= "9") || $0 == "." || $0 == "-" }
        let amount = Double(numericChars)
        let isZero = amount.map { abs($0) < 1e-9 } ?? false
        let displayAmount = candidate.isEmpty ? label : candidate
        return BalanceExtraction(displayAmount: displayAmount, currency: currency, amount: amount, isZero: isZero)
    }

    public static func sanitizeEmail(_ email: String) -> String {
        TextSanitizer.sanitize(email.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
