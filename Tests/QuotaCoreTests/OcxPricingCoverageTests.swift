import Foundation
import Testing
@testable import QuotaCore

@Suite("OpenCodex daily pricing coverage")
struct OcxPricingCoverageTests {
    private let million = #""requests":1,"measuredRequests":1,"inputTokens":1000000,"outputTokens":0,"totalTokens":1000000"#

    private func map(_ fields: String) throws -> UsageReport {
        let json = """
        {"generatedAt":"2026-12-19T12:00:00Z",\(fields)}
        """
        let report = try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .all, timeZone: .gmt)
        #expect(OcxUsageMapper.applyingPricing(to: report, timeZone: .gmt) == report)
        return report
    }

    @Test func equivalentSpellingsUseDailyCoverageExactlyOnce() throws {
        for (range, daily) in [
            ("gpt-6.2-sol", "gpt-6.2-sol"),
            ("main/gpt-6.2-sol", "gpt-6.2-sol"),
            ("gpt-6.2-sol", "p000001/GPT-6.2-SOL-high-20261218"),
            ("pabcdef/gpt-6.2-sol", "gpt-6.2-sol"),
            ("p000001/gpt-6.2-sol-medium", "p000001/gpt-6.2-sol")
        ] {
            let report = try map("""
            "summary":{\(million)},
            "providers":[{"provider":"openai",\(million)}],
            "models":[{"provider":"openai","model":"\(range)",\(million)}],
            "days":[{"date":"2026-12-18",\(million),"models":[{"provider":"openai","model":"\(daily)",\(million)}]}]
            """)
            #expect(report.summary.estimatedCostUsd == 2)
            #expect(report.summary.unpricedTokens == 0)
            #expect(report.providers.first?.supplementedCostUsd == 2)
            #expect(report.models.map(\.model) == [range])
            #expect(report.models.first?.supplementedCostUsd == 2)
            #expect(report.days.first?.models.map(\.model) == [daily])
            #expect(report.days.first?.supplementedCostUsd == 2)
        }
    }

    @Test func anUnassignedDayCannotBeChargedToMultiplePools() throws {
        let report = try map("""
        "summary":{"requests":2,"totalTokens":2000000},
        "models":[
          {"provider":"openai","model":"pabcdef/gpt-6.2-sol",\(million)},
          {"provider":"openai","model":"p000001/gpt-6.2-sol",\(million)}
        ],
        "days":[{"date":"2026-12-18","requests":2,"totalTokens":2000000,"models":[
          {"provider":"openai","model":"gpt-6.2-sol","requests":2,"inputTokens":2000000,"outputTokens":0,"totalTokens":2000000}
        ]}]
        """)
        #expect(report.summary.estimatedCostUsd == 4)
        #expect(report.summary.unpricedTokens == 0)
        #expect(report.days.first?.models.count == 1)
        #expect(report.models.allSatisfy { $0.supplementedCostUsd == 0 })
    }

    @Test func onlyUncoveredTokensUseTheLastDayPrice() throws {
        let report = try map("""
        "summary":{"requests":3,"totalTokens":3000000},
        "models":[{"provider":"openai","model":"main/gpt-5.6-sol","requests":3,"inputTokens":3000000,"outputTokens":0,"totalTokens":3000000}],
        "days":[
          {"date":"2026-12-01",\(million),"models":[{"provider":"openai","model":"gpt-5.6-sol-high",\(million)}]},
          {"date":"2026-11-30",\(million),"models":[{"provider":"openai","model":"gpt-5.6-sol",\(million)}]}
        ]
        """)
        #expect(report.days.map(\.supplementedCostUsd) == [10, 4])
        #expect(report.days.map { $0.models.count } == [1, 1])
        #expect(report.models.first?.supplementedCostUsd == 14)
        #expect(report.summary.supplementedCostUsd == 14)
        #expect(report.summary.unpricedTokens == 0)
    }

    @Test func exactPaidRoutesKeepTheirOwnNativeAndSupplementalAmounts() throws {
        let report = try map("""
        "summary":{"requests":3,"totalTokens":3000000,"estimatedCostUsd":7},
        "models":[
          {"provider":"openai","model":"main/gpt-6.2-sol",\(million),"estimatedCostUsd":7},
          {"provider":"openai","model":"p000001/gpt-6.2-sol",\(million)},
          {"provider":"openai","model":"p000002/gpt-6.2-sol","inputTokens":0,"outputTokens":1000000,"totalTokens":1000000}
        ],
        "days":[{"date":"2026-12-18","requests":2,"totalTokens":2000000,"estimatedCostUsd":7,"models":[
          {"provider":"openai","model":"p000001/gpt-6.2-sol-high",\(million)},
          {"provider":"openai","model":"main/gpt-6.2-sol",\(million),"estimatedCostUsd":7}
        ]}]
        """)
        #expect(report.models.map(\.supplementedCostUsd) == [0, 2, 10])
        #expect(report.models.map(\.ocxNativeCostUsd) == [7, nil, nil])
        #expect(report.days.first?.models.map(\.model) == ["p000001/gpt-6.2-sol-high", "main/gpt-6.2-sol", "p000002/gpt-6.2-sol"])
        #expect(report.summary.ocxNativeCostUsd == 7)
        #expect(report.summary.estimatedCostUsd == 19)
    }

    @Test func differentProvidersAndExplicitRoutesCannotCoverOneAnother() throws {
        for (provider, model) in [
            ("other", "gpt-6.2-sol"),
            ("openai", "p000001/gpt-6.2-sol"),
            ("openai", "other/gpt-6.2-sol")
        ] {
            let report = try map("""
            "summary":{"requests":2,"totalTokens":2000000},
            "models":[{"provider":"openai","model":"main/gpt-6.2-sol",\(million)}],
            "days":[{"date":"2026-12-18",\(million),"models":[{"provider":"\(provider)","model":"\(model)",\(million)}]}]
            """)
            #expect(report.models.first?.supplementedCostUsd == 2)
            #expect(report.days.first?.models.count == 2)
            #expect(report.summary.supplementedCostUsd == 4)
        }
    }

    @Test func freeAndResolvedNamesCannotConsumePaidCoverage() throws {
        let report = try map("""
        "summary":{"requests":4,"totalTokens":4000000},
        "models":[{"provider":"openai","model":"main/gpt-6.2-sol",\(million)}],
        "days":[{"date":"2026-12-18","requests":3,"totalTokens":3000000,"models":[
          {"provider":"opencode-free","model":"gpt-6.2-sol",\(million)},
          {"provider":"openai","model":"gpt-6.2-sol-free-high","resolvedModel":"gpt-6.2-sol",\(million)},
          {"provider":"openai","model":"fast-route","resolvedModel":"gpt-6.2-sol",\(million)}
        ]}]
        """)
        #expect(report.models.map(\.supplementedCostUsd) == [2])
        #expect(report.days.first?.models.map(\.supplementedCostUsd) == [0, 0, 0, 2])
        #expect(report.days.first?.models.map(\.unpricedTokens) == [0, 0, 1_000_000, 0])
        #expect(report.summary.supplementedCostUsd == 2)
        #expect(report.summary.unpricedTokens == 1_000_000)
    }

    @Test func aPaidDayCannotSupplyAPriceToFreeOrUnpricedRoutes() throws {
        let report = try map("""
        "summary":{"requests":4,"totalTokens":4000000},
        "models":[
          {"provider":"opencode-free","model":"main/gpt-6.2-sol",\(million)},
          {"provider":"openai","model":"gpt-6.2-sol-free","resolvedModel":"gpt-6.2-sol",\(million)},
          {"provider":"openai","model":"fast-route","resolvedModel":"gpt-6.2-sol",\(million)}
        ],
        "days":[{"date":"2026-12-18",\(million),"models":[{"provider":"openai","model":"gpt-6.2-sol",\(million)}]}]
        """)
        #expect(report.models.map(\.supplementedCostUsd) == [0, 0, 0])
        #expect(report.models.map(\.unpricedTokens) == [0, 0, 1_000_000])
        #expect(report.summary.supplementedCostUsd == 2)
        #expect(report.summary.unpricedTokens == 1_000_000)
    }

    @Test func invalidAndIndeterminateDailyEvidenceDoesNotTriggerASecondEstimate() throws {
        for fields in [
            "\(million),\"estimatedCostUsd\":-1",
            #""requests":1,"totalTokens":1000000"#,
            #""requests":1,"inputTokens":20,"outputTokens":10,"cacheReadInputTokens":80"#
        ] {
            let report = try map("""
            "summary":{\(million)},
            "providers":[{"provider":"openai",\(million)}],
            "models":[{"provider":"openai","model":"main/gpt-6.2-sol",\(million)}],
            "days":[{"date":"2026-12-18",\(million),"models":[{"provider":"openai","model":"gpt-6.2-sol",\(fields)}]}]
            """)
            #expect(report.summary.supplementedCostUsd == 0)
            #expect(report.summary.unpricedTokens == 1_000_000)
            #expect(report.providers.first?.unpricedTokens == 1_000_000)
            #expect(report.models.first?.unpricedTokens == 1_000_000)
        }
    }

    @Test func explicitZeroAndDeepSeekActualsSurviveEquivalentNames() throws {
        let report = try map("""
        "summary":{"requests":2,"totalTokens":2000000,"estimatedCostUsd":8},
        "models":[
          {"provider":"deepseek","model":"main/deepseek-v4-pro",\(million),"estimatedCostUsd":1.5},
          {"provider":"openai","model":"main/gpt-6.2-sol",\(million)}
        ],
        "days":[{"date":"2026-12-18","requests":2,"totalTokens":2000000,"estimatedCostUsd":1.5,"models":[
          {"provider":"deepseek","model":"deepseek-v4-pro",\(million),"estimatedCostUsd":1.5},
          {"provider":"openai","model":"gpt-6.2-sol",\(million),"estimatedCostUsd":0}
        ]}]
        """)
        #expect(report.days.first?.models.map(\.ocxNativeCostUsd) == [1.5, 0])
        #expect(report.models.map(\.ocxNativeCostUsd) == [1.5, nil])
        #expect(report.summary.actualSpendUsd == 1.5)
        #expect(report.summary.ocxNativeCostUsd == 8)
        #expect(report.summary.estimatedCostUsd == 8)
        #expect(report.summary.supplementedCostUsd == 0)
    }
}
