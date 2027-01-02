import Foundation
import Testing
@testable import QuotaCore

@Suite("Alternate model names")
struct AlternateModelNameTests {
    private func row(_ service: String, _ model: String, resolved: String? = nil) -> UsageModelRow {
        UsageModelRow(
            provider: ProviderID(rawValue: service), model: model, resolvedModel: resolved,
            requests: 1, inputTokens: 8, outputTokens: 2, cacheReadInputTokens: 0,
            cacheCreationInputTokens: 0, totalTokens: 10
        )
    }

    @Test func kimiShortNamesRequireCodingServiceIdentity() {
        let names = ["k3", "k3[1m]", "k3-256k", "k3.1-pro", "k3.1-pro-highspeed", "k3.2-flash"]
        for name in names {
            for provider in ["kimi", "kimi-code", "kimi-responses"] {
                let id = ModelCanonicalizer.usageID(for: row(provider, name))
                #expect(id == "kimi-" + name)
                #expect(ModelCanonicalizer.family(ofCanonicalID: id) == .kimi)
            }
            for provider in ["moonshot", "opencode-go", "cursor", "custom"] {
                #expect(ModelCanonicalizer.usageID(for: row(provider, name)) == name)
            }
            #expect(ModelCanonicalizer.family(ofCanonicalID: ModelCanonicalizer.canonicalID(name)) == .other)
        }
        #expect(ModelCanonicalizer.usageID(for: row("kimi", "K3.1-PRO")) == "kimi-k3.1-pro")
        #expect(ModelCanonicalizer.usageID(for: row("kimi", "k3-experimental")) == "k3-experimental")
        #expect(ModelCanonicalizer.usageID(for: row("openrouter", "kimi-code:k3")) == "kimi-k3")
    }

    @Test func umansAliasesOnlyMatchVerifiedIDs() {
        let cases: [(String, ModelFamily)] = [
            ("kimi-k2.7", .kimi), ("glm-5.1", .glm), ("glm-5.2", .glm),
            ("glm-5.3", .glm), ("glm-5.3-flash", .glm), ("qwen3.6-35b-a3b", .qwen)
        ]
        for (name, family) in cases {
            let request = row("umans", "umans-" + name)
            #expect(ModelCanonicalizer.usageID(for: request) == name)
            #expect(UsageMerger.tokensByFamily([request]) == [family: 10])
        }
        for name in ["umans-coder", "umans-flash", "umans-glm-9", "umans-claude-opus-5-5"] {
            #expect(ModelCanonicalizer.usageID(for: row("umans", name)) == name)
            #expect(ModelCanonicalizer.family(ofCanonicalID: name) == .other)
        }
    }

    @Test func recognizedRoutesFollowTheModelAcrossProviders() {
        let cases: [(String, String, ModelFamily)] = [
            ("cursor:claude-opus-5-5", "claude-opus-5-5", .claude),
            ("opencode-go:deepseek-v4-pro", "deepseek-v4-pro", .deepseek),
            ("openrouter:anthropic/claude-sonnet-5", "claude-sonnet-5", .claude),
            ("anthropic2:claude-sonnet-4-5-20250929-high", "claude-sonnet-4-5", .claude),
            ("main/github-copilot:gpt-5.3-codex", "gpt-5.3-codex", .gpt),
            ("openai:o3-mini", "o3-mini", .gpt),
            ("google:gemini-4-neon-a", "gemini-4-neon", .gemini),
            ("qwen:deepseek-r1:8b", "deepseek-r1:8b", .deepseek)
        ]
        for (request, expected, family) in cases {
            let id = ModelCanonicalizer.usageID(for: row("openrouter", request))
            #expect(id == expected)
            #expect(ModelCanonicalizer.family(ofCanonicalID: id) == family)
            #expect(ModelCanonicalizer.family(ofCanonicalID: ModelCanonicalizer.canonicalID(request)) == family)
        }
    }

    @Test func unrecognizedRoutesAndLocalTagsStayIntact() {
        for name in ["custom:deepseek-chat", "custom:anthropic/claude-sonnet-5", "custom:cursor:claude-opus-5-5",
                     "cursor:auto", "opencode-go:unknown", "kimi:router", "kimi:123", "google:unlisted"] {
            let id = ModelCanonicalizer.usageID(for: row("kimi", name))
            #expect(id == name)
            #expect(ModelCanonicalizer.family(ofCanonicalID: id) == .other)
        }
        for name in ["qwen:7b", "qwen3:8b", "deepseek-r1:8b", "qwen3-coder:30b", "gpt-oss:120b"] {
            #expect(ModelCanonicalizer.usageID(for: row("ollama", name)) == name)
        }
        #expect(UsageMerger.tokensByFamily([row("ollama", "qwen:7b"), row("ollama", "deepseek-r1:8b")]) == [
            .qwen: 10, .deepseek: 10
        ])
    }

    @Test func resolutionPreservesRequestedIdentityAndRawSources() throws {
        let rows = [
            row("kimi", "k3", resolved: "glm-5.3"),
            row("kimi-code", "auto", resolved: "k3"),
            row("openrouter", "moonshotai/kimi-k3")
        ]
        let merged = UsageMerger.mergeModels(rows)
        try #require(merged.count == 1)
        #expect(merged[0].canonicalID == "kimi-k3")
        #expect(merged[0].totalTokens == 30)
        #expect(Set(merged[0].sources.map(\.rawModel)) == Set(rows.map(\.model)))
        #expect(UsageMerger.tokensByFamily(rows) == [.kimi: 30])
    }

    @Test func usageAliasesDoNotSupplyNewPriceKeys() {
        let day = "2026-12-19"
        for (provider, model) in [("kimi", "k3"), ("umans", "umans-glm-5.3"),
                                  ("cursor", "cursor:claude-opus-5-5"), ("opencode-go", "opencode-go:deepseek-v4-pro")] {
            #expect(ModelPriceCatalog.price(for: model, provider: provider, onDay: day) == nil)
        }
        #expect(ModelPriceCatalog.price(for: "kimi-k3", onDay: day)?.modelID == "kimi-k3")
        #expect(ModelPriceCatalog.price(for: "zai:glm-5.2", onDay: day)?.modelID == "glm-5.2")
    }
}
