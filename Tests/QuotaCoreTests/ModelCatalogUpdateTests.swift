import Foundation
import Testing
@testable import QuotaCore

@Suite("January model catalog")
struct ModelCatalogUpdateTests {
    private let day = "2027-01-02"

    @Test func hostedPricesAndDisplayNamesMatchTheUsageFamily() throws {
        let models: [(String, ModelFamily, Double, Double, Double)] = [
            ("gemini-helium", .gemini, 1.5, 0.075, 7.5),
            ("glm-5.3-flash", .glm, 0.15, 0.03, 0.50),
            ("glm-5.3-flashx", .glm, 0.37, 0.075, 1.25),
            ("grok-4.6", .grok, 2, 0.5, 6),
            ("hy4-flash", .hunyuan, 0.07, 0.003, 0.281),
            ("kimi-k3.1-pro", .kimi, 2, 0.2, 10),
            ("kimi-k3.1-pro-highspeed", .kimi, 4, 0.2, 20),
            ("kimi-k3.2-flash", .kimi, 0.3, 0.006, 1.2),
            ("mimo-v2.6-flash", .mimo, 0.14, 0.0028, 0.28),
            ("mimo-v2.6-pro", .mimo, 0.435, 0.0036, 0.87),
            ("mimo-v2.6-pro-ultraspeed", .mimo, 4.35, 0.036, 8.7),
            ("minimax-m3.1-flash", .minimax, 0.15, 0.015, 0.6),
            ("minimax-m4", .minimax, 0.8, 0.05, 3.1),
            ("minimax-m4-highspeed", .minimax, 1.6, 0.1, 6.2),
            ("qwen4-max", .qwen, 1.5, 0.075, 4.5),
            ("qwen4-35b-a3b", .qwen, 0.06, 0.003, 0.36),
            ("step-3.7-flash", .stepfun, 0.2, 0.04, 1.15),
            ("step-5-preview", .stepfun, 1, 0.1, 2.7),
            ("step-5", .stepfun, 1, 0.1, 2.7),
            ("deepseek-v4-pro-0813", .deepseek, 0.66, 0.022, 1.98)
        ]
        for (id, family, input, read, output) in models {
            let price = try #require(ModelPriceCatalog.price(for: id, onDay: day))
            #expect(ModelCanonicalizer.family(ofCanonicalID: id) == family)
            #expect(ModelCanonicalizer.displayName(forCanonicalID: id) == price.displayName)
            #expect(price.inputPerMTok == input && price.cachedInputPerMTok == read && price.outputPerMTok == output)
            #expect(price.effectiveFrom != nil)
            #expect(ModelPriceCatalog.price(for: id, onDay: "2025-12-31") == nil)
        }
    }

    @Test func heliumEffortAndGeminiScheduleStayOnTheCorrectDay() throws {
        for route in ["google/Gemini-Helium", "gemini-4-helium"] {
            for suffix in ["", "-minimal", "-low", "-medium", "-high", "-xhigh"] {
                let model = route + suffix
                #expect(ModelPriceCatalog.price(for: model, onDay: "2026-12-17") == nil)
                #expect(ModelPriceCatalog.price(for: model, onDay: "2026-12-18")?.modelID == "gemini-helium")
            }
        }
        let write = PricedTokenCounts(uncachedInput: 0, cacheRead: 0, cacheWrite: 1_000_000, output: 0)
        let noWrite = PricedTokenCounts(uncachedInput: 1_000_000, cacheRead: 1_000_000, output: 1_000_000)
        for (id, base) in [
            ("gemini-4-hydrogen", 1.50), ("gemini-helium", 1.50), ("gemini-4-neon-a", 3.0),
            ("gemini-4-carbon", 4.0), ("gemini-4-argon", 4.0), ("gemini-4-argon-trial", 4.0)
        ] {
            let before = try #require(ModelPriceCatalog.price(for: id, onDay: "2027-01-11"))
            let after = try #require(ModelPriceCatalog.price(for: id, onDay: "2027-01-12"))
            #expect(ModelPriceCatalog.cost(of: write, at: before) == base)
            #expect(ModelPriceCatalog.cost(of: write, at: after) == base * 1.25)
            #expect(ModelPriceCatalog.cost(of: noWrite, at: before) == ModelPriceCatalog.cost(of: noWrite, at: after))
        }
        let flash = try #require(ModelPriceCatalog.price(for: "gemini-3.8-flash", onDay: "2027-01-12"))
        #expect(flash.cachedInputPerMTok == 0.15 && flash.outputPerMTok == 7.5)
        #expect(ModelPriceCatalog.cost(of: write, at: flash) == 1.5)
    }

    @Test func flashRoutesKeepSnapshotIDsAndEffectiveDates() throws {
        for (model, start) in [
            ("deepseek-flash", "2026-09-10"), ("deepseek-v4-flash-vision-exp", "2026-09-10"),
            ("deepseek-v4.1-flash", "2026-09-10"), ("deepseek-v4.1-flash-1017", "2026-10-17"),
            ("deepseek-v4.1-flash-1214", "2026-12-14")
        ] {
            let price = try #require(ModelPriceCatalog.price(for: "deepseek/" + model, onDay: start))
            #expect(price.modelID == model && price.effectiveFrom == start)
            #expect(price.inputPerMTok == 0.15 && price.cachedInputPerMTok == 0.003 && price.outputPerMTok == 0.6)
            #expect(ModelCanonicalizer.displayName(forCanonicalID: model) == price.displayName)
        }
        #expect(ModelPriceCatalog.price(for: "deepseek-v4.1-flash-1214", onDay: "2026-12-13") == nil)
        #expect(ModelPriceCatalog.price(for: "deepseek-v4.1-flash-future", onDay: day) == nil)
    }

