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
        let quotaUnknownReason: String?
        let quota: OcxQuotaWindows?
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
            let threshold = raw.autoSwitchThresholdOverride.flatMap { value -> Double? in
                guard value.isFinite, value > 0, value <= 100 else { return nil }
                return value / 100
            }
            let upstreamUpdatedAt = raw.quota?.updatedAt?.date ?? raw.quotaReadAt?.date

            let (primaryWindows, secondaryWindows) = raw.quota?.windows(for: provider) ?? ([], [])
            let unavailable = raw.quotaUnavailable == true || raw.quotaUnknownReason == "read_failed"
                || (primaryWindows.isEmpty && secondaryWindows.isEmpty)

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
            let base = provider.apiAccountTitle(locale: Locale(identifier: "en"))
            if apiKeyCount > 1, let id = raw.id {
                let tag = TextSanitizer.providerAccountTag(provider: provider, id: id)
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

    public static func sanitizeEmail(_ email: String) -> String {
        TextSanitizer.sanitize(email.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
