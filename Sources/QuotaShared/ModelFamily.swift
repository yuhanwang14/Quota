import Foundation

public enum CompanionModelFamily: String, Codable, Sendable, CaseIterable {
    case claude
    case gpt
    case gemini
    case qwen
    case glm
    case kimi
    case minimax
    case grok
    case other

    public static let ringFamilies: [Self] = [.claude, .gpt, .gemini]
    public static let additionalFamilies: [Self] = allCases.filter { $0 != .other && !ringFamilies.contains($0) }

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? .other
    }

    public var displayName: String {
        switch self {
        case .claude: "Claude"
        case .gpt: "GPT"
        case .gemini: "Gemini"
        case .qwen: "Qwen"
        case .glm: "GLM"
        case .kimi: "Kimi"
        case .minimax: "MiniMax"
        case .grok: "Grok"
        case .other: AppLocalization.string("family.other", bundle: .module)
        }
    }

    public func displayName(locale: Locale) -> String {
        self == .other ? AppLocalization.string("family.other", bundle: .module, locale: locale) : displayName
    }

    public func providerTitle(locale: Locale) -> String {
        switch self {
        case .glm: AppLocalization.string("family.glm.provider", bundle: .module, locale: locale)
        case .qwen: AppLocalization.string("family.qwen.provider", bundle: .module, locale: locale)
        default: displayName(locale: locale)
        }
    }

    var legacyFamily: Self { Self.ringFamilies.contains(self) ? self : .other }
    var usageBrand: Self? { self != .qwen && Self.additionalFamilies.contains(self) ? self : nil }

    public static func sections<Account>(
        for accounts: [Account],
        brand: (Account) -> Self?
    ) -> [(family: Self, accounts: [Account])] {
        let grouped = Dictionary(grouping: accounts) { account in
            guard let key = brand(account), additionalFamilies.contains(key) else { return Self.other }
            return key
        }
        return (additionalFamilies + [.other]).compactMap { family in
            grouped[family].map { (family, $0) }
        }
    }
}
