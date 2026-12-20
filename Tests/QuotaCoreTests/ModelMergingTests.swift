import Foundation
import Testing
@testable import QuotaCore

@Suite("Same-model merging")
struct ModelMergingTests {
    @Test("canonical ids strip pool prefixes, effort tiers and date suffixes")
    func canonicalIDs() {
        #expect(ModelCanonicalizer.canonicalID("p000001/gpt-6.2-astra") == "gpt-6.2-astra")
        #expect(ModelCanonicalizer.canonicalID("main/gpt-6.2-sol") == "gpt-6.2-sol")
        #expect(ModelCanonicalizer.canonicalID("anthropic2/claude-opus-5-5") == "claude-opus-5-5")
        #expect(ModelCanonicalizer.canonicalID("gemini-4-neon-xhigh") == "gemini-4-neon")
        #expect(ModelCanonicalizer.canonicalID("claude-opus-5-5-high") == "claude-opus-5-5")
        #expect(ModelCanonicalizer.canonicalID("gemini-4-hydrogen-tiered-high") == "gemini-4-hydrogen")
        #expect(ModelCanonicalizer.canonicalID("claude-sonnet-4-5-20250929") == "claude-sonnet-4-5")
        #expect(ModelCanonicalizer.canonicalID("claude-sonnet-4-5-20250929-high") == "claude-sonnet-4-5")
        #expect(ModelCanonicalizer.canonicalID("gemini-4-neon-tiered-high-20261201") == "gemini-4-neon")
        #expect(ModelCanonicalizer.canonicalID(" GPT-5.6-Sol ") == "gpt-5.6-sol")
        #expect(ModelCanonicalizer.canonicalID("qwen3.8-max") == "qwen3.8-max")
        #expect(ModelCanonicalizer.canonicalID("gpt-5.4-mini") == "gpt-5.4-mini")
        #expect(ModelCanonicalizer.canonicalID("context_history") == ModelCanonicalizer.unclassifiedID)
        #expect(ModelCanonicalizer.canonicalID("unknown") == ModelCanonicalizer.unclassifiedID)
    }

    @Test("families and display names")
    func familiesAndNames() {
        #expect(ModelCanonicalizer.family(ofCanonicalID: "claude-opus-5-5") == .claude)
        #expect(ModelCanonicalizer.family(ofCanonicalID: "gpt-6.2-sol") == .gpt)
        #expect(ModelCanonicalizer.family(ofCanonicalID: "o3-pro") == .gpt)
        #expect(ModelCanonicalizer.family(ofCanonicalID: "gemini-4-argon") == .gemini)
        #expect(ModelCanonicalizer.family(ofCanonicalID: "deepseek-v4-flash") == .deepseek)
        #expect(ModelCanonicalizer.family(ofCanonicalID: "ox-alpha-free") == .other)

        #expect(ModelCanonicalizer.displayName(forCanonicalID: "claude-opus-5-5") == "Claude Opus 5.5")
        #expect(ModelCanonicalizer.displayName(forCanonicalID: "claude-opus-5") == "Claude Opus 5")
        #expect(ModelCanonicalizer.displayName(forCanonicalID: "gpt-6.2-sol") == "GPT-6.2 Sol")
        #expect(ModelCanonicalizer.displayName(forCanonicalID: "gpt-6-astra") == "GPT-6 Astra")
        #expect(ModelCanonicalizer.displayName(forCanonicalID: "gemini-4-neon") == "Gemini 4 Neon")
        #expect(ModelCanonicalizer.displayName(forCanonicalID: "gpt-image-2") == "GPT Image 2")
        #expect(ModelCanonicalizer.displayName(forCanonicalID: "glm-5.4") == "GLM-5.4")
        #expect(ModelCanonicalizer.displayName(forCanonicalID: ModelCanonicalizer.unclassifiedID, locale: Locale(identifier: "zh-Hans")) == "未归类")
        #expect(ModelCanonicalizer.displayName(forCanonicalID: ModelCanonicalizer.unclassifiedID, locale: Locale(identifier: "en")) == "Unclassified")
    }

    @Test("ocx all-time models merge across pools and providers without losing totals")
    func mergeAllTimeModels() throws {
        let report = try OcxUsageMapper.map(jsonData: FixtureLoader.loadData("ocx-usage-all.json"), expectedRange: .all)
        let merged = report.mergedModels

        #expect(report.models.count == 12)
        #expect(merged.count == 7)
        #expect(merged.reduce(0) { $0 + $1.requests } == report.models.reduce(0) { $0 + $1.requests })
        #expect(merged.reduce(Int64(0)) { $0 + $1.totalTokens } == report.models.reduce(Int64(0)) { $0 + $1.totalTokens })

        let opus = try #require(merged.first { $0.canonicalID == "claude-opus-5-5" })
        #expect(merged.first?.canonicalID == "claude-opus-5-5")
        #expect(opus.displayName == "Claude Opus 5.5")
        #expect(opus.requests == 43)
        #expect(opus.totalTokens == 2_420_000)
        #expect(Set(opus.sources.map(\.provider)) == ["anthropic", "anthropic2", "cursor", "google-antigravity"])
        #expect(opus.sources.first?.provider == "anthropic")

        let sol = try #require(merged.first { $0.canonicalID == "gpt-6.2-sol" })
        #expect(sol.requests == 15)
        #expect(sol.sources.count == 3)

        #expect(merged.last?.isUnclassified == true)
        #expect(merged.filter(\.isUnclassified).count == 1)
    }

    @Test("anthropic pool providers merge into one provider row")
    func mergeProviders() throws {
        let report = try OcxUsageMapper.map(jsonData: FixtureLoader.loadData("ocx-usage-all.json"), expectedRange: .all)
        let merged = report.mergedProviders
        let anthropic = try #require(merged.first { $0.key == "anthropic" })
        let rawAnthropic = report.providers.filter { ["anthropic", "anthropic2", "anthropic-native"].contains($0.provider.rawValue) }

        #expect(anthropic.displayName == "Anthropic")
        #expect(anthropic.requests == rawAnthropic.reduce(0) { $0 + $1.requests })
        #expect(anthropic.totalTokens == rawAnthropic.reduce(Int64(0)) { $0 + $1.totalTokens })
        #expect(merged.count == report.providers.count - (rawAnthropic.count - 1))
    }

    @Test("daily family totals add up to the day's model totals")
    func dailyFamilies() throws {
        let report = try OcxUsageMapper.map(jsonData: FixtureLoader.loadData("ocx-usage-7d.json"), expectedRange: .sevenDays)
        for day in report.days {
            let familySum = day.tokensByFamily.values.reduce(Int64(0), +)
            #expect(familySum == day.models.reduce(Int64(0)) { $0 + $1.totalTokens })
        }
        let latest = try #require(report.days.last)
        #expect((latest.tokensByFamily[.claude] ?? 0) > 0)
        #expect((latest.tokensByFamily[.gpt] ?? 0) > 0)
    }

    @Test("Claude Code dated model ids merge and totals stay unchanged")
    func claudeModelsMerge() throws {
        let summary = try ClaudeHistoryReader.decode(jsonData: FixtureLoader.loadData("claude-stats-cache.json"))
        #expect(summary.models.contains { $0.model == "claude-sonnet-4-5" })
        #expect(!summary.models.contains { $0.model.hasSuffix("20250929") })
        #expect(summary.models.contains { $0.model == "claude-haiku-4-5" })
        #expect(!summary.models.contains { $0.model.hasSuffix("20251001") })
        #expect(summary.nonCachedTokens == 12_500)
        #expect(summary.totalTokensIncludingCache == 69_005)
    }

    @Test("Partial vs all-missing cost and cache observations merge consistently")
    func partialAndMissingObservations() {
        let withCost = UsageModelRow(
            provider: .anthropic,
            model: "claude-opus-5-5",
            requests: 10,
            inputTokens: 1_000,
            outputTokens: 200,
            cacheReadInputTokens: 500,
            cacheCreationInputTokens: 100,
            cacheObservedInputTokens: 1_000,
            totalTokens: 1_200,
            estimatedCostUsd: 1.5
        )
        let missingBoth = UsageModelRow(
            provider: .cursor,
            model: "claude-opus-5-5",
            requests: 5,
            inputTokens: 500,
            outputTokens: 100,
            cacheReadInputTokens: 0,
            cacheCreationInputTokens: 0,
            cacheObservedInputTokens: 0,
            totalTokens: 600,
            estimatedCostUsd: nil
        )
        let missingAllModel = UsageModelRow(
            provider: .openai,
            model: "gpt-unobserved",
            requests: 2,
            inputTokens: 300,
            outputTokens: 50,
            cacheReadInputTokens: 0,
            cacheCreationInputTokens: 0,
            cacheObservedInputTokens: nil,
            totalTokens: 350,
            estimatedCostUsd: nil
        )

        let merged = UsageMerger.mergeModels([withCost, missingBoth, missingAllModel])
        let opus = merged.first { $0.canonicalID == "claude-opus-5-5" }
        #expect(opus?.estimatedCostUsd == 1.5)
        #expect(opus?.nonCachedTotalTokens == 600)

        let unobs = merged.first { $0.canonicalID == "gpt-unobserved" }
        #expect(unobs?.estimatedCostUsd == nil)
        #expect(unobs?.nonCachedTotalTokens == nil)
    }