    @Test func usageOnlyNamesNeverBorrowHostedPrices() {
        for (id, name, family) in [
            ("hy4.1-flash", "Hy4.1 Flash", ModelFamily.hunyuan), ("hy4.1-flash-int4", "Hy4.1 Flash INT4", .hunyuan),
            ("ling-3.3-flash", "Ling 3.3 Flash", .ling),
            ("gemini-pro-orchestrator", "Gemini Pro Orchestrator", .gemini),
            ("gemini-pro-orchestrator-neon", "Gemini Pro Orchestrator Neon", .gemini),
            ("grok-5-beta", "Grok 5 Beta", .grok)
        ] {
            #expect(ModelCanonicalizer.family(ofCanonicalID: id) == family)
            #expect(ModelCanonicalizer.displayName(forCanonicalID: id) == name)
            #expect(ModelPriceCatalog.price(for: id, onDay: day) == nil)
        }
        #expect(ModelCanonicalizer.family(ofCanonicalID: "hy4.1-flashlight") == .other)
        #expect(ModelCanonicalizer.family(ofCanonicalID: "ling-router") == .other)
        #expect(ModelPriceCatalog.price(for: "k3.2-flash", provider: "kimi-code", onDay: day) == nil)
        #expect(ModelPriceCatalog.price(for: "kimi-code:k3.2-flash", onDay: day) == nil)
        #expect(ModelPriceCatalog.price(for: "umans-glm-5.3-flash", onDay: day) == nil)
        #expect(ModelPriceCatalog.price(for: "step-5-preview-free", onDay: day) == nil)
        #expect(ModelPriceCatalog.isFreeOcxUsage(provider: ProviderID(rawValue: "opencode-go"), model: "step-5-preview-free"))
    }

    @Test func openCodexFillsOnlyMissingHostedPricesAndKeepsNativeAmounts() throws {
        let rows = """
        [
          {"provider":"deepseek","model":"deepseek-flash","requests":1,"inputTokens":1000000,"outputTokens":0,"totalTokens":1000000,"estimatedCostUsd":0.3},
          {"provider":"google","model":"gemini-helium","requests":1,"inputTokens":1000000,"outputTokens":0,"totalTokens":1000000},
          {"provider":"kimi-code","model":"k3.2-flash","requests":1,"inputTokens":1000000,"outputTokens":0,"totalTokens":1000000},
          {"provider":"qwen-local","model":"qwen4-35b-a3b","requests":1,"inputTokens":1000000,"outputTokens":0,"totalTokens":1000000,"estimatedCostUsd":0}
        ]
        """
        let json = """
        {"generatedAt":"2026-12-22T12:00:00Z","summary":{"requests":4,"totalTokens":4000000,"estimatedCostUsd":0.3},
         "models":\(rows),"days":[{"date":"2026-12-22","requests":4,"totalTokens":4000000,"estimatedCostUsd":0.3,"models":\(rows)}]}
        """
        let report = try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .all, timeZone: .gmt)
        #expect(report.summary.estimatedCostUsd == 1.8)
        #expect(report.days.first?.models.map(\.supplementedCostUsd) == [0, 1.5, 0, 0])
        #expect(report.models.map(\.estimatedCostUsd) == [0.3, 1.5, nil, 0])
        #expect(UsageMerger.tokensByFamily(report.models)[.kimi] == 1_000_000)
        #expect(OcxUsageMapper.applyingPricing(to: report, timeZone: .gmt) == report)
    }

    @Test func regionalPricesAndContextTiers() throws {
        let input = PricedTokenCounts(uncachedInput: 1_000_000, cacheRead: 1_000_000, cacheWrite: 1_000_000, output: 1_000_000)
        let kimi = try #require(ModelPriceCatalog.price(for: "moonshotai/kimi-k3.2-flash", onDay: day))
        #expect(kimi.cacheWritePerMTok == 0.30)
        #expect(abs(ModelPriceCatalog.cost(of: input, at: kimi) - 1.806) < 1e-9)
        let qwen = try #require(ModelPriceCatalog.price(for: "Qwen/Qwen4-35B-A3B", onDay: day))
        #expect(abs(ModelPriceCatalog.cost(of: input, at: qwen) - 0.498) < 1e-9)
        for route in ["local", "splash-local", "qwen-local", "Ollama", "lmstudio", "vllm", "mlx", "llama.cpp"] {
            #expect(ModelPriceCatalog.price(for: "qwen4-35b-a3b", provider: route, onDay: day) == nil)
            #expect(ModelPriceCatalog.price(for: route + "/qwen4-35b-a3b", onDay: day) == nil)
            #expect(ModelPriceCatalog.price(for: route + ":Qwen/qwen4-35b-a3b", onDay: day) == nil)
        }
        let grok = try #require(ModelPriceCatalog.price(for: "grok-4.6", onDay: day))
        let at = PricedTokenCounts(uncachedInput: 100_000, cacheRead: 100_000, output: 0)
        #expect(ModelPriceCatalog.cost(of: at, at: grok) == 0.50)
        #expect(ModelPriceCatalog.cost(of: at, at: grok, longContextAware: false) == 0.25)
    }
}
