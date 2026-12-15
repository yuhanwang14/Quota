import QuotaShared
import SwiftUI

extension CompanionProviderGroup {
    private static let otherTitle = LocalizedStringResource("shared.provider.other", table: "Shared")

    func displayName(locale: Locale) -> String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude"
        case .antigravity: "Antigravity"
        case .other: AppLocalization.string(Self.otherTitle, locale: locale)
        }
    }

    var displayName: String {
        displayName(locale: .current)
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
