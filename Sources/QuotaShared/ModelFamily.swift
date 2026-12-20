import Foundation

public enum CompanionModelFamily: String, Codable, Sendable, CaseIterable {
    case claude
    case gpt
    case gemini
    case grok
    case deepseek
    case qwen
    case glm
    case kimi
    case minimax
    case doubao
    case mimo
    case stepfun
    case hunyuan
    case ernie
    case longcat
    case mistral
    case llama
    case gemma
    case sonar
    case cohere
    case nova
    case phi
    case nemotron
    case granite
    case other

    public static let ringFamilies: [Self] = [.claude, .gpt, .gemini]
    public static let additionalFamilies: [Self] = allCases.filter { $0 != .other && !ringFamilies.contains($0) }

    static let originalUsageFamilies: Set<Self> = [.claude, .gpt, .gemini, .qwen, .glm, .kimi, .minimax, .grok, .other]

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
        case .deepseek: "DeepSeek"
        case .doubao: "Doubao"
        case .mimo: "MiMo"
        case .stepfun: "StepFun"
        case .hunyuan: "Hunyuan"
        case .ernie: "ERNIE"
        case .longcat: "LongCat"
        case .mistral: "Mistral"
        case .llama: "Llama"
        case .gemma: "Gemma"
        case .sonar: "Sonar"
        case .cohere: "Cohere"
        case .nova: "Nova"
        case .phi: "Phi"
        case .nemotron: "Nemotron"
        case .granite: "Granite"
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
        case .doubao: AppLocalization.string("family.doubao.provider", bundle: .module, locale: locale)
        case .mimo: AppLocalization.string("family.mimo.provider", bundle: .module, locale: locale)
        case .stepfun: AppLocalization.string("family.stepfun.provider", bundle: .module, locale: locale)
        case .hunyuan: AppLocalization.string("family.hunyuan.provider", bundle: .module, locale: locale)
        case .ernie: AppLocalization.string("family.ernie.provider", bundle: .module, locale: locale)
        case .longcat: AppLocalization.string("family.longcat.provider", bundle: .module, locale: locale)
        case .mistral: "Mistral AI"
        case .llama: "Meta Llama"
        case .gemma: "Google Gemma"
        case .sonar: "Perplexity Sonar"
        case .nova: "Amazon Nova"
        case .phi: "Microsoft Phi"
        case .nemotron: "NVIDIA Nemotron"
        case .granite: "IBM Granite"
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
