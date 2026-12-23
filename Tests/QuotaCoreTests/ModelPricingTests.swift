import Foundation
import Testing
@testable import QuotaCore

@Suite("Model pricing")
struct ModelPricingTests {
    @Test("dated rows pick the price in effect on the usage day")
    func datedPrices() throws {
        let carbonNovember = try #require(ModelPriceCatalog.price(for: "gemini-4-carbon", onDay: "2026-11-25"))
        let carbonDecember = try #require(ModelPriceCatalog.price(for: "gemini-4-carbon", onDay: "2026-12-03"))
        #expect(carbonNovember.inputPerMTok == 2)
        #expect(carbonNovember.outputPerMTok == 10)
        #expect(carbonDecember.inputPerMTok == 4)
        #expect(carbonDecember.outputPerMTok == 20)

        let solNovember = try #require(ModelPriceCatalog.price(for: "gpt-5.6-sol", onDay: "2026-11-30"))
        let solDecember = try #require(ModelPriceCatalog.price(for: "gpt-5.6-sol", onDay: "2026-12-01"))
        #expect(solNovember.outputPerMTok == 20)
        #expect(solDecember.outputPerMTok == 30)
    }

    @Test("Claude 5.6 routes use the published launch prices, including cache reads and writes")
    func claude56Pricing() throws {
        let tokens = PricedTokenCounts(uncachedInput: 100_000, cacheRead: 500_000, cacheWrite: 200_000, output: 10_000)
        for (id, route, name, expected) in [
            ("claude-opus-5-6", "anthropic2/claude-opus-5-6-high", "Claude Opus 5.6", 1.70),
            ("claude-sonnet-5-6", "cursor/claude-sonnet-5-6-20261221", "Claude Sonnet 5.6", 0.85)
        ] {
            #expect(ModelPriceCatalog.price(for: id, onDay: "2026-12-20") == nil)
            let price = try #require(ModelPriceCatalog.price(for: route, onDay: "2026-12-21"))
            #expect(price.modelID == id)
            #expect(price.displayName == name)
            #expect(ModelCanonicalizer.displayName(forCanonicalID: id) == name)
            #expect(ModelCanonicalizer.family(ofCanonicalID: id) == .claude)
            #expect(ModelPriceCatalog.cost(of: tokens, at: price) == expected)
        }
    }