    @Test("provider display names sanitize unknown keys and preserve agy")
    func providerDisplayNameSafety() {
        #expect(ModelCanonicalizer.providerDisplayName(forKey: "agy") == "agy")
        #expect(ModelCanonicalizer.providerDisplayName(forKey: "anthropic2", locale: Locale(identifier: "zh-Hans")) == "Anthropic 槽2")
        #expect(ModelCanonicalizer.providerDisplayName(forKey: "anthropic2", locale: Locale(identifier: "en")) == "Anthropic Slot 2")
        let sanitized = ModelCanonicalizer.providerDisplayName(forKey: "reviewer@example.invalid")
        #expect(!sanitized.contains("@"))
        #expect(!sanitized.contains("example.invalid"))
    }

    @Test("P2-4: dailyRequestsByFamily preserves authoritative day.requests across fixture discrepancy and residual days")
    func dailyRequestsMatchAuthoritativeDayTotals() throws {
        let report = try OcxUsageMapper.map(jsonData: FixtureLoader.loadData("ocx-usage-all.json"), expectedRange: .all)
        let dec2 = try #require(report.days.first { $0.date == "2026-12-02" })
        #expect(dec2.requests == 12)
        #expect(dec2.models.reduce(0) { $0 + $1.requests } == 13)

        let breakdown = UsageMerger.dailyRequestsByFamily(for: dec2)
        #expect(breakdown.hasModelDiscrepancy == true)
        let sum = breakdown.valuesByFamily.values.reduce(0.0, +)
        #expect(abs(sum - 12.0) < 1e-9)

        let residualDay = UsageDayPoint(
            date: "2026-12-03",
            requests: 100,
            measuredRequests: 80,
            totalTokens: 1_000,
            models: [
                UsageModelRow(
                    provider: .anthropic,
                    model: "claude-opus-5-5",
                    requests: 80,
                    inputTokens: 700,
                    outputTokens: 100,
                    cacheReadInputTokens: 0,
                    cacheCreationInputTokens: 0,
                    cacheObservedInputTokens: 700,
                    totalTokens: 800
                )
            ]
        )
        let resBreakdown = UsageMerger.dailyRequestsByFamily(for: residualDay)
        #expect(resBreakdown.hasModelDiscrepancy == true)
        #expect(resBreakdown.valuesByFamily[.claude] == 80)
        #expect(resBreakdown.valuesByFamily[.other] == 20)
        #expect(resBreakdown.valuesByFamily.values.reduce(0.0, +) == 100)

        let emptyModelDay = UsageDayPoint(date: "2026-12-04", requests: 42, measuredRequests: 0, totalTokens: 500)
        let emptyBreakdown = UsageMerger.dailyRequestsByFamily(for: emptyModelDay)
        #expect(emptyBreakdown.valuesByFamily[.other] == 42)
    }

    @Test("B-5: monthlyOcxNonCachedStats marks a day missing whenever any model lacks cache observation")
    func monthlyOcxObservabilityStats() throws {
        let report = try OcxUsageMapper.map(jsonData: FixtureLoader.loadData("ocx-usage-all.json"), expectedRange: .all)
        let fixtureStats = UsageMerger.monthlyOcxNonCachedStats(from: report.days)
        #expect(fixtureStats.count == 3)
        #expect(fixtureStats["2026-10"]?.missingDetailDays == 0)
        #expect(fixtureStats["2026-11"]?.missingDetailDays == 1)
        #expect(fixtureStats["2026-12"]?.missingDetailDays == 1)

        let dayWithDetails = UsageDayPoint(
            date: "2026-12-01",
            requests: 2,
            measuredRequests: 2,
            totalTokens: 100,
            models: [
                UsageModelRow(
                    provider: .openai,
                    model: "gpt-6.2-sol",
                    requests: 2,
                    inputTokens: 80,
                    outputTokens: 20,
                    cacheReadInputTokens: 0,
                    cacheCreationInputTokens: 0,
                    cacheObservedInputTokens: 80,
                    totalTokens: 100
                )
            ]
        )
        let dayMissingModels = UsageDayPoint(
            date: "2026-12-02",
            requests: 10,
            measuredRequests: 0,
            totalTokens: 500,
            models: []
        )
        let dayPartialModelTokens = UsageDayPoint(
            date: "2026-12-03",
            requests: 5,
            measuredRequests: 2,
            totalTokens: 1_000,
            models: [
                UsageModelRow(
                    provider: .anthropic,
                    model: "claude-opus-5-5",
                    requests: 2,
                    inputTokens: 500,
                    outputTokens: 100,
                    cacheReadInputTokens: 0,
                    cacheCreationInputTokens: 0,
                    cacheObservedInputTokens: 500,
                    totalTokens: 600
                )
            ]
        )

        let stats = UsageMerger.monthlyOcxNonCachedStats(from: [dayWithDetails, dayMissingModels, dayPartialModelTokens])
        let dec = try #require(stats["2026-12"])
        #expect(dec.totalDays == 3)
        #expect(dec.measuredDays == 1)
        #expect(dec.missingDetailDays == 2)
        #expect(dec.nonCachedTokens == 700)

        let dayWithOneUnobservedModel = UsageDayPoint(
            date: "2026-12-04",
            requests: 2,
            measuredRequests: 1,
            totalTokens: 200,
            models: [
                UsageModelRow(
                    provider: .openai,
                    model: "gpt-6.2-sol",
                    requests: 1,
                    inputTokens: 80,
                    outputTokens: 20,
                    cacheReadInputTokens: 0,
                    cacheCreationInputTokens: 0,
                    cacheObservedInputTokens: 80,
                    totalTokens: 100
                ),
                UsageModelRow(
                    provider: .cursor,
                    model: "auto-intelligence",
                    requests: 1,
                    inputTokens: 90,
                    outputTokens: 10,
                    cacheReadInputTokens: 0,
                    cacheCreationInputTokens: 0,
                    cacheObservedInputTokens: nil,
                    totalTokens: 100
                )
            ]
        )
        let partialModelStats = UsageMerger.monthlyOcxNonCachedStats(from: [dayWithOneUnobservedModel])
        let decPartial = try #require(partialModelStats["2026-12"])
        #expect(decPartial.totalDays == 1)
        #expect(decPartial.measuredDays == 0)
        #expect(decPartial.missingDetailDays == 1)
        #expect(decPartial.nonCachedTokens == 100)
    }

