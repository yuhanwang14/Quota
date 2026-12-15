import Foundation

public enum PlanBadgeLevel: Equatable, Sendable {
    case entry
    case middle
    case top

    public init(multiplier: Double) {
        let safe = PlanCapacity.sanitizedMultiplier(multiplier)
        if safe >= 10 {
            self = .top
        } else if safe > 1 {
            self = .middle
        } else {
            self = .entry
        }
    }
}

public struct PlanBadge: Equatable, Sendable {
    public let title: String
    public let level: PlanBadgeLevel

    private static let chatGPTTitles: [String: String] = [
        "plus": "Plus",
        "prolite": "Pro Lite",
        "pro_lite": "Pro Lite",
        "pro": "Pro",
        "team": "Team",
        "business": "Business",
        "enterprise": "Enterprise",
        "free": "Free"
    ]

    private static let claudeTitles: [String: String] = [
        "default_claude_ai": "Pro",
        "pro": "Pro",
        "claude_pro": "Pro",
        "max_5x": "Max 5x",
        "default_claude_max_5x": "Max 5x",
        "max_20x": "Max 20x",
        "default_claude_max_20x": "Max 20x",
        "default_raven": "Team",
        "team": "Team",
        "team_standard": "Team",
        "team_premium": "Team Premium"
    ]

    private static let antigravityTitles: [String: String] = [
        "google ai ultra": "Ultra",
        "ultra": "Ultra",
        "google ai pro": "Pro",
        "pro": "Pro",
        "free": "Free",
        "antigravity starter quota": "Free"
    ]

    public init?(account: QuotaAccount) {
        guard let plan = account.plan?.trimmingCharacters(in: .whitespacesAndNewlines), !plan.isEmpty else {
            return nil
        }
        self.title = Self.knownTitles(for: account.provider.visualGroup)[plan.lowercased()] ?? Self.titleCased(plan)
        self.level = PlanBadgeLevel(multiplier: PlanCapacity.planMultiplier(for: account))
    }

    static func titleCased(_ plan: String) -> String {
        plan
            .split { $0 == "_" || $0 == "-" || $0.isWhitespace }
            .map { word in word.prefix(1).uppercased() + word.dropFirst() }
            .joined(separator: " ")
    }

    private static func knownTitles(for group: VisualProviderGroup) -> [String: String] {
        switch group {
        case .codex: return chatGPTTitles
        case .claude: return claudeTitles
        case .antigravity: return antigravityTitles
        case .other: return [:]
        }
    }
}
