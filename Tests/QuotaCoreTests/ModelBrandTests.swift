import Foundation
import Testing
import QuotaShared
@testable import QuotaCore

@Suite("Usage brands and provider sections")
struct ModelBrandTests {
    @Test("Only recognized model identifiers select a family, regardless of gateway")
    func modelIDs() {
        let cases: [(ModelFamily, [String])] = [
            (.qwen, ["qwen:7b", "Qwen 4", "Qwen/Qwen4-35B-A3B-Unbound", "qwen3.8-max", "qwen-plus", "qwen-turbo", "qwq-32b", "qvq-72b", "qwen3-coder:30b"]),
            (.glm, ["z-ai/glm-5.4", "GLM 5", "glm4", "ChatGLM3-6B", "zai:glm-5.2", "GLM-Z1-32B"]),
            (.kimi, ["moonshotai/kimi-k2.5", "kimi-k3", "Kimi K3", "kimi-for-coding", "moonshot-v1-8k"]),
            (.minimax, ["MiniMaxAI/MiniMax-M2.5", "minimax-m1", "MiniMax M2.5", "MiniMax-Text-01"]),
            (.grok, ["x-ai/grok-4.5", "Grok 4.5", "Grok-4-1-fast", "grok-composer-2.5-fast"]),
            (.other, ["my-glm-5", "kimiya", "not-grok", "grokker", "glmish", "qwenish", "minimaxer", "auto-intelligence", "unknown"])
        ]
        for (expected, models) in cases {
            for name in models {
                let id = ModelCanonicalizer.canonicalID(name)
                #expect(ModelCanonicalizer.family(ofCanonicalID: id) == expected, "\(name)")
            }
        }
        #expect(ModelCanonicalizer.displayName(forCanonicalID: "minimax m2.5") == "MiniMax M2.5")
        #expect(ModelCanonicalizer.displayName(forCanonicalID: "minimax-m2.5") == "MiniMax M2.5")
        #expect(ModelCanonicalizer.displayName(forCanonicalID: "kimi-k3") == "Kimi K3")
        #expect(ModelCanonicalizer.displayName(forCanonicalID: "qwen3.8-max") == "Qwen3.8 Max")
        #expect(ModelCanonicalizer.displayName(forCanonicalID: "grok-4.5") == "Grok 4.5")
    }

    @Test("Brand discovery follows the served model, including direct IDs and gateway namespaces")
    func expandedModelIDs() {
        let cases: [(ModelFamily, [String])] = [
            (.deepseek, ["deepseek-ai/DeepSeek-R1-Distill-Qwen-32B", "deepseek-v4-pro", "DeepSeek-Chat",
                         "deepseek:deepseek-reasoner", "DeepSeek-V3.2", "deepseek-r1:8b"]),
            (.doubao, ["doubao-seed-1-6-250615", "bytedance-seed-1.6"]),
            (.mimo, ["XiaomiMiMo/MiMo-V2.5-Pro", "xiaomi-mimo-v2-flash"]),
            (.stepfun, ["stepfun-ai/Step-3.5-Flash", "stepfun/step3"]),
            (.hunyuan, ["hunyuan-turbo", "tencent-hunyuan-a13b"]),
            (.ernie, ["baidu/ERNIE-4.5-21B-A3B-PT", "wenxin-4"]),
            (.longcat, ["meituan-longcat/LongCat-Flash-Chat"]),
            (.ling, ["inclusionAI/Ling-3.3-flash", "Ling-3.2-air", "ant-ling:ling-3.1-flash"]),
            (.mistral, ["mistralai/Mistral-Small", "Codestral-2508", "Devstral-small", "mixtral-8x7b"]),
            (.llama, ["meta-llama/Llama-4-Scout", "eu.meta.llama3-2-3b-instruct-v1:0"]),
            (.gemma, ["google/gemma-3-27b-it", "codegemma:7b"]),
            (.sonar, ["perplexity/sonar-pro", "sonar-deep-research"]),
            (.cohere, ["cohere/command-r-plus", "cohere.command-r-v1:0"]),
            (.nova, ["us.amazon.nova-pro-v1:0", "amazon/nova-lite-v1", "global.amazon.nova-2-lite-v1:0"]),
            (.phi, ["microsoft/phi-4-mini-instruct"]),
            (.nemotron, ["nvidia/NVIDIA-Nemotron-3-Nano", "nvidia/Llama-3.1-Nemotron-70B-Instruct"]),
            (.granite, ["ibm-granite/granite-4-h-small"]),
            (.other, ["deepseekers", "my-deepseek-pro", "my-glm", "step-by-step", "phish", "command-line",
                      "my-llama", "metaphor", "gemmate", "novator", "custom:deepseek-chat", "auto"])
        ]
        for (expected, models) in cases {
            for model in models {
                let id = ModelCanonicalizer.canonicalID(model, provider: .opencodeGo)
                #expect(ModelCanonicalizer.family(ofCanonicalID: id) == expected, "\(model)")
            }
        }
    }