    @Test("OcxUsageMapper supplements missing non-free costs, excludes free tier, marks DeepSeek actual spend, and conserves totals")
    func ocxCostSupplementationFreeAndActualSpend() throws {
        let syntheticJson = """
        {
          "range": "all",
          "surface": "all",
          "since": null,
          "generatedAt": "2026-12-05T12:00:00Z",
          "summary": {
            "requests": 16,
            "measuredRequests": 16,
            "unreportedRequests": 0,
            "inputTokens": 2001000,
            "outputTokens": 400500,
            "cachedInputTokens": 500000,
            "cacheReadInputTokens": 500000,
            "cacheCreationInputTokens": 0,
            "reasoningOutputTokens": 0,
            "totalTokens": 2401500,
            "coverageRatio": 1.0,
            "estimatedCostUsd": 25.0,
            "cacheObservedInputTokens": 1000000
          },
          "days": [
            {
              "date": "2026-12-01",
              "requests": 3,
              "measuredRequests": 3,
              "reportedRequests": 3,
              "totalTokens": 1200000,
              "estimatedCostUsd": null,
              "models": [
                {
                  "model": "glm-5.4",
                  "provider": "zai",
                  "requests": 3,
                  "totalTokens": 1200000,
                  "inputTokens": 1000000,
                  "outputTokens": 200000,
                  "cacheReadInputTokens": 500000,
                  "cacheCreationInputTokens": 0,
                  "cacheObservedInputTokens": 1000000,
                  "estimatedCostUsd": null
                }
              ]
            }
          ],
          "models": [
            {
              "model": "gpt-6.2-astra",
              "provider": "openai",
              "requests": 2,
              "totalTokens": 1500,
              "inputTokens": 1000,
              "outputTokens": 500,
              "cacheReadInputTokens": 0,
              "cacheCreationInputTokens": 0,
              "estimatedCostUsd": 1.5
            },
            {
              "model": "glm-5.4",
              "provider": "zai",
              "requests": 3,
              "totalTokens": 1200000,
              "inputTokens": 1000000,
              "outputTokens": 200000,
              "cacheReadInputTokens": 500000,
              "cacheCreationInputTokens": 0,
              "cacheObservedInputTokens": 1000000,
              "estimatedCostUsd": null
            },
            {
              "model": "ox-alpha-free",
              "provider": "opencode-free",
              "requests": 1,
              "totalTokens": 150000,
              "inputTokens": 100000,
              "outputTokens": 50000,
              "cacheReadInputTokens": 0,
              "cacheCreationInputTokens": 0,
              "estimatedCostUsd": 0
            },
            {
              "model": "custom-model-free",
              "provider": "zai",
              "requests": 1,
              "totalTokens": 150000,
              "inputTokens": 100000,
              "outputTokens": 50000,
              "cacheReadInputTokens": 0,
              "cacheCreationInputTokens": 0,
              "estimatedCostUsd": null
            },
            {
              "model": "auto-intelligence",
              "provider": "cursor",
              "requests": 4,
              "totalTokens": 500000,
              "inputTokens": 400000,
              "outputTokens": 100000,
              "cacheReadInputTokens": 0,
              "cacheCreationInputTokens": 0,
              "estimatedCostUsd": null
            },
            {
              "model": "deepseek-v4-flash",
              "provider": "deepseek",
              "requests": 5,
              "totalTokens": 600000,
              "inputTokens": 500000,
              "outputTokens": 100000,
              "cacheReadInputTokens": 0,
              "cacheCreationInputTokens": 0,
              "estimatedCostUsd": 23.5
            }
          ],
          "providers": [
            { "provider": "openai", "requests": 2, "measuredRequests": 2, "totalTokens": 1500, "estimatedCostUsd": 1.5, "shareRatio": 0.01 },
            { "provider": "zai", "requests": 4, "measuredRequests": 4, "totalTokens": 1350000, "estimatedCostUsd": null, "shareRatio": 0.5 },
            { "provider": "opencode-free", "requests": 1, "measuredRequests": 1, "totalTokens": 150000, "estimatedCostUsd": 0, "shareRatio": 0.05 },
            { "provider": "cursor", "requests": 4, "measuredRequests": 4, "totalTokens": 500000, "estimatedCostUsd": null, "shareRatio": 0.2 },
            { "provider": "deepseek", "requests": 5, "measuredRequests": 5, "totalTokens": 600000, "estimatedCostUsd": 23.5, "shareRatio": 0.24 }
          ]
        }
        """

        let report = try OcxUsageMapper.map(jsonData: Data(syntheticJson.utf8), expectedRange: .all, timeZone: TimeZone(secondsFromGMT: 0)!)
        #expect(abs((report.summary.ocxNativeCostUsd ?? 0) - 25.0) < 1e-6)
        #expect(abs(report.summary.supplementedCostUsd - 1.71) < 1e-6)
        #expect(abs((report.summary.estimatedCostUsd ?? 0) - 26.71) < 1e-6)
        #expect(abs((report.summary.actualSpendUsd ?? 0) - 23.5) < 1e-6)
        #expect(report.summary.unpricedTokens == 500_000)

        let glm = try #require(report.mergedModels.first { $0.canonicalID == "glm-5.4" })
        #expect(abs((glm.estimatedCostUsd ?? 0) - 1.71) < 1e-6)
        #expect(abs(glm.supplementedCostUsd - 1.71) < 1e-6)
        #expect(glm.unpricedTokens == 0)

        let freeProviderModel = try #require(report.mergedModels.first { $0.canonicalID == "ox-alpha-free" })
        #expect(freeProviderModel.supplementedCostUsd == 0)
        #expect(freeProviderModel.unpricedTokens == 0)

        let freeSuffixModel = try #require(report.mergedModels.first { $0.canonicalID == "custom-model-free" })
        #expect(freeSuffixModel.supplementedCostUsd == 0)
        #expect(freeSuffixModel.unpricedTokens == 0)

        let cursorModel = try #require(report.mergedModels.first { $0.canonicalID == "auto-intelligence" })
        #expect(cursorModel.estimatedCostUsd == nil)
        #expect(cursorModel.unpricedTokens == 500_000)

        let deepseekModel = try #require(report.mergedModels.first { $0.canonicalID == "deepseek-v4-flash" })
        #expect(abs((deepseekModel.actualSpendUsd ?? 0) - 23.5) < 1e-6)
        #expect(deepseekModel.family == .deepseek)
        #expect(deepseekModel.supplementedCostUsd == 0)

        let deepseekProvider = try #require(report.mergedProviders.first { $0.displayName == "DeepSeek" || $0.rawProviders.contains("deepseek") })
        #expect(abs((deepseekProvider.actualSpendUsd ?? 0) - 23.5) < 1e-6)
        let zaiProvider = try #require(report.mergedProviders.first { $0.rawProviders.contains("zai") })
        #expect(abs(zaiProvider.supplementedCostUsd - 1.71) < 1e-6)
        #expect(abs((zaiProvider.estimatedCostUsd ?? 0) - 1.71) < 1e-6)
    }

    @Test("ocx-usage-all fixture supplements zai/glm-5.4, flags cursor/auto-intelligence unpriced tokens, and conserves all cost totals")
    func ocxAllTimeFixtureSupplementationAndUnpriced() throws {
        let report = try OcxUsageMapper.map(
            jsonData: FixtureLoader.loadData("ocx-usage-all.json"),
            expectedRange: .all,
            timeZone: TimeZone(identifier: "Asia/Shanghai") ?? .current
        )

        let glm = try #require(report.mergedModels.first { $0.canonicalID == "glm-5.4" })
        #expect(abs(glm.supplementedCostUsd - 2.272) < 1e-9)
        #expect(abs((glm.estimatedCostUsd ?? 0) - glm.supplementedCostUsd) < 1e-9)
        #expect(glm.unpricedTokens == 0)

        let cursorAuto = try #require(report.mergedModels.first { $0.canonicalID == "auto-intelligence" })
        #expect(cursorAuto.estimatedCostUsd == nil)
        #expect(cursorAuto.unpricedTokens == 200_000)

        let freeDeepseek = try #require(report.mergedModels.first { $0.canonicalID == "deepseek-v4-flash-free" })
        #expect(freeDeepseek.supplementedCostUsd == 0)
        #expect(freeDeepseek.unpricedTokens == 0)

        let deepseek = try #require(report.mergedModels.first { $0.canonicalID == "deepseek-v4-flash" })
        #expect(abs((deepseek.actualSpendUsd ?? 0) - 1.25) < 1e-9)

        let modelSuppSum = report.mergedModels.reduce(0.0) { $0 + $1.supplementedCostUsd }
        let providerSuppSum = report.mergedProviders.reduce(0.0) { $0 + $1.supplementedCostUsd }
        let modelUnpricedSum = report.mergedModels.reduce(Int64(0)) { $0 + $1.unpricedTokens }
        let providerUnpricedSum = report.mergedProviders.reduce(Int64(0)) { $0 + $1.unpricedTokens }
        #expect(abs(modelSuppSum - report.summary.supplementedCostUsd) < 1e-6)
        #expect(abs(providerSuppSum - report.summary.supplementedCostUsd) < 1e-6)
        #expect(modelUnpricedSum == report.summary.unpricedTokens)
        #expect(providerUnpricedSum == report.summary.unpricedTokens)
        #expect(abs((report.summary.estimatedCostUsd ?? 0) - ((report.summary.ocxNativeCostUsd ?? 0) + report.summary.supplementedCostUsd)) < 1e-6)
    }

