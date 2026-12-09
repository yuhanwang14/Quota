import Foundation

public enum PlanCapacity {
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

    public static func effectiveMultiplier(for account: QuotaAccount, overrides: [String: Double]) -> Double {
        overrides[account.id] ?? automaticMultiplier(for: account)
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
        let rounded = (multiplier * 100).rounded() / 100
        return rounded == rounded.rounded() ? "×\(Int(rounded))" : "×\(rounded)"
    }
}
