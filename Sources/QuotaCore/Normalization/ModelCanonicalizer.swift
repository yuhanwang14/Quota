import Foundation
import QuotaShared

public typealias ModelFamily = CompanionModelFamily

public enum ModelCanonicalizer {
    public static let unclassifiedID = "unclassified"
    private static let managedLocalID = "local-qwen4-35b-a3b-unbound"

    private static let unclassifiedNames: Set<String> = [
        "", "unknown", "context_history", "legacy-ambiguous", "unclassified"
    ]

    private static let effortSuffixes: Set<String> = ["low", "medium", "high", "xhigh"]

    private static let servingAliases: [String: String] = [
        "gemini-4-neon-a": "gemini-4-neon",
        "gemini-4-helium": "gemini-helium",
        "gemini-4-helium-minimal": "gemini-helium",
        "gemini-helium-minimal": "gemini-helium"
    ]

    private static let openaiPoolProviders: Set<String> = ["openai", "codex-native"]
    private static let anthropicPoolProviders: Set<String> = ["anthropic", "anthropic2", "anthropic-native", "claude-code"]

    private static let kimiServices: Set<String> = ["kimi", "kimi-code", "kimi-responses"]
    private static let kimiShortNames: Set<String> = [
        "k3", "k3[1m]", "k3-256k", "k3.1-pro", "k3.1-pro-highspeed", "k3.2-flash"
    ]
    private static let umansNames: Set<String> = [
        "umans-kimi-k2.7", "umans-glm-5.1", "umans-glm-5.2", "umans-glm-5.3", "umans-glm-5.3-flash",
        "umans-qwen3.6-35b-a3b"
    ]

    private static func usageName(_ model: String, service: String?) -> String {
        if let service, kimiServices.contains(service), kimiShortNames.contains(model) {
            return "kimi-" + model
        }
        if umansNames.contains(model) {
            return String(model.dropFirst("umans-".count))
        }
        return model
    }

    private static func knownNamespace(_ name: String) -> Bool {
        QuotaService.resolve(name) != nil || openaiPoolProviders.contains(name)
            || anthropicPoolProviders.contains(name) || name == "antigravity" || name == "agy"
    }

    private static func modelComponent(_ name: String, provider: ProviderID?) -> String {
        let leaf = name.lastIndex(of: "/").map { String(name[name.index(after: $0)...]) } ?? name
        guard let colon = name.firstIndex(of: ":") else { return leaf }
        let prefix = name[..<colon]
        let start = prefix.lastIndex(of: "/").map { name.index(after: $0) } ?? name.startIndex
        let namespace = String(prefix[start...])
        guard knownNamespace(namespace) else { return String(name[start...]) }
        let suffix = name[name.index(after: colon)...]
        if suffix.contains("/") { return leaf }
        if provider == nil {
            guard let family = additionalFamily(for: suffix),
                  ProviderID(rawValue: namespace).modelNamespace == family else { return leaf }
            return String(suffix)
        }
        let model = usageName(String(suffix), service: namespace)
        return directFamily(model) == .other ? leaf : model
    }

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
        name = modelComponent(name, provider: provider)

        var parts = name.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        while parts.count > 1, let last = parts.last, isDateSuffix(last) || effortSuffixes.contains(last) {
            parts.removeLast()
            if effortSuffixes.contains(last), parts.count > 1, parts.last == "tiered" {
                parts.removeLast()
            }
        }
        name = parts.joined(separator: "-")
        name = servingAliases[name] ?? name
        if let provider { name = usageName(name, service: provider.rawValue) }