    @Test("F4 #1 (F8 single rule): Each layer preserves its own read-only native cost without lower-layer fallback, and clamps actual <= total")
    func f4_1_layerNativePriorityFallbackAndActualCap() throws {
        let jsonA = """
        {
          "range": "7d",
          "surface": "all",
          "generatedAt": 1796558400000,
          "summary": {
            "requests": 2,
            "inputTokens": 2000000,
            "outputTokens": 0,
            "totalTokens": 2000000
          },
          "days": [
            {
              "date": "2026-12-01",
              "requests": 2,
              "inputTokens": 2000000,
              "outputTokens": 0,
              "totalTokens": 2000000,
              "models": [
                {
                  "provider": "deepseek",
                  "model": "deepseek-v4-pro",
                  "requests": 1,
                  "inputTokens": 1000000,
                  "outputTokens": 0,
                  "totalTokens": 1000000,
                  "estimatedCostUsd": 2.0
                },
                {
                  "provider": "zai",
                  "model": "glm-5.4",
                  "requests": 1,
                  "inputTokens": 1000000,
                  "outputTokens": 0,
                  "totalTokens": 1000000
                }
              ]
            }
          ],
          "models": [
            {
              "provider": "deepseek",
              "model": "deepseek-v4-pro",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": 2.0
            },
            {
              "provider": "zai",
              "model": "glm-5.4",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000
            }
          ],
          "providers": [
            {
              "provider": "deepseek",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": 2.0
            },
            {
              "provider": "zai",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000
            }
          ]
        }
        """
        let reportA = try OcxUsageMapper.map(jsonData: Data(jsonA.utf8), expectedRange: .sevenDays)
        #expect(reportA.summary.ocxNativeCostUsd == nil)
        #expect(abs(reportA.summary.supplementedCostUsd - 1.40) < 1e-6)
        #expect(abs((reportA.summary.estimatedCostUsd ?? 0) - 1.40) < 1e-6)
        #expect(abs((reportA.summary.actualSpendUsd ?? 0) - 1.40) < 1e-6)
        #expect((reportA.summary.actualSpendUsd ?? 0) <= (reportA.summary.estimatedCostUsd ?? 0) + 1e-9)
        let dayA = try #require(reportA.days.first)
        #expect(dayA.ocxNativeCostUsd == nil)
        #expect(abs((dayA.estimatedCostUsd ?? 0) - 1.40) < 1e-6)
        #expect(abs(dayA.supplementedCostUsd - 1.40) < 1e-6)
        #expect(abs((dayA.actualSpendUsd ?? 0) - 1.40) < 1e-6)

        let jsonB = """
        {
          "range": "7d",
          "surface": "all",
          "generatedAt": 1796558400000,
          "summary": {
            "requests": 1,
            "inputTokens": 1000000,
            "outputTokens": 0,
            "totalTokens": 1000000
          },
          "days": [],
          "models": [],
          "providers": [
            {
              "provider": "deepseek",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": 2.0
            }
          ]
        }
        """
        let reportB = try OcxUsageMapper.map(jsonData: Data(jsonB.utf8), expectedRange: .sevenDays)
        #expect(reportB.summary.ocxNativeCostUsd == nil)
        #expect(reportB.summary.estimatedCostUsd == nil)
        #expect(reportB.summary.actualSpendUsd == nil)
        #expect(abs((reportB.providers[0].estimatedCostUsd ?? 0) - 2.0) < 1e-6)
        #expect(abs((reportB.providers[0].actualSpendUsd ?? 0) - 2.0) < 1e-6)

        let jsonClamp = """
        {
          "range": "7d",
          "surface": "all",
          "generatedAt": 1796558400000,
          "summary": {
            "requests": 1,
            "inputTokens": 1000000,
            "outputTokens": 0,
            "totalTokens": 1000000,
            "estimatedCostUsd": 1.5
          },
          "days": [],
          "models": [
            {
              "provider": "deepseek",
              "model": "deepseek-v4-pro",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": 2.0
            }
          ],
          "providers": [
            {
              "provider": "deepseek",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": 2.0
            }
          ]
        }
        """
        let reportClamp = try OcxUsageMapper.map(jsonData: Data(jsonClamp.utf8), expectedRange: .sevenDays)
        #expect(abs((reportClamp.summary.estimatedCostUsd ?? 0) - 1.5) < 1e-6)
        #expect(abs((reportClamp.summary.actualSpendUsd ?? 0) - 1.5) < 1e-6)
        #expect((reportClamp.summary.actualSpendUsd ?? 0) <= (reportClamp.summary.estimatedCostUsd ?? 0) + 1e-9)
    }

    @Test("F4 #2: Supplementation derives from range model tokens, allocates proportionally across days with remainder on rangeLastDay, and skips when range native > 0")
    func f4_2_rangeModelSupplementationAllocatesProportionallyAndRemainderToLastDay() throws {
        let jsonA = """
        {
          "range": "7d",
          "surface": "all",
          "generatedAt": 1796558400000,
          "summary": {
            "requests": 2,
            "inputTokens": 3000000,
            "outputTokens": 0,
            "totalTokens": 3000000,
            "estimatedCostUsd": 2.0
          },
          "days": [
            {
              "date": "2026-12-01",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "models": [
                {
                  "provider": "zai",
                  "model": "glm-5.4",
                  "requests": 1,
                  "inputTokens": 1000000,
                  "outputTokens": 0,
                  "totalTokens": 1000000
                }
              ]
            },
            {
              "date": "2026-12-02",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": 2.0,
              "models": [
                {
                  "provider": "deepseek",
                  "model": "deepseek-v4-pro",
                  "requests": 1,
                  "inputTokens": 1000000,
                  "outputTokens": 0,
                  "totalTokens": 1000000,
                  "estimatedCostUsd": 2.0
                }
              ]
            }
          ],
          "models": [
            {
              "provider": "zai",
              "model": "glm-5.4",
              "requests": 1,
              "inputTokens": 2000000,
              "outputTokens": 0,
              "totalTokens": 2000000
            },
            {
              "provider": "deepseek",
              "model": "deepseek-v4-pro",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": 2.0
            }
          ],
          "providers": [
            {
              "provider": "zai",
              "requests": 1,
              "inputTokens": 2000000,
              "outputTokens": 0,
              "totalTokens": 2000000
            },
            {
              "provider": "deepseek",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": 2.0
            }
          ]
        }
        """
        let reportA = try OcxUsageMapper.map(jsonData: Data(jsonA.utf8), expectedRange: .sevenDays)
        let glm = try #require(reportA.models.first { $0.model == "glm-5.4" })
        #expect(abs(glm.supplementedCostUsd - 2.80) < 1e-6)
        #expect(abs((glm.estimatedCostUsd ?? 0) - 2.80) < 1e-6)

        #expect(reportA.days.count == 2)
        let day1 = reportA.days[0]
        let day2 = reportA.days[1]
        #expect(abs(day1.supplementedCostUsd - 1.40) < 1e-6)
        #expect(abs((day1.estimatedCostUsd ?? 0) - 1.40) < 1e-6)
        #expect(abs(day2.supplementedCostUsd - 1.40) < 1e-6)
        #expect(abs((day2.estimatedCostUsd ?? 0) - 3.40) < 1e-6)
        #expect(abs((day2.actualSpendUsd ?? 0) - 2.0) < 1e-6)

        #expect(abs(reportA.summary.supplementedCostUsd - 2.80) < 1e-6)
        #expect(abs((reportA.summary.estimatedCostUsd ?? 0) - 4.80) < 1e-6)
        #expect(abs((reportA.summary.actualSpendUsd ?? 0) - 2.0) < 1e-6)
        let dayCostSum = reportA.days.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
        #expect(abs(dayCostSum - 4.80) < 1e-6)

        let jsonB = """
        {
          "range": "7d",
          "surface": "all",
          "generatedAt": 1796558400000,
          "summary": {
            "requests": 1,
            "inputTokens": 2000000,
            "outputTokens": 0,
            "totalTokens": 2000000,
            "estimatedCostUsd": 3.0
          },
          "days": [
            {
              "date": "2026-12-01",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "models": [
                {
                  "provider": "zai",
                  "model": "glm-5.4",
                  "requests": 1,
                  "inputTokens": 1000000,
                  "outputTokens": 0,
                  "totalTokens": 1000000
                }
              ]
            }
          ],
          "models": [
            {
              "provider": "zai",
              "model": "glm-5.4",
              "requests": 1,
              "inputTokens": 2000000,
              "outputTokens": 0,
              "totalTokens": 2000000,
              "estimatedCostUsd": 3.0
            }
          ],
          "providers": [
            {
              "provider": "zai",
              "requests": 1,
              "inputTokens": 2000000,
              "outputTokens": 0,
              "totalTokens": 2000000,
              "estimatedCostUsd": 3.0
            }
          ]
        }
        """
        let reportB = try OcxUsageMapper.map(jsonData: Data(jsonB.utf8), expectedRange: .sevenDays)
        #expect(abs(reportB.summary.supplementedCostUsd - 1.40) < 1e-6)
        #expect(abs(reportB.days[0].supplementedCostUsd - 1.40) < 1e-6)
        #expect(abs(reportB.models[0].supplementedCostUsd - 1.40) < 1e-6)
        #expect(abs((reportB.models[0].ocxNativeCostUsd ?? 0) - 3.0) < 1e-6)
        #expect(abs((reportB.summary.estimatedCostUsd ?? 0) - 4.40) < 1e-6)
    }

