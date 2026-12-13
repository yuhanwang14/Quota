import QuotaShared
import SwiftUI

extension CompanionProviderGroup {
    var displayName: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude"
        case .antigravity: "Antigravity"
        case .other: "其他"
        }
    }

    var family: CompanionModelFamily {
        switch self {
        case .codex: .gpt
        case .claude: .claude
        case .antigravity: .gemini
        case .other: .other
        }
    }
}