    @Test("Model namespaces and quota services are independent")
    func directProviders() {
        let providers: [(String, ModelFamily)] = [
            ("deepseek", .deepseek), ("volcengine-ark", .doubao), ("xiaomi-mimo", .mimo), ("stepfun-ai", .stepfun),
            ("tencent-hunyuan", .hunyuan), ("wenxin", .ernie), ("meituan-longcat", .longcat), ("inclusionai", .ling),
            ("mistral-ai", .mistral),
            ("meta-llama", .llama), ("google-gemma", .gemma), ("perplexity", .sonar), ("cohere", .cohere),
            ("amazon-nova", .nova), ("microsoft-phi", .phi), ("nvidia-nemotron", .nemotron), ("ibm-granite", .granite)
        ]
        for (name, family) in providers {
            #expect(ProviderID(rawValue: name).modelNamespace == family)
        }
        for id in ["bedrock", "openrouter", "opencode-go", "openai-compatible", "ollama", "custom"] {
            #expect(ProviderID(rawValue: id).modelNamespace == nil)
        }
        let sparse = ["moonshot", "deepseek", "xai"].map(ProviderID.init(rawValue:))
        let sections = QuotaService.sections(for: sparse, service: \.quotaService)
        #expect(sections.map(\.service.id) == ["xai", "deepseek", "moonshot"])
    }

    @Test("Provider prefixes normalize consistently while model tags stay distinct")
    func namespacedModels() {
        #expect(ModelCanonicalizer.canonicalID("zai:glm-5.2") == "glm-5.2")
        #expect(ModelCanonicalizer.canonicalID("qwen:7b") == "qwen:7b")
        #expect(ModelCanonicalizer.canonicalID("qwen3:8b") == "qwen3:8b")
        #expect(ModelCanonicalizer.canonicalID("custom:glm-5.2") == "custom:glm-5.2")
        #expect(ModelPriceCatalog.price(for: "zai:glm-5.2", onDay: "2026-12-19")?.modelID == "glm-5.2")
    }

    @Test("A model reported by a gateway can resolve a route alias without replacing a known request")
    func gateway() {
        func row(_ name: String, resolved: String) -> UsageModelRow {
            UsageModelRow(
                provider: .opencodeGo, model: name, resolvedModel: resolved,
                requests: 1, inputTokens: 9, outputTokens: 1, cacheReadInputTokens: 0,
                cacheCreationInputTokens: 0, totalTokens: 10
            )
        }
        let routed = row("fast-route", resolved: "moonshotai/kimi-k3")
        let known = row("kimi-k3", resolved: "glm-5.3")
        let unmatched = row("custom-route", resolved: "unknown")
        let merged = UsageMerger.mergeModels([routed, known, unmatched])
        #expect(merged.first?.canonicalID == "kimi-k3")
        #expect(merged.first?.totalTokens == 20)
        #expect(merged.last?.canonicalID == "custom-route")
        #expect(UsageMerger.tokensByFamily([routed, known, unmatched]) == [.kimi: 20, .other: 10])
    }

    @Test("Two aliases with identical provider-local account IDs have distinct, stable display names")
    func accountNames() throws {
        let input = Data("""
        {"accounts":[{"provider":"dashscope","id":"same-local-id","type":"api-key"},
                     {"provider":"bailian","id":"same-local-id","type":"api-key"}]}
        """.utf8)
        let accounts = try OcxQuotaMapper.map(jsonData: input)
        let names = accounts.map { $0.localizedDisplayName(locale: Locale(identifier: "en")) }
        #expect(Set(names).count == 2)
        #expect(names.allSatisfy { $0.hasPrefix("Qwen API #") && !$0.contains("same") })
        #expect(try OcxQuotaMapper.map(jsonData: input).map(\.displayName) == names)
    }