    @Test("Claude 5.6 supplements missing prices once and preserves native and free amounts")
    func claude56Supplements() throws {
        let rows = """
        [
          {"provider":"anthropic","model":"claude-opus-5-6","requests":1,"inputTokens":1000000,"outputTokens":0,"totalTokens":1000000,"estimatedCostUsd":1.25},
          {"provider":"anthropic2","model":"claude-opus-5-6","requests":1,"inputTokens":1000000,"outputTokens":0,"totalTokens":1000000},
          {"provider":"cursor","model":"claude-sonnet-5-6","requests":1,"inputTokens":1000000,"outputTokens":0,"totalTokens":1000000,"estimatedCostUsd":0}
        ]
        """
        let json = """
        {"generatedAt":"2026-12-22T12:00:00Z","summary":{"requests":3,"totalTokens":3000000,"estimatedCostUsd":1.25},
         "models":\(rows),"days":[{"date":"2026-12-22","requests":3,"totalTokens":3000000,"estimatedCostUsd":1.25,"models":\(rows)}]}
        """
        let report = try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .all, timeZone: .gmt)
        #expect(report.summary.estimatedCostUsd == 5.25)
        #expect(report.days.first?.models.map(\.supplementedCostUsd) == [0, 4, 0])
        #expect(report.models.map(\.estimatedCostUsd) == [1.25, 4, 0])
        #expect(OcxUsageMapper.applyingPricing(to: report, timeZone: .gmt) == report)
    }

    @Test("lookups go through the model canonicalizer")
    func canonicalLookups() throws {
        #expect(try #require(ModelPriceCatalog.price(for: "p000001/gpt-6.2-astra", onDay: "2026-12-06")).inputPerMTok == 8)
        #expect(try #require(ModelPriceCatalog.price(for: "claude-opus-5-5-high", onDay: "2026-12-06")).outputPerMTok == 20)
        #expect(try #require(ModelPriceCatalog.price(for: "gemini-4-neon-a", onDay: "2026-12-06")).inputPerMTok == 3)
        #expect(ModelCanonicalizer.canonicalID("gemini-4-neon-a") == "gemini-4-neon")
        #expect(ModelCanonicalizer.canonicalID("gemini-4-neon-a-high") == "gemini-4-neon")
        #expect(try #require(ModelPriceCatalog.price(for: "claude-sonnet-4-5-20250929", onDay: "2026-05-01")).inputPerMTok == 3)
        #expect(ModelPriceCatalog.price(for: "auto-intelligence", onDay: "2026-12-06") == nil)
        #expect(ModelPriceCatalog.price(for: "gpt-reserve", onDay: "2026-12-06") == nil)
    }

    @Test("cost formula, cache rates and the long-context tier")
    func costFormula() throws {
        let opus = try #require(ModelPriceCatalog.price(for: "claude-opus-5-5", onDay: "2026-12-06"))
        let million = PricedTokenCounts(uncachedInput: 1_000_000, cacheRead: 1_000_000, cacheWrite: 1_000_000, output: 1_000_000)
        #expect(abs(ModelPriceCatalog.cost(of: million, at: opus) - (4 + 0.2 + 5 + 20)) < 1e-9)

        let sol = try #require(ModelPriceCatalog.price(for: "gpt-6.2-sol", onDay: "2026-12-06"))
        let shortPrompt = PricedTokenCounts(uncachedInput: 100_000, cacheRead: 100_000, output: 10_000)
        let longPrompt = PricedTokenCounts(uncachedInput: 100_000, cacheRead: 200_000, output: 10_000)
        #expect(abs(ModelPriceCatalog.cost(of: shortPrompt, at: sol) - (0.2 + 0.01 + 0.1)) < 1e-9)
        #expect(abs(ModelPriceCatalog.cost(of: longPrompt, at: sol) - (0.4 + 0.04 + 0.15)) < 1e-9)
        #expect(abs(ModelPriceCatalog.cost(of: longPrompt, at: sol, longContextAware: false) - (0.2 + 0.02 + 0.1)) < 1e-9)

        let negative = PricedTokenCounts(uncachedInput: -5, cacheRead: Int64.min, output: -1)
        #expect(ModelPriceCatalog.cost(of: negative, at: sol) == 0)
    }

    @Test("long-context cache writes, inclusive thresholds, provider scope and dated limits")
    func reviewedEdges() throws {
        let haiku = try #require(ModelPriceCatalog.price(for: "claude-haiku-5-5", onDay: "2026-12-06"))
        let longWrite = PricedTokenCounts(uncachedInput: 0, cacheRead: 0, cacheWrite: 1_000_000, output: 0)
        #expect(abs(ModelPriceCatalog.cost(of: longWrite, at: haiku) - 0.625) < 1e-9)

        let sol = try #require(ModelPriceCatalog.price(for: "gpt-6.2-sol", onDay: "2026-12-06"))
        let shortWrite = PricedTokenCounts(uncachedInput: 0, cacheRead: 0, cacheWrite: 100_000, output: 0)
        #expect(abs(ModelPriceCatalog.cost(of: shortWrite, at: sol) - 0.25) < 1e-9)
        #expect(abs(ModelPriceCatalog.cost(of: PricedTokenCounts(uncachedInput: 0, cacheRead: 0, cacheWrite: 300_000, output: 0), at: sol) - 1.5) < 1e-9)

        let grok = try #require(ModelPriceCatalog.price(for: "grok-4.7", onDay: "2026-12-06"))
        let atThreshold = PricedTokenCounts(uncachedInput: 200_000, cacheRead: 0, output: 0)
        #expect(abs(ModelPriceCatalog.cost(of: atThreshold, at: grok) - 0.8) < 1e-9)

        #expect(ModelPriceCatalog.price(for: "grok-composer-2.5-fast", provider: "xai", onDay: "2026-12-06") == nil)
        #expect(ModelPriceCatalog.price(for: "grok-composer-2.5-fast", onDay: "2026-12-06") == nil)
        #expect(ModelPriceCatalog.price(for: "grok-composer-2.5-fast", provider: "cursor", onDay: "2026-12-06") != nil)

        #expect(try #require(ModelPriceCatalog.price(for: "gemini-3.8-flash", onDay: "2026-12-31")).inputPerMTok == 0.75)
        #expect(try #require(ModelPriceCatalog.price(for: "gemini-3.8-flash", onDay: "2027-01-01")).inputPerMTok == 1.5)
        #expect(ModelPriceCatalog.price(for: "claude-sonnet-4-5", onDay: "2026-12-01") == nil)
    }

    @Test("catalog rows are well formed and dated rows never overlap")
    func catalogIntegrity() {
        #expect(!ModelPriceCatalog.version.isEmpty)
        for entry in ModelPriceCatalog.entries {
            #expect(entry.inputPerMTok >= 0 && entry.outputPerMTok > 0, "\(entry.modelID)")
            #expect(entry.modelID == ModelCanonicalizer.canonicalID(entry.modelID), "\(entry.modelID)")
        }
        let byModel = Dictionary(grouping: ModelPriceCatalog.entries, by: \.modelID)
        for (model, rows) in byModel where rows.count > 1 {
            for day in ["2026-01-01", "2026-11-30", "2026-12-01", "2026-12-31"] {
                #expect(rows.filter { $0.applies(onDay: day) }.count <= 1, "\(model) \(day)")
            }
        }
    }
}
