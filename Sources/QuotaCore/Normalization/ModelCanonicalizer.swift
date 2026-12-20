import Foundation
import QuotaShared

public enum ModelFamily: String, Codable, Sendable, CaseIterable {
    case claude
    case gpt
    case gemini
    case qwen
    case other

    public var localizedDisplayName: LocalizedStringResource {
        switch self {
        case .claude: return LocalizedStringResource(stringLiteral: "Claude")
        case .gpt: return LocalizedStringResource(stringLiteral: "GPT")
        case .gemini: return LocalizedStringResource(stringLiteral: "Gemini")
        case .qwen: return LocalizedStringResource(stringLiteral: "Qwen")
        case .other: return CoreL10n.resource("provider.group.other", defaultValue: "Other")
        }
    }

    public func displayName(locale: Locale) -> String {
        switch self {
        case .claude: return "Claude"
        case .gpt: return "GPT"
        case .gemini: return "Gemini"
        case .qwen: return "Qwen"
        case .other: return CoreL10n.string("provider.group.other", locale: locale)
        }
    }

    public var displayName: String {
        displayName(locale: .current)
    }
}

public enum ModelCanonicalizer {
    public static let unclassifiedID = "unclassified"
    private static let managedLocalID = "local-qwen4-35b-a3b-unbound"

    private static let unclassifiedNames: Set<String> = [
        "", "unknown", "context_history", "legacy-ambiguous", "unclassified"
    ]

    private static let effortSuffixes: Set<String> = ["low", "medium", "high", "xhigh"]

    private static let servingAliases: [String: String] = [
        "gemini-4-neon-a": "gemini-4-neon"
    ]

    private static let openaiPoolProviders: Set<String> = ["openai", "codex-native"]
    private static let anthropicPoolProviders: Set<String> = ["anthropic", "anthropic2", "anthropic-native", "claude-code"]

    public static func canonicalID(_ rawModel: String, provider: ProviderID? = nil) -> String {
        let isManagedLocal = provider.map { ModelPriceCatalog.isManagedLocalModel(provider: $0, model: rawModel) }
            ?? false
        if isManagedLocal {
            return managedLocalID
        }
        var name = TextSanitizer.sanitizeField(rawModel.trimmingCharacters(in: .whitespacesAndNewlines)).lowercased()
        if name == TextSanitizer.pathRedactedPlaceholder.lowercased() {
            return TextSanitizer.pathRedactedPlaceholder
        }
        if let slash = name.lastIndex(of: "/") {
            name = String(name[name.index(after: slash)...])
        }

        var parts = name.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        while parts.count > 1, let last = parts.last, isDateSuffix(last) || effortSuffixes.contains(last) {
            parts.removeLast()
            if effortSuffixes.contains(last), parts.count > 1, parts.last == "tiered" {
                parts.removeLast()
            }
        }
        name = parts.joined(separator: "-")
        name = servingAliases[name] ?? name

        return unclassifiedNames.contains(name) ? unclassifiedID : name
    }

    private static func isDateSuffix(_ part: String) -> Bool {
        part.count == 8 && part.allSatisfy(\.isNumber)
    }

    public static func family(ofCanonicalID id: String) -> ModelFamily {
        if id == managedLocalID { return .qwen }
        if id.hasPrefix("claude-") {
            return .claude
        }
        if id.hasPrefix("gpt-") {
            return .gpt
        }
        let characters = Array(id)
        if characters.count > 1, characters[0] == "o", characters[1].isNumber {
            return .gpt
        }
        if id.hasPrefix("gemini-") {
            return .gemini
        }
        return .other
    }

