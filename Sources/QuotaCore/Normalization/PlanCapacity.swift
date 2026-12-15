import Foundation

public enum PlanCapacity {
    public static let defaultMultiplier: Double = 1
    public static let maximumMultiplier: Double = 1_000_000
    public static let selectableMultipliers: [Double] = [1, 1.25, 5, 6.25, 10, 20, 50]

    private static let claudeMultipliers: [String: Double] = [
        "default_claude_ai": 1,
        "pro": 1,
        "claude_pro": 1,
        "max_5x": 5,
        "default_claude_max_5x": 5,
        "max_20x": 10,
        "default_claude_max_20x": 10,
        "ultra": 10,
        "default_raven": 1.25,
        "team": 1.25,
        "team_standard": 1.25,
        "team_premium": 6.25
    ]

    private static let chatGPTMultipliers: [String: Double] = [
        "plus": 1,
        "prolite": 10,
        "pro_lite": 10,
        "pro": 20,
        "team": 1,
        "business": 1,
        "enterprise": 1
    ]

    private static let antigravityGeminiMultipliers: [String: Double] = [
        "free": 1,
        "antigravity starter quota": 1,
        "google ai pro": 1,
        "pro": 1,
        "google ai ultra": 20,
        "ultra": 20
    ]

    public static func isValidMultiplier(_ multiplier: Double) -> Bool {
        multiplier.isFinite && multiplier > 0 && multiplier <= maximumMultiplier
    }

    public static func sanitizedMultiplier(
        _ multiplier: Double,
        fallback: Double = defaultMultiplier
    ) -> Double {
        if isValidMultiplier(multiplier) {
            return multiplier
        }
        return isValidMultiplier(fallback) ? fallback : defaultMultiplier
    }

    public static func effectiveMultiplier(for account: QuotaAccount, overrides: [String: Double]) -> Double {
        let fallback = automaticMultiplier(for: account)
        guard let override = overrides[account.id] else {
            return fallback
        }
        return sanitizedMultiplier(override, fallback: fallback)
    }

    public static func automaticMultiplier(for account: QuotaAccount) -> Double {
        switch account.provider.visualGroup {
        case .antigravity:
            return AgyQuotaMapper.isGeminiPool(account) ? planMultiplier(for: account) : 1
        case .claude, .codex, .other:
            return planMultiplier(for: account)
        }
    }

    public static func planMultiplier(for account: QuotaAccount) -> Double {
        guard let plan = account.plan?.lowercased().trimmingCharacters(in: .whitespaces), !plan.isEmpty else {
            return 1
        }
        switch account.provider.visualGroup {
        case .claude:
            return claudeMultipliers[plan] ?? 1
        case .codex:
            return chatGPTMultipliers[plan] ?? 1
        case .antigravity:
            return antigravityGeminiMultipliers[plan] ?? 1
        case .other:
            return 1
        }
    }

    public static func formatMultiplier(_ multiplier: Double) -> String {
        let safe = sanitizedMultiplier(multiplier)
        let scaled = safe * 100
        guard scaled.isFinite else {
            return "×1"
        }
        let rounded = scaled.rounded() / 100
        if rounded == rounded.rounded(), let integerValue = Int(exactly: rounded) {
            return "×\(integerValue)"
        }
        return "×\(rounded)"
    }
}