    @Test("F4 #4: DeepSeek explicit $0 preserves 0 actual spend without supplementing, while nil cost supplements without setting actual spend")
    func f4_4_deepseekExplicitZeroPreservedAndMissingCostSupplementedWithoutActualSpend() throws {
        let jsonZero = """
        {
          "range": "7d",
          "surface": "all",
          "generatedAt": 1796558400000,
          "summary": {
            "requests": 1,
            "inputTokens": 1000000,
            "outputTokens": 0,
            "totalTokens": 1000000,
            "estimatedCostUsd": 0
          },
          "days": [
            {
              "date": "2026-12-01",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": 0,
              "models": [
                {
                  "provider": "deepseek",
                  "model": "deepseek-v4-pro",
                  "requests": 1,
                  "inputTokens": 1000000,
                  "outputTokens": 0,
                  "totalTokens": 1000000,
                  "estimatedCostUsd": 0
                }
              ]
            }
          ],
          "models": [
            {
              "provider": "deepseek",
              "model": "deepseek-v4-pro",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": 0
            }
          ],
          "providers": [
            {
              "provider": "deepseek",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": 0
            }
          ]
        }
        """
        let reportZero = try OcxUsageMapper.map(jsonData: Data(jsonZero.utf8), expectedRange: .sevenDays)
        #expect(reportZero.summary.actualSpendUsd == 0)
        #expect(reportZero.summary.estimatedCostUsd == 0)
        #expect(reportZero.summary.supplementedCostUsd == 0)
        #expect(reportZero.models[0].actualSpendUsd == 0)
        #expect(reportZero.models[0].estimatedCostUsd == 0)
        #expect(reportZero.providers[0].actualSpendUsd == 0)

        let jsonMissing = """
        {
          "range": "7d",
          "surface": "all",
          "generatedAt": 1796558400000,
          "summary": {
            "requests": 1,
            "inputTokens": 1000000,
            "outputTokens": 0,
            "totalTokens": 1000000
          },
          "days": [
            {
              "date": "2026-12-01",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "models": [
                {
                  "provider": "deepseek",
                  "model": "deepseek-v4-pro",
                  "requests": 1,
                  "inputTokens": 1000000,
                  "outputTokens": 0,
                  "totalTokens": 1000000
                }
              ]
            }
          ],
          "models": [
            {
              "provider": "deepseek",
              "model": "deepseek-v4-pro",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000
            }
          ],
          "providers": [
            {
              "provider": "deepseek",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000
            }
          ]
        }
        """
        let reportMissing = try OcxUsageMapper.map(jsonData: Data(jsonMissing.utf8), expectedRange: .sevenDays)
        #expect(reportMissing.summary.actualSpendUsd == nil)
        #expect(abs(reportMissing.summary.supplementedCostUsd - 0.66) < 1e-6)
        #expect(abs((reportMissing.summary.estimatedCostUsd ?? 0) - 0.66) < 1e-6)
        #expect(reportMissing.models[0].actualSpendUsd == nil)
        #expect(abs(reportMissing.models[0].supplementedCostUsd - 0.66) < 1e-6)
        #expect(reportMissing.providers[0].actualSpendUsd == nil)
    }

