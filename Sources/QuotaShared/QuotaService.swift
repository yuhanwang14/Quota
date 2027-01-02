import Foundation

public struct QuotaService: Identifiable, Hashable, Sendable, Codable {
    public enum Mark: Hashable, Sendable {
        case model(CompanionModelFamily)
        case asset(String)
        case initials(String)
    }

    public let id: String
    public let title: String
    public let mark: Mark
    private let aliases: [String]

    private init(_ id: String, _ title: String, _ mark: Mark, aliases: [String] = []) {
        self.id = id
        self.title = title
        self.mark = mark
        self.aliases = aliases
    }

    public static let other = Self("other", "Other", .model(.other))

    static let catalog: [Self] = [
        .init("xai", "xAI Grok", .model(.grok), aliases: ["grok", "x-ai", "x.ai"]),
        .init("cursor", "Cursor", .asset("cursor"), aliases: ["grok-build"]),
        .init("deepseek", "DeepSeek", .model(.deepseek), aliases: ["deep-seek", "deepseek-ai", "deepseek-api"]),
        .init("opencode-go", "OpenCode Go", .asset("opencode")),
        .init("opencode-zen", "OpenCode Zen", .asset("opencode")),
        .init("opencode-free", "OpenCode Free", .asset("opencode")),
        .init("opencode", "OpenCode", .asset("opencode")),
        .init("google", "Google Gemini", .model(.gemini), aliases: ["gemini", "google-gemini", "google-ai-studio", "gemini-api"]),
        .init("google-vertex", "Google Vertex AI", .asset("vertexai"), aliases: ["vertex", "vertex-ai"]),
        .init("google-antigravity", "Antigravity · ocx", .asset("antigravity")),
        .init("antigravity-acp", "Antigravity ACP", .asset("antigravity")),
        .init("github-copilot", "GitHub Copilot", .asset("githubcopilot"), aliases: ["copilot"]),
        .init("m365-copilot", "Microsoft 365 Copilot", .asset("copilot")),
        .init("openrouter", "OpenRouter", .asset("openrouter")),
        .init("kiro", "Kiro", .asset("kiro")),
        .init("zed", "Zed", .initials("Z")),
        .init("devin", "Devin", .asset("devin"), aliases: ["windsurf"]),
        .init("cline-pass", "ClinePass", .asset("cline")),
        .init("cline", "Cline", .asset("cline")),
        .init("command-code", "Command Code", .asset("commandcode")),
        .init("commandcode", "Command Code API", .asset("commandcode")),
        .init("ollama-cloud", "Ollama Cloud", .asset("ollama")),
        .init("workbuddy-ai", "WorkBuddy", .asset("workbuddy"), aliases: ["workbuddy"]),
        .init("meta-model", "Meta Model API", .asset("metaai")),
        .init("meta-muse", "Meta Muse Code", .asset("metaai")),
        .init("openai-apikey", "OpenAI API", .model(.gpt), aliases: ["openai-api"]),
        .init("anthropic-apikey", "Anthropic API", .model(.claude), aliases: ["anthropic-api"]),
        .init("claude-cli", "Claude Code", .asset("claudecode")),
        .init("azure-openai", "Azure OpenAI", .asset("azure")),
        .init("dsh-account", "DeepSeek Account", .model(.deepseek)),
        .init("qwen-cloud", "Qwen Cloud", .model(.qwen)),
        .init("qwen", "Qwen", .model(.qwen), aliases: ["qwen-code", "qwen-portal", "dashscope", "bailian", "alibaba-cloud"]),
        .init("zai", "Z.AI · GLM Coding Plan", .model(.glm), aliases: ["z.ai", "z-ai", "zai-coding-plan", "glm"]),
        .init("zhipu-bigmodel", "BigModel", .model(.glm), aliases: ["zhipu", "zhipuai", "zhipu-ai", "bigmodel"]),
        .init("zhipu-bigmodel-coding", "BigModel Coding Plan", .model(.glm), aliases: ["glm-cn"]),
        .init("zhipu-bigmodel-responses", "BigModel Coding Plan · Responses", .model(.glm)),
        .init("kimi", "Kimi", .model(.kimi)),
        .init("kimi-responses", "Kimi Responses", .model(.kimi)),
        .init("kimi-code", "Kimi Code", .model(.kimi), aliases: ["kimi-coding"]),
        .init("moonshot", "Moonshot API", .asset("moonshot"), aliases: ["moonshotai", "moonshot-ai"]),
        .init("minimax", "MiniMax Coding Plan", .model(.minimax), aliases: ["minimax-portal", "minimax-coding-plan"]),
        .init("minimax-cn", "MiniMax Coding Plan · CN", .model(.minimax)),
        .init("alibaba", "Alibaba Coding Plan", .asset("alibabacloud")),
        .init("alibaba-token-plan", "Alibaba Token Plan · CN", .asset("alibabacloud")),
        .init("alibaba-token-plan-intl", "Alibaba Token Plan · Global", .asset("alibabacloud")),
        .init("volcengine", "Volcengine Ark", .asset("volcengine"), aliases: ["volcengine-ark"]),
        .init("volcengine-coding-plan", "Volcengine Coding Plan", .asset("volcengine")),
        .init("volcengine-agent-plan", "Volcengine Agent Plan", .asset("volcengine")),
        .init("tencent-coding-plan", "Tencent Coding Plan", .asset("tencentcloud")),
        .init("qianfan", "Baidu Qianfan", .asset("baiducloud"), aliases: ["baidu-qianfan"]),
        .init("xiaomi", "Xiaomi MiMo", .model(.mimo), aliases: ["xiaomimimo"]),
        .init("xiaomi-mimo", "Xiaomi MiMo · Chat", .model(.mimo)),
        .init("mimo", "MiMo Token Plan", .model(.mimo)),
        .init("mimo-free", "MiMo Free", .model(.mimo)),
        .init("stepfun", "StepFun", .model(.stepfun), aliases: ["stepfun-ai", "stepfunai"]),
        .init("step-cli", "StepCode", .model(.stepfun)),
        .init("qoder", "Qoder", .asset("qoder")),
        .init("qoder-cn", "Qoder CN", .asset("qoder")),
        .init("codebuddy", "CodeBuddy", .asset("codebuddy")),
        .init("codebuddy-cn", "CodeBuddy CN", .asset("codebuddy")),
        .init("mistral", "Mistral AI", .model(.mistral), aliases: ["mistral-ai", "mistralai", "codestral"]),
        .init("doubao", "Doubao", .model(.doubao), aliases: ["bytedance", "byteplus"]),
        .init("hunyuan", "Hunyuan", .model(.hunyuan), aliases: ["tencent-hunyuan", "tencentcloud-hunyuan"]),
        .init("ernie", "ERNIE", .model(.ernie), aliases: ["wenxin", "baidu"]),
        .init("longcat", "LongCat", .model(.longcat), aliases: ["meituan-longcat"]),
        .init("ling", "Ant Ling", .model(.ling), aliases: ["ant-ling", "inclusionai"]),
        .init("llama", "Meta Llama", .model(.llama), aliases: ["meta", "meta-llama"]),
        .init("gemma", "Google Gemma", .model(.gemma), aliases: ["google-gemma"]),
        .init("sonar", "Perplexity", .model(.sonar), aliases: ["perplexity", "perplexity-ai"]),
        .init("cohere", "Cohere", .model(.cohere), aliases: ["cohere-ai", "cohereai"]),
        .init("amazon-nova", "Amazon Nova", .model(.nova), aliases: ["aws-nova"]),
        .init("phi", "Microsoft Phi", .model(.phi), aliases: ["microsoft-phi"]),
        .init("nemotron", "NVIDIA Nemotron", .model(.nemotron), aliases: ["nvidia-nemotron"]),
        .init("granite", "IBM Granite", .model(.granite), aliases: ["ibm-granite"]),
        .init("venice", "Venice", .asset("venice")),
        .init("synthetic", "Synthetic", .initials("S")),
        .init("neuralwatt", "Neuralwatt", .initials("N")),
        .init("deepinfra", "DeepInfra", .asset("deepinfra")),
        .init("fireworks", "Fireworks", .asset("fireworks")),
        .init("firepass", "Fire Pass", .asset("fireworks")),
        .init("a6api", "A6API", .initials("A6")),
        .init("abliteration", "Abliteration", .initials("AB")),
        .init("nvidia", "NVIDIA NIM", .model(.nemotron)),
        .init("nous", "Nous Portal", .asset("nousresearch")),
        .init("kilo", "Kilo", .asset("kilocode")),
        .init("nanogpt", "NanoGPT", .initials("N")),
        .init("orcarouter-oauth", "OrcaRouter", .initials("O")),
        .init("orcarouter", "OrcaRouter API", .initials("O")),
        .init("cloudflare-ai-gateway", "Cloudflare AI Gateway", .asset("cloudflare")),
        .init("cloudflare-workers-ai", "Cloudflare Workers AI", .asset("workersai")),
        .init("vercel-ai-gateway", "Vercel AI Gateway", .asset("vercel")),
        .init("huggingface", "Hugging Face", .asset("huggingface")),
        .init("siliconflow", "SiliconFlow", .asset("siliconcloud")),
        .init("ollama", "Ollama", .asset("ollama")),
        .init("lm-studio", "LM Studio", .asset("lmstudio")),
        .init("vllm", "vLLM", .asset("vllm")),
        .init("together", "Together AI", .asset("together")),
        .init("groq", "Groq", .asset("groq")),
        .init("cerebras", "Cerebras", .asset("cerebras")),
        .init("zenmux", "ZenMux", .asset("zenmux")),
        .init("novita", "Novita AI", .asset("novita")),
        .init("digitalocean", "DigitalOcean", .asset("digitalocean")),
        .init("chutes", "Chutes", .asset("chutes")),
        .init("sambanova", "SambaNova", .asset("sambanova")),
        .init("morph", "Morph", .asset("morph")),
        .init("nebius", "Nebius", .asset("nebius")),
        .init("hyperbolic", "Hyperbolic", .asset("hyperbolic")),
        .init("aimlapi", "AI/ML API", .asset("aimlapi")),
        .init("baseten", "Baseten", .asset("baseten")),
        .init("crusoe", "Crusoe", .asset("crusoe")),
        .init("featherless", "Featherless", .asset("featherless")),
        .init("umans", "Umans", .initials("U")),
        .init("packycode", "PackyCode", .initials("P")),
        .init("bizrouter", "BizRouter", .initials("B")),
        .init("nscale", "Nscale", .initials("N")),
        .init("vultr", "Vultr", .initials("V")),
        .init("opendesign-go", "OpenDesign Go", .initials("OD")),
        .init("jev", "TypeSafe JEV", .asset("typesafeai")),
        .init("scaleway", "Scaleway", .initials("S")),
        .init("parallel", "Parallel", .initials("P")),
        .init("litellm", "LiteLLM", .initials("L")),
        .init("opper", "Opper", .initials("O")),
        .init("opengateway", "OpenGateway", .initials("OG")),
        .init("runapi", "RunAPI", .initials("R")),
        .init("tokenlab", "TokenLab", .initials("T")),
        .init("modelflare", "Modelflare", .initials("M")),
        .init("aistupidlevel", "AI Stupid Level", .initials("AI")),
        .init("cheapaimodel", "CheapAIModel", .initials("C")),
        .init("abliteratedllm", "AbliteratedLLM", .initials("A")),
        .init("gitlab-duo", "GitLab Duo", .initials("GL"))
    ]