        return unclassifiedNames.contains(name) ? unclassifiedID : name
    }

    static func usageID(for row: UsageModelRow) -> String {
        let id = canonicalID(row.model, provider: row.provider)
        guard let resolved = row.resolvedModel, family(ofCanonicalID: id) == .other else { return id }
        let actual = canonicalID(resolved, provider: row.provider)
        guard actual != managedLocalID, family(ofCanonicalID: actual) != .other else { return id }
        return actual
    }

    private static func isDateSuffix(_ part: String) -> Bool {
        part.count == 8 && part.allSatisfy(\.isNumber)
    }

    public static func family(ofCanonicalID id: String) -> ModelFamily {
        if id == managedLocalID { return .qwen }
        if let colon = id.firstIndex(of: ":") {
            let namespace = String(id[..<colon])
            let suffix = String(id[id.index(after: colon)...])
            if knownNamespace(namespace), suffix.wholeMatch(of: #/[0-9]+(?:\.[0-9]+)?[bm](?:-[a-z0-9_.-]+)?/#) == nil {
                return directFamily(usageName(suffix, service: namespace))
            }
        }
        return directFamily(usageName(id, service: nil))
    }

    private static func directFamily(_ id: String) -> ModelFamily {
        if let additional = additionalFamily(for: id[...]) { return additional }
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

    private static func additionalFamily(for model: Substring) -> ModelFamily? {
        var name = model
        if let dot = name.firstIndex(of: "."), ["us", "eu", "apac", "global"].contains(String(name[..<dot])) {
            name = name[name.index(after: dot)...]
        }
        func numbered(_ prefix: String) -> Bool {
            name.hasPrefix(prefix) && name.dropFirst(prefix.count).first?.isNumber == true
        }
        func matches(_ prefix: String) -> Bool {
            guard name.hasPrefix(prefix) else { return false }
            guard let next = name.dropFirst(prefix.count).first else { return true }
            return next.isNumber || next.isWhitespace || next == "-" || next == "_" || next == ":" || next == "."
        }
        switch name.first {
        case "g" where matches("grok"): return .grok
        case "d" where matches("deepseek") || matches("deep-seek"): return .deepseek
        case "q" where matches("qwen") || matches("qwq") || matches("qvq"): return .qwen
        case "c" where matches("chatglm"), "g" where matches("glm"): return .glm
        case "k" where matches("kimi"), "m" where matches("moonshot"): return .kimi
        case "m" where matches("minimax"): return .minimax
        case "d" where matches("doubao"), "b" where matches("bytedance-seed"): return .doubao
        case "m" where matches("mimo"), "x" where matches("xiaomi-mimo"): return .mimo
        case "s" where numbered("step-") || numbered("step") || matches("stepfun"): return .stepfun
        case "h" where matches("hunyuan") || matches("hy4.1-flash") || matches("hy4-flash"),
             "t" where matches("tencent-hunyuan"): return .hunyuan
        case "e" where matches("ernie"), "w" where matches("wenxin"): return .ernie
        case "l" where matches("longcat"): return .longcat
        case "l" where numbered("ling-"): return .ling
        case "m" where matches("mistral") || matches("ministral") || matches("mixtral") || matches("magistral"),
             "c" where matches("codestral"), "d" where matches("devstral"),
             "p" where matches("pixtral"), "v" where matches("voxtral"): return .mistral
        case "n" where matches("nemotron") || matches("nvidia-nemotron"): return .nemotron
        case "l" where matches("llama"), "m" where matches("meta-llama") || matches("meta.llama"),
             "c" where matches("codellama"):
            if name.contains("-nemotron-") || name.hasSuffix("-nemotron") { return .nemotron }
            return .llama
        case "g" where matches("gemma"), "c" where matches("codegemma"),
             "f" where matches("functiongemma"): return .gemma
        case "s" where matches("sonar"), "p" where matches("pplx") || matches("perplexity-sonar"): return .sonar
        case "c" where matches("cohere.command") || matches("command-r") || matches("command-a")
            || matches("command-light") || matches("command-nightly"): return .cohere
        case "a" where matches("amazon.nova") || matches("amazon-nova"),
             "n" where matches("nova-pro") || matches("nova-lite") || matches("nova-micro")
            || matches("nova-premier") || numbered("nova-"): return .nova
        case "p" where numbered("phi-") || numbered("phi") || matches("phi-mini"): return .phi
        case "g" where matches("granite"), "i" where matches("ibm-granite"): return .granite
        default: return nil
        }
    }

    public static func displayName(forCanonicalID id: String, locale: Locale = .current) -> String {
        let safeID = TextSanitizer.sanitizeField(id)
        if safeID == unclassifiedID {
            return CoreL10n.string("common.unclassified", locale: locale)
        }
        if safeID == TextSanitizer.pathRedactedPlaceholder {
            return safeID
        }
        switch safeID {
        case managedLocalID: return "Qwen4 35B"
        case "auto-intelligence": return "Auto Intelligence"
        case "gemini-helium": return "Gemini Helium"
        case "gemini-pro-orchestrator": return "Gemini Pro Orchestrator"
        case "gemini-pro-orchestrator-neon": return "Gemini Pro Orchestrator Neon"
        case "glm-5.3-flashx": return "GLM-5.3 FlashX"
        case "hy4.1-flash": return "Hy4.1 Flash"
        case "hy4-flash": return "Hy4 Flash"
        case "hy4.1-flash-int4": return "Hy4.1 Flash INT4"
        default: break
        }
        let parts = safeID.split(separator: "-").map(String.init)
        guard !parts.isEmpty else {
            return safeID
        }
        if let space = safeID.firstIndex(of: " "), let family = additionalFamily(for: safeID[...]),
           safeID[..<space] == family.rawValue {
            return family.displayName(locale: locale) + safeID[space...].capitalized
        }
        if let family = ModelFamily(rawValue: parts[0]), family != .glm,
           ModelFamily.additionalFamilies.contains(family) {
            return ([family.displayName] + parts.dropFirst().map(\.capitalized)).joined(separator: " ")
        }
        switch parts[0] {
        case "moonshot", "command", "step", "codestral", "devstral", "mixtral", "ministral",
             "magistral", "pixtral", "voxtral":
            return parts.map(\.capitalized).joined(separator: " ")
        default: break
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
        case "glm":
            if parts[1].first?.isNumber == true {
                let variant = parts.dropFirst(2).map(\.capitalized).joined(separator: " ")
                return variant.isEmpty ? "GLM-\(parts[1])" : "GLM-\(parts[1]) \(variant)"
            }
            let tail = parts.dropFirst().map(\.capitalized).joined(separator: " ")
            return "GLM \(tail)"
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
        case "claude-project": return "Claude Code"
        case "claude-desktop": return "Claude Desktop"
        case "open-code": return "OpenCode"
        case "pi-agent": return "Pi"
        case "vs-code": return "VS Code"
        case "cc-switch": return "CC Switch"
        case "openai": return "OpenAI"
        case "codex-native": return CoreL10n.string("source.codex_native", locale: locale)
        case "anthropic": return "Anthropic"
        case "anthropic2": return CoreL10n.string("provider.anthropic_slot2", locale: locale)
        case "anthropic-native": return CoreL10n.string("provider.anthropic_native", locale: locale)
        case "claude-code": return "Claude Code"
        case "google-antigravity", "antigravity": return "Antigravity"
        case "agy": return "agy"
        case "cursor": return "Cursor"
        case "deepseek": return "DeepSeek"
        case "splash-local": return "Splash"
        case "zai": return "Z.ai"
        case "xai": return "xAI"
        case "opencode-go": return "OpenCode Go"
        case "opencode-free": return "OpenCode Free"
        case "unknown", "": return CoreL10n.string("common.unclassified", locale: locale)
        default: return ProviderID(rawValue: normalized).quotaService?.displayName(locale: locale) ?? normalized
        }
    }
}
