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

    public static func automaticMultiplier(for account: QuotaAccount) -> Double {
        guard let plan = account.plan?.lowercased().trimmingCharacters(in: .whitespaces), !plan.isEmpty else {
            return 1
        }
        switch account.provider.visualGroup {
        case .claude:
            return claudeMultipliers[plan] ?? 1
        case .codex:
            return chatGPTMultipliers[plan] ?? 1
        case .antigravity, .other:
            return 1
        }
    }

    public static func formatMultiplier(_ multiplier: Double) -> String {
        let rounded = (multiplier * 100).rounded() / 100
        return rounded == rounded.rounded() ? "×\(Int(rounded))" : "×\(rounded)"
    }
}