    private static let legacyCatalog = CompanionModelFamily.additionalFamilies.map {
        Self("legacy-" + $0.rawValue, $0.displayName, .model($0))
    }

    private static let byID = Dictionary(uniqueKeysWithValues: catalog.flatMap { service in
        ([service.id] + service.aliases).map { ($0, service) }
    })

    public static func resolve(_ id: String) -> Self? {
        byID[id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }

    public func displayName(locale: Locale) -> String {
        if id.hasPrefix("legacy-"), let modelMark { return modelMark.providerTitle(locale: locale) }
        switch id {
        case "qwen", "doubao", "stepfun", "hunyuan", "ernie", "longcat", "ling", "other":
            if case .model(let family) = mark { return family.providerTitle(locale: locale) }
        default: break
        }
        return title
    }

    public static func sections<Account>(
        for accounts: [Account],
        service: (Account) -> Self?
    ) -> [(service: Self, accounts: [Account])] {
        guard !accounts.isEmpty else { return [] }
        let grouped = Dictionary(grouping: accounts) { service($0)?.id ?? other.id }
        return (catalog + legacyCatalog + [.other]).compactMap { key in
            grouped[key.id].map { (key, $0) }
        }
    }

    public var modelMark: CompanionModelFamily? {
        if case .model(let family) = mark { return family }
        return nil
    }

    var legacyBrand: CompanionModelFamily? {
        guard case .model(let family) = mark, CompanionModelFamily.additionalFamilies.contains(family) else {
            return nil
        }
        return family
    }

    static func legacy(brand: CompanionModelFamily?, name: String) -> Self? {
        guard let brand, CompanionModelFamily.additionalFamilies.contains(brand) else { return nil }
        if brand == .grok && name.localizedCaseInsensitiveContains("cursor") { return resolve("cursor") }
        return legacyCatalog.first { $0.legacyBrand == brand }
    }

    public init(from decoder: Decoder) throws {
        let id = try decoder.singleValueContainer().decode(String.self)
        self = Self.resolve(id) ?? Self.legacyCatalog.first { $0.id == id } ?? .other
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }
}