    public static func displayName(forCanonicalID id: String, locale: Locale = .current) -> String {
        let safeID = TextSanitizer.sanitizeField(id)
        if safeID == unclassifiedID {
            return CoreL10n.string("common.unclassified", locale: locale)
        }
        if safeID == TextSanitizer.pathRedactedPlaceholder {
            return safeID
        }
        if safeID == managedLocalID {
            return "Qwen4 35B"
        }
        let parts = safeID.split(separator: "-").map(String.init)
        guard !parts.isEmpty else {
            return safeID
        }
        if safeID == "auto-intelligence" {
            return "Auto Intelligence"
        }
        if parts[0].hasPrefix("qwen") {
            let suffix = parts[0].dropFirst(4)
            if suffix.isEmpty || suffix.first?.isNumber == true {
                let tail = parts.dropFirst().map(\.capitalized).joined(separator: " ")
                let head = suffix.isEmpty ? "Qwen" : "Qwen\(suffix)"
                return tail.isEmpty ? head : "\(head) \(tail)"
            }
        }
        if parts[0].count >= 2, parts[0].first == "o", parts[0].dropFirst().allSatisfy(\.isNumber) {
            let head = "O\(parts[0].dropFirst())"
            let tail = parts.dropFirst().map(\.capitalized).joined(separator: " ")
            return tail.isEmpty ? head : "\(head) \(tail)"
        }
        guard parts.count >= 2 else {
            return safeID
        }

        switch parts[0] {
        case "claude":
            let versionParts = parts.dropFirst(2)
            guard parts.count >= 3, parts.count <= 4, versionParts.allSatisfy({ $0.allSatisfy(\.isNumber) }) else {
                return safeID
            }
            return "Claude \(parts[1].capitalized) \(versionParts.joined(separator: "."))"
        case "gpt":
            if parts[1].first?.isNumber == true {
                let variant = parts.dropFirst(2).map(\.capitalized).joined(separator: " ")
                return variant.isEmpty ? "GPT-\(parts[1])" : "GPT-\(parts[1]) \(variant)"
            }
            let tail = parts.dropFirst().map(\.capitalized).joined(separator: " ")
            return "GPT \(tail)"
        case "gemini":
            guard parts[1].first?.isNumber == true else {
                return safeID
            }
            let variant = parts.dropFirst(2).map(\.capitalized).joined(separator: " ")
            return variant.isEmpty ? "Gemini \(parts[1])" : "Gemini \(parts[1]) \(variant)"
        case "deepseek":
            let tail = parts.dropFirst().map(\.capitalized).joined(separator: " ")
            return "DeepSeek \(tail)"
        case "glm":
            if parts[1].first?.isNumber == true {
                let variant = parts.dropFirst(2).map(\.capitalized).joined(separator: " ")
                return variant.isEmpty ? "GLM-\(parts[1])" : "GLM-\(parts[1]) \(variant)"
            }
            let tail = parts.dropFirst().map(\.capitalized).joined(separator: " ")
            return "GLM \(tail)"
        case "grok":
            let tail = parts.dropFirst().map(\.capitalized).joined(separator: " ")
            return "Grok \(tail)"
        case "kimi":
            let tail = parts.dropFirst().map(\.capitalized).joined(separator: " ")
            return "Kimi \(tail)"
        case "codex":
            let tail = parts.dropFirst().map(\.capitalized).joined(separator: " ")
            return "Codex \(tail)"
        case "ox":
            let tail = parts.dropFirst().map(\.capitalized).joined(separator: " ")
            return "OX \(tail)"
        default:
            return safeID
        }
    }

    public static func canonicalProviderKey(_ provider: ProviderID) -> String {
        if openaiPoolProviders.contains(provider.rawValue) {
            return "openai"
        }
        if anthropicPoolProviders.contains(provider.rawValue) {
            return "anthropic"
        }
        return provider.rawValue
    }

    public static func providerDisplayName(forKey key: String, locale: Locale = .current) -> String {
        let normalized = TextSanitizer.sanitizeField(key.trimmingCharacters(in: .whitespacesAndNewlines)).lowercased()
        switch normalized {
        case "openai": return "OpenAI"
        case "codex-native": return CoreL10n.string("source.codex_native", locale: locale)
        case "anthropic": return "Anthropic"
        case "anthropic2": return CoreL10n.string("provider.anthropic_slot2", locale: locale)
        case "anthropic-native": return CoreL10n.string("provider.anthropic_native", locale: locale)
        case "claude-code": return "Claude Code"
        case "google-antigravity", "antigravity": return "Antigravity"
        case "agy": return "agy"
        case "cursor": return "Grok Build (Cursor)"
        case "deepseek": return "DeepSeek"
        case "splash-local": return "Splash"
        case "zai": return "Z.ai"
        case "xai": return "xAI"
        case "opencode-go": return "OpenCode Go"
        case "opencode-free": return "OpenCode Free"
        case "unknown", "": return CoreL10n.string("common.unclassified", locale: locale)
        default: return normalized
        }
    }
}