    @Test("A family groups hosted and native Qwen without giving hosted tokens a free price")
    func pricingAndTotals() throws {
        let now = Date(timeIntervalSince1970: 1_704_110_400)
        let models = ["qwen-plus", "glm-5.4", "kimi-k3", "MiniMax-M2.5", "grok-4.5", "unknown-model"]
        let rows = models.map { model in
            """
            {"provider":"opencode-go","model":"\(model)","requests":1,"measuredRequests":1,
             "inputTokens":45,"outputTokens":5,"totalTokens":50,"estimatedCostUsd":0.25}
            """
        }.joined(separator: ",")
        let json = """
        {"summary":{"requests":6,"measuredRequests":6,"inputTokens":270,"outputTokens":30,
          "totalTokens":300,"estimatedCostUsd":1.5},"models":[\(rows)],
          "days":[{"date":"2024-01-01","requests":6,"measuredRequests":6,"totalTokens":300,"models":[\(rows)]}]}
        """
        let ocx = try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .all, timeZone: .gmt)
        let native = LocalModelMetrics(
            requests: 2, inputTokens: 90, outputTokens: 10, cacheReadTokens: 45, timedOutputTokens: 10, timedDurationMs: 500
        )
        let history = LocalModelHistory(days: ["2024-01-01": native], timeZone: .gmt)
        var snapshot = CoordinatorSnapshot(ocxUsageAll: SourceFetchState(value: ocx, fetchedAt: now))
        snapshot.localModel = LocalModelSnapshot(history: history, updatedAt: now)
        let reports = CompanionSnapshotProjector.overviewReports(
            for: snapshot, preferences: UserPreferences(), now: now, timeZone: .gmt
        )
        let report = try #require(reports[.all])
        #expect(report.models.filter { $0.family == .qwen }.count == 2)
        #expect(report.models.first { $0.displayName == "Qwen4 35B" }?.estimatedCostUsd == 0)
        #expect(report.models.first { $0.displayName == "Qwen Plus" }?.estimatedCostUsd == 0.25)
        #expect(report.summary.estimatedCostUsd == 1.5)
        #expect(report.summary.totalTokens == 400)
        #expect(report.summary.requests == 8)
        let payload = CompanionSnapshotProjector.project(
            snapshot: snapshot, preferences: UserPreferences(), usageReports: reports, now: now, timeZone: .gmt
        )
        let phone = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(payload))
        let usage = try #require(phone.usage(for: .all))
        let chart = CompanionActivity(points: usage.daily, range: .all, asOf: now, timeZone: .gmt)
        #expect(chart.days.last?.total == 400)
        #expect(usage.estimatedCostUsd == 1.5)
        let active: [ModelFamily] = [.grok, .qwen, .glm, .kimi, .minimax, .other]
        #expect(usage.familyUsage.map(\.family) == active)
        for family in active {
            let value: Int64 = family == .qwen ? 150 : 50
            #expect(report.days.first?.tokensByFamily[family] == value)
            #expect(chart.weeks.last?.families[family] == value)
            #expect(usage.familyUsage.first { $0.family == family }?.tokens == value)
        }
        #expect(usage.allModels.filter { $0.family == .qwen }.count == 2)
    }

    @Test("Provider section aliases do not create quota accounts from local installations")
    func providerSections() {
        let providers = ["kimi-code", "qwen", "moonshotai", "minimax", "xai", "unknown", "zai", "cursor", "deepseek"]
            .map(ProviderID.init(rawValue:))
        let sections = QuotaService.sections(for: providers, service: \.quotaService)
        #expect(sections.map(\.service.id) == ["xai", "cursor", "deepseek", "qwen", "zai", "kimi-code", "moonshot", "minimax", "other"])
        #expect(sections.allSatisfy { $0.accounts.count == 1 })
        #expect(sections.flatMap(\.accounts).count == providers.count)
        #expect(providers.allSatisfy { $0.visualGroup == .other })
        #expect(ProviderID(rawValue: "splash-local").quotaService == nil)
        #expect(ProviderID(rawValue: "qwen-local").quotaService == nil)
        #expect(QuotaService.sections(for: [ProviderID](), service: \.quotaService).isEmpty)
    }
}