    @Test("F4 #5: Rows with only totalTokens and no input/output breakdown keep cost nil and count all tokens in unpricedTokens")
    func f4_5_totalTokensOnlyHasNilCostAndUnpricedTokens() throws {
        for zeroSplit in [false, true] {
            let splitFields = zeroSplit ? "\"inputTokens\": 0, \"outputTokens\": 0, \"cachedInputTokens\": 0," : ""
            let json = """
            {
              "range": "7d",
              "surface": "all",
              "generatedAt": 1796558400000,
              "summary": {
                "requests": 1,
                \(splitFields)
                "totalTokens": 1000000
              },
              "days": [
                {
                  "date": "2026-12-01",
                  "requests": 1,
                  "totalTokens": 1000000,
                  "models": [
                    {
                      "provider": "zai",
                      "model": "glm-5.4",
                      "requests": 1,
                      \(splitFields)
                      "totalTokens": 1000000
                    }
                  ]
                }
              ],
              "models": [
                {
                  "provider": "zai",
                  "model": "glm-5.4",
                  "requests": 1,
                  \(splitFields)
                  "totalTokens": 1000000
                }
              ],
              "providers": [
                {
                  "provider": "zai",
                  "requests": 1,
                  \(splitFields)
                  "totalTokens": 1000000
                }
              ]
            }
            """
            let report = try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .sevenDays)
            let glm = try #require(report.models.first)
            #expect(glm.hasTokenBreakdown == false)
            #expect(glm.nonCachedTotalTokens == nil)
            #expect(glm.estimatedCostUsd == nil)
            #expect(glm.supplementedCostUsd == 0)
            #expect(glm.unpricedTokens == 1_000_000)
            #expect(report.summary.estimatedCostUsd == nil)
            #expect(report.summary.supplementedCostUsd == 0)
            #expect(report.summary.unpricedTokens == 1_000_000)
        }
    }

    @Test("F4 #10: Negative cost is treated as anomalous (nil cost, unpricedTokens, zero supplementation, idempotent re-pricing)")
    func f4_10_negativeCostIsAnomalousUnpricedAndNeverSupplemented() throws {
        let json = """
        {
          "range": "7d",
          "surface": "all",
          "generatedAt": 1796558400000,
          "summary": {
            "requests": 1,
            "inputTokens": 1000000,
            "outputTokens": 0,
            "totalTokens": 1000000,
            "estimatedCostUsd": -1.0
          },
          "days": [
            {
              "date": "2026-12-01",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": -1.0,
              "models": [
                {
                  "provider": "zai",
                  "model": "glm-5.4",
                  "requests": 1,
                  "inputTokens": 1000000,
                  "outputTokens": 0,
                  "totalTokens": 1000000,
                  "estimatedCostUsd": -1.0
                }
              ]
            }
          ],
          "models": [
            {
              "provider": "zai",
              "model": "glm-5.4",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": -1.0
            }
          ],
          "providers": [
            {
              "provider": "zai",
              "requests": 1,
              "inputTokens": 1000000,
              "outputTokens": 0,
              "totalTokens": 1000000,
              "estimatedCostUsd": -1.0
            }
          ]
        }
        """
        let report = try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .sevenDays)
        #expect(report.summary.hasInvalidCost == true)
        #expect(report.summary.estimatedCostUsd == nil)
        #expect(report.summary.supplementedCostUsd == 0)
        #expect(report.summary.actualSpendUsd == nil)
        #expect(report.summary.unpricedTokens == 1_000_000)

        let glm = try #require(report.models.first)
        #expect(glm.hasInvalidCost == true)
        #expect(glm.estimatedCostUsd == nil)
        #expect(glm.supplementedCostUsd == 0)
        #expect(glm.unpricedTokens == 1_000_000)

        let reapplied = OcxUsageMapper.applyingPricing(to: report)
        #expect(reapplied == report)
    }

    @Test("F8 · F6-review #1 & idempotency: Read-only ocxNativeCostUsd keeps day 2 supplementation across repeated applyingPricing")
    func f8_review1_andIdempotency() throws {
        let json = """
        {
          "range": "7d",
          "surface": "all",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000 },
          "days": [
            {
              "date": "2026-12-01",
              "requests": 1,
              "totalTokens": 1000000,
              "models": [
                {
                  "provider": "zai",
                  "model": "glm-5.4",
                  "requests": 1,
                  "inputTokens": 1000000,
                  "outputTokens": 0,
                  "totalTokens": 1000000,
                  "estimatedCostUsd": 2.0
                }
              ]
            },
            {
              "date": "2026-12-02",
              "requests": 1,
              "totalTokens": 1000000,
              "models": [
                {
                  "provider": "zai",
                  "model": "glm-5.4",
                  "requests": 1,
                  "inputTokens": 1000000,
                  "outputTokens": 0,
                  "totalTokens": 1000000
                }
              ]
            }
          ],
          "models": [
            {
              "provider": "zai",
              "model": "glm-5.4",
              "requests": 2,
              "inputTokens": 2000000,
              "outputTokens": 0,
              "totalTokens": 2000000
            }
          ],
          "providers": [
            { "provider": "zai", "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000 }
          ]
        }
        """
        let report1 = try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .sevenDays)
        #expect(report1.days[0].models[0].ocxNativeCostUsd == 2.0)
        #expect(report1.days[0].models[0].supplementedCostUsd == 0)
        #expect(report1.days[1].models[0].ocxNativeCostUsd == nil)
        #expect(abs(report1.days[1].models[0].supplementedCostUsd - 1.40) < 1e-9)
        #expect(report1.models[0].ocxNativeCostUsd == nil)
        #expect(abs(report1.models[0].supplementedCostUsd - 1.40) < 1e-9)
        #expect(abs((report1.summary.estimatedCostUsd ?? 0) - 1.40) < 1e-9)

        let report2 = OcxUsageMapper.applyingPricing(to: report1)
        #expect(report2 == report1)

        let allReport = try OcxUsageMapper.map(jsonData: FixtureLoader.loadData("ocx-usage-all.json"), expectedRange: .all)
        let allReapplied = OcxUsageMapper.applyingPricing(to: allReport)
        #expect(allReapplied == allReport)
    }

    @Test("F8 · F6-review #2: Last-day supplementation keeps model attribution when sliced to 7d/30d")
    func f8_review2_lastDayAttributionPreservedOnFilter() throws {
        let utc = TimeZone(identifier: "UTC")!
        let json = """
        {
          "range": "all",
          "surface": "all",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 3000000, "outputTokens": 0, "totalTokens": 3000000, "estimatedCostUsd": 2.0 },
          "days": [
            {
              "date": "2026-12-01",
              "requests": 1,
              "totalTokens": 1000000,
              "models": [
                { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }
              ]
            },
            {
              "date": "2026-12-02",
              "requests": 1,
              "totalTokens": 1000000,
              "estimatedCostUsd": 2.0,
              "models": [
                { "provider": "deepseek", "model": "deepseek-v4-pro", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 2.0 }
              ]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000 },
            { "provider": "deepseek", "model": "deepseek-v4-pro", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 2.0 }
          ],
          "providers": [
            { "provider": "zai", "requests": 1, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000 },
            { "provider": "deepseek", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 2.0 }
          ]
        }
        """
        let report = try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .all, timeZone: utc)
        #expect(OcxUsageMapper.applyingPricing(to: report, timeZone: utc) == report)

        let dec8 = Date(timeIntervalSince1970: 1_796_731_200)
        let filtered = try #require(UsageMerger.merge(ocx: report, agy: nil, range: .sevenDays, now: dec8, timeZone: utc))
        #expect(filtered.days.map(\.date) == ["2026-12-02"])
        #expect(abs((filtered.summary.estimatedCostUsd ?? 0) - 3.40) < 1e-9)
        #expect(abs(filtered.summary.supplementedCostUsd - 1.40) < 1e-9)
        #expect(abs((filtered.summary.actualSpendUsd ?? 0) - 2.0) < 1e-9)

        let glm = try #require(filtered.models.first { $0.model == "glm-5.4" })
        #expect(glm.totalTokens == 0)
        #expect(abs(glm.supplementedCostUsd - 1.40) < 1e-9)
        #expect(abs((glm.estimatedCostUsd ?? 0) - 1.40) < 1e-9)

        let zai = try #require(filtered.providers.first { $0.provider == .zai })
        #expect(abs(zai.supplementedCostUsd - 1.40) < 1e-9)
        #expect(abs((zai.estimatedCostUsd ?? 0) - 1.40) < 1e-9)

        let modelSum = filtered.models.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
        let providerSum = filtered.providers.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
        let daySum = filtered.days.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
        #expect(abs((filtered.summary.estimatedCostUsd ?? 0) - modelSum) < 1e-9)
        #expect(abs((filtered.summary.estimatedCostUsd ?? 0) - providerSum) < 1e-9)
        #expect(abs((filtered.summary.estimatedCostUsd ?? 0) - daySum) < 1e-9)
    }

    @Test("F8 · F6-review #3 & #4 & #5 & #6: Inconsistent multi-layer inputs follow single rule without fallback or overwrite")
    func f8_review3To6_syntheticInconsistencies() throws {
        let json3 = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000, "estimatedCostUsd": 3.0 },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 1000000,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }]
            },
            {
              "date": "2026-12-02", "requests": 1, "totalTokens": 1000000,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000, "estimatedCostUsd": 3.0 }
          ],
          "providers": [
            { "provider": "zai", "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000, "estimatedCostUsd": 3.0 }
          ]
        }
        """
        let r3 = try OcxUsageMapper.map(jsonData: Data(json3.utf8), expectedRange: .sevenDays)
        #expect(abs((r3.days[0].estimatedCostUsd ?? 0) - 1.40) < 1e-9)
        #expect(abs((r3.days[1].estimatedCostUsd ?? 0) - 1.40) < 1e-9)
        #expect(abs((r3.models[0].ocxNativeCostUsd ?? 0) - 3.0) < 1e-9)
        #expect(abs(r3.models[0].supplementedCostUsd - 2.80) < 1e-9)
        #expect(abs((r3.models[0].estimatedCostUsd ?? 0) - 5.80) < 1e-9)
        #expect(abs((r3.summary.estimatedCostUsd ?? 0) - 5.80) < 1e-9)
        let r3Day1 = UsageMerger.rebuildOcxReport(from: r3, matchingDays: [r3.days[0]])
        #expect(abs((r3Day1.summary.estimatedCostUsd ?? 0) - 1.40) < 1e-9)
        #expect(abs((r3Day1.models[0].estimatedCostUsd ?? 0) - 1.40) < 1e-9)

        let json4 = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000 },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 1000000,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 2.0 }]
            },
            {
              "date": "2026-12-02", "requests": 1, "totalTokens": 1000000,
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000, "estimatedCostUsd": 0 }
          ],
          "providers": [
            { "provider": "zai", "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000 }
          ]
        }
        """
        let r4 = try OcxUsageMapper.map(jsonData: Data(json4.utf8), expectedRange: .sevenDays)
        #expect(r4.days[0].models[0].ocxNativeCostUsd == 2.0)
        #expect(r4.days[0].models[0].supplementedCostUsd == 0)
        #expect(r4.days[0].estimatedCostUsd == nil)
        #expect(abs((r4.days[1].models[0].supplementedCostUsd) - 1.40) < 1e-9)
        #expect(r4.models[0].ocxNativeCostUsd == 0)
        #expect(abs(r4.models[0].supplementedCostUsd - 1.40) < 1e-9)
        #expect(abs((r4.models[0].estimatedCostUsd ?? 0) - 1.40) < 1e-9)

        let jsonNonDeepSeekZero = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 0 },
          "days": [{ "date": "2026-12-01", "requests": 1, "totalTokens": 1000000, "estimatedCostUsd": 0,
            "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 0 }] }],
          "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 0 }],
          "providers": [{ "provider": "zai", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 0 }]
        }
        """
        let rZeroZai = try OcxUsageMapper.map(jsonData: Data(jsonNonDeepSeekZero.utf8), expectedRange: .sevenDays)
        #expect(rZeroZai.summary.supplementedCostUsd == 0)
        #expect(rZeroZai.summary.estimatedCostUsd == 0)
        #expect(rZeroZai.summary.actualSpendUsd == nil)

        let json5A = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 },
          "days": [{ "date": "2026-12-01", "requests": 1, "totalTokens": 1000000,
            "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }] }],
          "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }],
          "providers": [
            { "provider": "zai", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 },
            { "provider": "openai", "requests": 1, "totalTokens": 0, "estimatedCostUsd": 3.0 }
          ]
        }
        """
        let r5A = try OcxUsageMapper.map(jsonData: Data(json5A.utf8), expectedRange: .sevenDays)
        #expect(abs((r5A.providers.first { $0.provider == .openai }?.estimatedCostUsd ?? 0) - 3.0) < 1e-9)
        #expect(abs((r5A.summary.estimatedCostUsd ?? 0) - 1.40) < 1e-9)

        let json5B = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 1, "totalTokens": 1000000 },
          "days": [{ "date": "2026-12-01", "requests": 1, "totalTokens": 1000000, "estimatedCostUsd": 2.0, "models": [] }],
          "models": [],
          "providers": [{ "provider": "deepseek", "requests": 1, "totalTokens": 1000000, "estimatedCostUsd": 2.0 }]
        }
        """
        let r5B = try OcxUsageMapper.map(jsonData: Data(json5B.utf8), expectedRange: .sevenDays)
        #expect(r5B.summary.estimatedCostUsd == nil)
        #expect(r5B.summary.actualSpendUsd == nil)
        #expect(abs((r5B.days[0].estimatedCostUsd ?? 0) - 2.0) < 1e-9)
        #expect(abs((r5B.providers[0].actualSpendUsd ?? 0) - 2.0) < 1e-9)

        let json6a = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 2.0 },
          "days": [{ "date": "2026-12-01", "requests": 1, "totalTokens": 1000000,
            "models": [{ "provider": "deepseek", "model": "deepseek-v4-pro", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }] }],
          "models": [{ "provider": "deepseek", "model": "deepseek-v4-pro", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }],
          "providers": [{ "provider": "deepseek", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": 2.0 }]
        }
        """
        let r6a = try OcxUsageMapper.map(jsonData: Data(json6a.utf8), expectedRange: .sevenDays)
        #expect(abs((r6a.models[0].estimatedCostUsd ?? 0) - 0.66) < 1e-9)
        #expect(r6a.models[0].actualSpendUsd == nil)
        #expect(abs((r6a.providers[0].estimatedCostUsd ?? 0) - 2.66) < 1e-9)
        #expect(abs((r6a.providers[0].actualSpendUsd ?? 0) - 2.0) < 1e-9)
        #expect(abs((r6a.summary.estimatedCostUsd ?? 0) - 2.66) < 1e-9)
        #expect(r6a.summary.actualSpendUsd == nil)

        let json6b = json6a.replacingOccurrences(
            of: "\"providers\": [{ \"provider\": \"deepseek\", \"requests\": 1, \"inputTokens\": 1000000, \"outputTokens\": 0, \"totalTokens\": 1000000, \"estimatedCostUsd\": 2.0 }]",
            with: "\"providers\": [{ \"provider\": \"deepseek\", \"requests\": 1, \"inputTokens\": 1000000, \"outputTokens\": 0, \"totalTokens\": 1000000, \"estimatedCostUsd\": 0 }]"
        )
        let r6b = try OcxUsageMapper.map(jsonData: Data(json6b.utf8), expectedRange: .sevenDays)
        #expect(abs((r6b.providers[0].estimatedCostUsd ?? 0) - 0.66) < 1e-9)
        #expect(r6b.providers[0].actualSpendUsd == 0)
    }

    @Test("F8 · F6-review #7: Negative or non-finite cost affects only its own layer without extra supplementation")
    func f8_review7_negativeCostIsolation() throws {
        let json7a = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": -1.0 },
          "days": [{ "date": "2026-12-01", "requests": 1, "totalTokens": 1000000, "estimatedCostUsd": -1.0,
            "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }] }],
          "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }],
          "providers": [{ "provider": "zai", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": -1.0 }],
          "apps": [{ "client": "codex", "requests": 1, "totalTokens": 1000000, "shareRatio": 1.0, "estimatedCostUsd": -1.0 }],
          "accounts": [{ "accountLogLabel": "acct", "isAmbiguous": false, "requests": 1, "measuredAttempts": 1, "totalTokens": 1000000, "usageCoverageRatio": 1.0, "estimatedCostUsd": -1.0 }]
        }
        """
        let r7a = try OcxUsageMapper.map(jsonData: Data(json7a.utf8), expectedRange: .sevenDays)
        #expect(r7a.days[0].models[0].hasInvalidCost == false)
        #expect(abs(r7a.days[0].models[0].supplementedCostUsd - 1.40) < 1e-9)
        #expect(r7a.models[0].hasInvalidCost == false)
        #expect(abs((r7a.models[0].estimatedCostUsd ?? 0) - 1.40) < 1e-9)
        #expect(r7a.days[0].hasInvalidCost == true)
        #expect(r7a.days[0].ocxNativeCostUsd == nil)
        #expect(abs((r7a.days[0].estimatedCostUsd ?? 0) - 1.40) < 1e-9)
        #expect(r7a.days[0].unpricedTokens == 1_000_000)
        #expect(r7a.providers[0].hasInvalidCost == true)
        #expect(abs((r7a.providers[0].estimatedCostUsd ?? 0) - 1.40) < 1e-9)
        #expect(r7a.providers[0].unpricedTokens == 1_000_000)
        #expect(r7a.summary.hasInvalidCost == true)
        #expect(abs((r7a.summary.estimatedCostUsd ?? 0) - 1.40) < 1e-9)
        #expect(r7a.summary.unpricedTokens == 1_000_000)
        #expect(r7a.apps[0].hasInvalidCost == true)
        #expect(r7a.apps[0].estimatedCostUsd == nil)
        #expect(r7a.apps[0].unpricedTokens == 1_000_000)
        #expect(r7a.accounts[0].hasInvalidCost == true)
        #expect(r7a.accounts[0].estimatedCostUsd == nil)
        #expect(r7a.accounts[0].unpricedTokens == 1_000_000)

        let json7b = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 },
          "days": [{ "date": "2026-12-01", "requests": 1, "totalTokens": 1000000,
            "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000, "estimatedCostUsd": -1.0 }] }],
          "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }],
          "providers": [{ "provider": "zai", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }]
        }
        """
        let r7b = try OcxUsageMapper.map(jsonData: Data(json7b.utf8), expectedRange: .sevenDays)
        #expect(r7b.days[0].models[0].hasInvalidCost == true)
        #expect(r7b.days[0].models[0].supplementedCostUsd == 0)
        #expect(r7b.days[0].models[0].estimatedCostUsd == nil)
        #expect(r7b.days[0].models[0].unpricedTokens == 1_000_000)
        #expect(r7b.models[0].supplementedCostUsd == 0)
        #expect(r7b.models[0].estimatedCostUsd == nil)
        #expect(r7b.models[0].unpricedTokens == 1_000_000)
        #expect(r7b.summary.supplementedCostUsd == 0)
        #expect(r7b.summary.estimatedCostUsd == nil)
        #expect(r7b.summary.unpricedTokens == 1_000_000)
    }

    @Test("F8 · F6-review #8 & #9: Cross-price-change dates price per day ($9 total) and Int64.max weights never saturate/double")
    func f8_review8And9_crossDatePriceChangeAndExtremeTokens() throws {
        let json8 = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "totalTokens": 2000000 },
          "days": [
            {
              "date": "2026-11-30", "requests": 1, "totalTokens": 1000000,
              "models": [{ "provider": "openai", "model": "gpt-5.6-sol", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "cacheReadInputTokens": 0, "totalTokens": 1000000 }]
            },
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": 1000000,
              "models": [{ "provider": "openai", "model": "gpt-5.6-sol", "requests": 1, "inputTokens": 1000000, "outputTokens": 0, "cacheReadInputTokens": 0, "totalTokens": 1000000 }]
            }
          ],
          "models": [
            { "provider": "openai", "model": "gpt-5.6-sol", "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "cacheReadInputTokens": 0, "totalTokens": 2000000 }
          ],
          "providers": [
            { "provider": "openai", "requests": 2, "inputTokens": 2000000, "outputTokens": 0, "cacheReadInputTokens": 0, "totalTokens": 2000000 }
          ]
        }
        """
        let r8 = try OcxUsageMapper.map(jsonData: Data(json8.utf8), expectedRange: .sevenDays)
        #expect(abs(r8.days[0].supplementedCostUsd - 4.0) < 1e-9)
        #expect(abs(r8.days[1].supplementedCostUsd - 5.0) < 1e-9)
        #expect(abs(r8.models[0].supplementedCostUsd - 9.0) < 1e-9)
        #expect(abs(r8.summary.supplementedCostUsd - 9.0) < 1e-9)
        #expect(abs((r8.summary.estimatedCostUsd ?? 0) - 9.0) < 1e-9)

        let maxHalf = Int64.max / 2
        let json9 = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": \(Int64.max), "outputTokens": 0, "totalTokens": \(Int64.max) },
          "days": [
            {
              "date": "2026-12-01", "requests": 1, "totalTokens": \(maxHalf),
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": \(maxHalf), "outputTokens": 0, "totalTokens": \(maxHalf) }]
            },
            {
              "date": "2026-12-02", "requests": 1, "totalTokens": \(maxHalf),
              "models": [{ "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": \(maxHalf), "outputTokens": 0, "totalTokens": \(maxHalf) }]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 2, "inputTokens": \(Int64.max), "outputTokens": 0, "totalTokens": \(Int64.max) }
          ],
          "providers": [
            { "provider": "zai", "requests": 2, "inputTokens": \(Int64.max), "outputTokens": 0, "totalTokens": \(Int64.max) }
          ]
        }
        """
        let r9 = try OcxUsageMapper.map(jsonData: Data(json9.utf8), expectedRange: .sevenDays)
        let daySum = r9.days[0].supplementedCostUsd + r9.days[1].supplementedCostUsd
        #expect(abs(r9.models[0].supplementedCostUsd - daySum) / daySum < 1e-9)
        #expect(abs(r9.summary.supplementedCostUsd - daySum) / daySum < 1e-9)
    }

    @Test("F8: Range rebuild conserves estimatedCostUsd across summary, models, providers, and days within 1e-9")
    func f8_rangeRebuildConservationAcrossFilters() throws {
        let allReport = try OcxUsageMapper.map(
            jsonData: FixtureLoader.loadData("ocx-usage-all.json"),
            expectedRange: .all,
            timeZone: TimeZone(identifier: "Asia/Shanghai") ?? .current
        )
        let slices: [[UsageDayPoint]] = [
            Array(allReport.days.suffix(7)),
            Array(allReport.days.suffix(30)),
            Array(allReport.days.prefix(10)),
            allReport.days.filter { $0.date >= "2026-11-25" && $0.date <= "2026-12-03" }
        ]
        for slice in slices where !slice.isEmpty {
            let rebuilt = UsageMerger.rebuildOcxReport(from: allReport, matchingDays: slice)
            let summaryEst = rebuilt.summary.estimatedCostUsd ?? 0
            let modelsEst = rebuilt.models.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
            let providersEst = rebuilt.providers.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
            let daysEst = rebuilt.days.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
            #expect(abs(summaryEst - modelsEst) < 1e-9)
            #expect(abs(summaryEst - providersEst) < 1e-9)
            #expect(abs(summaryEst - daysEst) < 1e-9)
        }
    }

    @Test("F12: Complete model display names format known families cleanly and leave unknown raw IDs intact")
    func f12AllModelDisplayNamesAndFallback() {
        let cases: [(String, String)] = [
            ("deepseek-v4-flash", "DeepSeek V4 Flash"),
            ("deepseek-v4-pro", "DeepSeek V4 Pro"),
            ("deepseek-v4-flash-free", "DeepSeek V4 Flash Free"),
            ("glm-5.2", "GLM-5.2"),
            ("glm-5.3", "GLM-5.3"),
            ("glm-5.4", "GLM-5.4"),
            ("qwen3.8-max", "Qwen3.8 Max"),
            ("gpt-5.3-codex", "GPT-5.3 Codex"),
            ("gpt-5.5", "GPT-5.5"),
            ("gpt-5.2", "GPT-5.2"),
            ("gpt-image-2", "GPT Image 2"),
            ("gpt-live", "GPT Live"),
            ("gpt-reserve", "GPT Reserve"),
            ("codex-auto-review", "Codex Auto Review"),
            ("auto-intelligence", "Auto Intelligence"),
            ("grok-4.5", "Grok 4.5"),
            ("grok-4.7", "Grok 4.7"),
            ("grok-composer-2.5-fast", "Grok Composer 2.5 Fast"),
            ("kimi-k3", "Kimi K3"),
            ("ox-alpha-free", "OX Alpha Free"),
            ("o3-pro", "O3 Pro"),
            (ModelCanonicalizer.unclassifiedID, "未归类"),
            ("custom-alpha-9", "custom-alpha-9")
        ]
        for (raw, expected) in cases {
            #expect(ModelCanonicalizer.displayName(forCanonicalID: raw, locale: Locale(identifier: "zh-Hans")) == expected)
        }
    }

    @Test("F14 #3: DeepSeek actualSpend reconciles range vs matching day sum per key, preserves explicit 0.0 on dedup, and caps by total")
    func f14DeepseekActualSpendPerKeyReconciliation() throws {
        let missingRangeJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 200, "outputTokens": 100, "totalTokens": 300, "estimatedCostUsd": 2.0 },
          "models": [
            { "provider": "deepseek", "model": "deepseek-v4-pro", "requests": 1, "inputTokens": 100, "outputTokens": 50, "totalTokens": 150 },
            { "provider": "deepseek", "model": "deepseek-v4-flash", "requests": 1, "inputTokens": 100, "outputTokens": 50, "totalTokens": 150, "estimatedCostUsd": 0.0 },
            { "provider": "deepseek", "model": "deepseek-v4-flash", "requests": 1, "inputTokens": 100, "outputTokens": 50, "totalTokens": 150, "estimatedCostUsd": 5.0 }
          ],
          "providers": [
            { "provider": "deepseek", "requests": 2, "totalTokens": 300 }
          ],
          "days": [
            {
              "date": "2026-12-05", "requests": 1, "totalTokens": 150, "estimatedCostUsd": 2.0,
              "models": [
                { "provider": "deepseek", "model": "deepseek-v4-pro", "requests": 1, "inputTokens": 100, "outputTokens": 50, "totalTokens": 150, "estimatedCostUsd": 2.0 }
              ]
            },
            {
              "date": "2026-12-06", "requests": 1, "totalTokens": 150, "estimatedCostUsd": 1.5,
              "models": [
                { "provider": "deepseek", "model": "deepseek-v4-flash", "requests": 1, "inputTokens": 100, "outputTokens": 50, "totalTokens": 150, "estimatedCostUsd": 1.5 }
              ]
            }
          ]
        }
        """
        let r = try OcxUsageMapper.map(jsonData: Data(missingRangeJSON.utf8), expectedRange: .sevenDays)
        #expect(abs((r.summary.actualSpendUsd ?? -1) - 2.0) < 1e-9)
        let firstFlash = try #require(r.models.first { $0.model == "deepseek-v4-flash" })
        #expect(firstFlash.actualSpendUsd == 0.0)
        let pro = try #require(r.models.first { $0.model == "deepseek-v4-pro" })
        #expect(pro.estimatedCostUsd == nil)
        #expect(pro.actualSpendUsd == nil)

        let cappedJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "inputTokens": 200000, "outputTokens": 0, "totalTokens": 200000, "estimatedCostUsd": 0.5 },
          "models": [
            { "provider": "deepseek", "model": "deepseek-v4-pro", "requests": 2, "inputTokens": 200000, "outputTokens": 0, "totalTokens": 200000 }
          ],
          "providers": [
            { "provider": "deepseek", "requests": 2, "totalTokens": 200000 }
          ],
          "days": [
            {
              "date": "2026-12-05", "requests": 1, "totalTokens": 100000, "estimatedCostUsd": 5.0,
              "models": [
                { "provider": "deepseek", "model": "deepseek-v4-pro", "requests": 1, "inputTokens": 100000, "outputTokens": 0, "totalTokens": 100000, "estimatedCostUsd": 5.0 }
              ]
            },
            {
              "date": "2026-12-06", "requests": 1, "totalTokens": 100000, "estimatedCostUsd": 0.1,
              "models": [
                { "provider": "deepseek", "model": "deepseek-v4-pro", "requests": 1, "inputTokens": 100000, "outputTokens": 0, "totalTokens": 100000 }
              ]
            }
          ]
        }
        """
        let capped = try OcxUsageMapper.map(jsonData: Data(cappedJSON.utf8), expectedRange: .sevenDays)
        let proSupp = capped.days[1].models[0].supplementedCostUsd
        #expect(proSupp > 0 && proSupp < 5.0)
        #expect(abs((capped.models[0].actualSpendUsd ?? -1) - proSupp) < 1e-9)
        #expect(abs((capped.providers[0].actualSpendUsd ?? -1) - proSupp) < 1e-9)
    }

    @Test("F14 #4: Filtered rebuild preserves explicit $0 across days, models, providers, and summary with 4-layer alignment")
    func f14FilteredRebuildPreservesExplicitZero() {
        let now = Date(timeIntervalSince1970: 1_796_522_400)
        let zeroDayWithTokens = UsageDayPoint(
            date: "2026-12-05",
            requests: 2,
            measuredRequests: 2,
            reportedRequests: 2,
            totalTokens: 250,
            estimatedCostUsd: 0.0,
            ocxNativeCostUsd: 0.0,
            supplementedCostUsd: 0.0,
            models: [
                UsageModelRow(
                    provider: .openai,
                    model: "custom-zero",
                    requests: 2,
                    measuredRequests: 2,
                    inputTokens: 200,
                    outputTokens: 50,
                    cacheReadInputTokens: 0,
                    cacheCreationInputTokens: 0,
                    totalTokens: 250,
                    estimatedCostUsd: nil,
                    ocxNativeCostUsd: nil,
                    supplementedCostUsd: 0
                )
            ]
        )
        let zeroDayEmptyModels = UsageDayPoint(
            date: "2026-12-06",
            requests: 0,
            measuredRequests: 0,
            reportedRequests: 0,
            totalTokens: 0,
            estimatedCostUsd: 0.0,
            ocxNativeCostUsd: 0.0,
            supplementedCostUsd: 0.0,
            models: []
        )
        let paidDay = UsageDayPoint(
            date: "2026-11-15",
            requests: 1,
            measuredRequests: 1,
            reportedRequests: 1,
            totalTokens: 100,
            estimatedCostUsd: 3.0,
            ocxNativeCostUsd: 3.0,
            supplementedCostUsd: 0.0,
            models: [
                UsageModelRow(
                    provider: .openai,
                    model: "gpt-6-astra",
                    requests: 1,
                    measuredRequests: 1,
                    inputTokens: 100,
                    outputTokens: 0,
                    cacheReadInputTokens: 0,
                    cacheCreationInputTokens: 0,
                    totalTokens: 100,
                    estimatedCostUsd: 3.0,
                    ocxNativeCostUsd: 3.0,
                    supplementedCostUsd: 0
                )
            ]
        )

        let fullReport = UsageReport(
            range: .all,
            surface: .all,
            generatedAt: now,
            generatedLocalDay: "2026-12-06",
            generatedTimeZoneIdentifier: "GMT",
            summary: UsageSummary(
                requests: 3, measuredRequests: 3, unreportedRequests: 0,
                inputTokens: 300, outputTokens: 50, cachedInputTokens: 0, cacheCreationInputTokens: 0,
                reasoningOutputTokens: 0, totalTokens: 350, coverageRatio: 1.0,
                estimatedCostUsd: 3.0, ocxNativeCostUsd: 3.0, supplementedCostUsd: 0
            ),
            truncation: UsageTruncationFlags(),
            days: [paidDay, zeroDayWithTokens, zeroDayEmptyModels],
            models: [], providers: [], apps: [], accounts: []
        )

        let filtered = UsageMerger.rebuildOcxReport(from: fullReport, matchingDays: [zeroDayWithTokens, zeroDayEmptyModels])
        #expect(filtered.summary.estimatedCostUsd == 0.0)
        #expect(filtered.days.allSatisfy { $0.estimatedCostUsd == 0.0 })
        #expect(filtered.models.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) } == 0.0)
        #expect(filtered.providers.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) } == 0.0)
        #expect(filtered.models.contains { $0.estimatedCostUsd == 0.0 })
        #expect(filtered.providers.contains { $0.estimatedCostUsd == 0.0 })
    }
}
