import QuotaShared
import SwiftUI

public extension CompanionModelFamily {
    static let ringFamilies: [CompanionModelFamily] = [.claude, .gpt, .gemini]

    var localizedName: LocalizedStringResource {
        switch self {
        case .claude: LocalizedStringResource(stringLiteral: "Claude")
        case .gpt: LocalizedStringResource(stringLiteral: "GPT")
        case .gemini: LocalizedStringResource(stringLiteral: "Gemini")
        case .qwen: LocalizedStringResource(stringLiteral: "Qwen")
        case .other:
            LocalizedStringResource(
                "design.family.other",
                defaultValue: "Other",
                bundle: .atURL(Bundle.module.bundleURL)
            )
        }
    }

    func displayName(locale: Locale) -> String {
        switch self {
        case .claude: "Claude"
        case .gpt: "GPT"
        case .gemini: "Gemini"
        case .qwen: "Qwen"
        case .other: AppLocalization.string("design.family.other", bundle: .module, locale: locale)
        }
    }

    var displayName: String {
        displayName(locale: .current)
    }

    var color: Color {
        switch self {
        case .claude: .orange
        case .gpt: .blue
        case .gemini: .purple
        case .qwen: .mint
        case .other: .secondary
        }
    }
}

public extension CompanionAlertLevel {
    var color: Color? {
        switch self {
        case .none: nil
        case .amber: .orange
        case .red: .red
        }
    }

    var symbolName: String? {
        switch self {
        case .none: nil
        case .amber: "exclamationmark.triangle.fill"
        case .red: "exclamationmark.octagon.fill"
        }
    }
}
