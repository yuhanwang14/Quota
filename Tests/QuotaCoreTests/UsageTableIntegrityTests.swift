import Foundation
import Testing
@testable import QuotaCore

@Suite("Usage table integrity")
struct UsageTableIntegrityTests {
    private func usage(_ fields: String) throws -> UsageReport {
        let json = """
        {"range":"all","generatedAt":"2026-12-05T12:00:00Z",\(fields)}
        """
        return try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .all, timeZone: .gmt)
    }

    private func overview(_ usage: UsageReport) -> OverviewReport {
        OverviewReport.build(ocx: usage, agy: nil, range: .all, now: usage.generatedAt, timeZone: .gmt)
    }

    @Test("Missing counters stay unavailable after pricing, sanitization and cache decoding")
    func missingCounters() throws {
        let mapped = try usage("""
        "summary":{"requests":2,"totalTokens":9},
        "models":[
            {"provider":"openai","model":"alpha","requests":1,"inputTokens":9,"totalTokens":9},
            {"provider":"openai","model":"beta","requests":1,"totalTokens":0}
        ],
        "providers":[{"provider":"openai","requests":2,"outputTokens":9,"totalTokens":9}],
        "accounts":[{"accountLogLabel":"account","requests":2,"inputTokens":9,"totalTokens":9}],
        "apps":[{"client":"client","requests":2,"totalTokens":0}]
        """)
        let data = try JSONEncoder().encode(mapped.sanitized())
        let cached = try JSONDecoder().decode(UsageReport.self, from: data)
        let report = overview(OcxUsageMapper.applyingPricing(to: cached, timeZone: .gmt))
        let rows = report.models + report.providers + report.accounts + report.apps
        #expect(rows.count == 5)
        for row in rows {
            #expect(row.tokenSplit == nil)
            #expect(!row.tableFields.contains(.metered))
            #expect(row.tableFields.contains(.tokens))
            #expect(row.tableFields.contains(.requests))
        }
        let source = try #require(report.models.first?.sources.first)
        #expect(source.tokenSplit == nil)
        #expect(!source.tableFields.contains(.metered))
    }

    @Test("Reported zeros survive nonzero totals and missing cache counters stay distinct")
    func reportedZeros() throws {
        let counters = """
        "requests":1,"inputTokens":0,"outputTokens":9,"totalTokens":9,"cachedInputTokens":0
        """
        let mapped = try usage("""
        "summary":{"requests":1,"totalTokens":9},
        "models":[{"provider":"openai","model":"alpha","measuredRequests":0,\(counters)}],
        "providers":[{"provider":"openai","measuredRequests":0,\(counters)}],
        "accounts":[{"accountLogLabel":"account","measuredAttempts":0,\(counters)}],
        "apps":[{"client":"client","requests":1,"measuredRequests":0,"totalTokens":9}]
        """)
        let data = try JSONEncoder().encode(mapped)
        let report = overview(try JSONDecoder().decode(UsageReport.self, from: data))
        let rows = report.models + report.providers + report.accounts
        #expect(rows.count == 3)
        for row in rows {
            #expect(row.tokenSplit?.input == 0)
            #expect(row.tokenSplit?.output == 9)
            #expect(row.tableFields.contains(.cacheRead))
            #expect(!row.tableFields.contains(.cacheWrite))
        }
        for row in rows + report.apps {
            #expect(row.measuredRequests == 0)
            #expect(row.tableFields.contains(.metered))
        }
    }

    @Test("Separate cache counters match Overview and inclusive input is counted once")
    func normalizedInput() throws {
        for input in [20, 100] {
            let counters = """
            "requests":1,"inputTokens":\(input),"outputTokens":10,"totalTokens":110,
            "cacheReadInputTokens":60,"cacheCreationInputTokens":20
            """
            let report = overview(try usage("""
            "summary":{\(counters)},
            "models":[{"provider":"openai","model":"alpha",\(counters)}],
            "providers":[{"provider":"openai",\(counters)}],
            "accounts":[{"accountLogLabel":"account",\(counters)}]
            """))
            #expect(report.summary.inputTokens == 100)
            let rows = report.models + report.providers + report.accounts
            #expect(rows.count == 3)
            for row in rows {
                #expect(row.tokenSplit?.input == report.summary.inputTokens)
                #expect(row.tokenSplit?.output == 10)
            }
            #expect(report.models.first?.sources.first?.tokenSplit?.input == 100)
            #expect(report.accounts.first?.cacheHitRate == 0.6)
        }
        let cacheOnly = UsageTokenSplit(input: 0, output: 0, total: 50, cacheRead: 40, cacheWrite: 10)
        #expect(cacheOnly?.input == 50)
        let excluded = UsageTokenSplit(input: 10, output: 2, total: 42, cacheRead: 30, cacheWrite: 8, excludedCacheWrite: 8)
        #expect(excluded?.input == 40)
    }

    @Test("Total reads include all sources while the hit rate uses observed pairs only")
    func observedReads() throws {
        let first = """
        "provider":"openai","requests":1,"inputTokens":160,"outputTokens":10,"totalTokens":1010,
        "cacheReadInputTokens":800,"cacheCreationInputTokens":40,"cacheObservedInputTokens":1000
        """
        let second = """
        "provider":"openai","requests":1,"inputTokens":300,"outputTokens":30,"totalTokens":330,
        "cachedInputTokens":200,"cacheCreationInputTokens":10
        """
        let report = overview(try usage("""
        "summary":{"requests":2,"totalTokens":1340},
        "models":[{"model":"alpha",\(first)},{"model":"alpha",\(second)}],
        "providers":[{\(first)},{\(second)}]
        """))
        let model = try #require(report.models.first)
        let provider = try #require(report.providers.first)
        for row in [model, provider] {
            #expect(row.tokenSplit?.input == 1300)
            #expect(row.tokenSplit?.output == 40)
            #expect(row.totalCacheReadTokens == 1000)
            #expect(row.cacheWriteTokens == 50)
            #expect(row.cacheReadTokens == 800)
            #expect(row.cacheObservedInputTokens == 1000)
            #expect(row.cacheHitRate == 0.8)
        }
        let source = try #require(model.sources.first)
        #expect(source.totalCacheReadTokens == 1000)
        #expect(source.cacheHitRate == 0.8)
        let data = try JSONEncoder().encode(model)
        let cached = try JSONDecoder().decode(OverviewBreakdownRow.self, from: data)
        #expect(cached == model)
    }

    @Test("Missing reads cannot produce a zero hit rate and explicit zero reads can")
    func missingAndZeroReads() throws {
        let report = overview(try usage("""
        "summary":{"requests":2,"totalTokens":20},
        "models":[
            {"provider":"openai","model":"alpha","requests":1,"totalTokens":10,"cacheObservedInputTokens":10},
            {"provider":"openai","model":"beta","requests":1,"totalTokens":10,
             "cacheObservedInputTokens":10,"cacheReadInputTokens":0}
        ]
        """))
        let absent = try #require(report.models.first { $0.key == "alpha" })
        let zero = try #require(report.models.first { $0.key == "beta" })
        #expect(absent.cacheHitRate == nil)
        #expect(absent.sources.first?.cacheHitRate == nil)
        #expect(zero.cacheHitRate == 0)
        #expect(zero.sources.first?.cacheHitRate == 0)
    }

    @Test("Rebuilding a range preserves missing counters and normalizes each day once")
    func rebuiltRows() throws {
        let mapped = try usage("""
        "summary":{"requests":2,"totalTokens":60},
        "days":[
            {"date":"2026-12-04","requests":1,"measuredRequests":1,"totalTokens":50,"models":[
                {"provider":"openai","model":"alpha","requests":1,"measuredRequests":1,
                 "inputTokens":20,"outputTokens":10,"cacheReadInputTokens":20,"totalTokens":50}
            ]},
            {"date":"2026-12-05","requests":1,"totalTokens":10,"models":[
                {"provider":"openai","model":"alpha","requests":1,"outputTokens":10,"totalTokens":10}
            ]}
        ]
        """)
        let first = try #require(mapped.days.first)
        let one = overview(UsageMerger.rebuildOcxReport(from: mapped, matchingDays: [first]))
        #expect(one.models.first?.tokenSplit?.input == 40)
        #expect(one.providers.first?.tokenSplit?.input == 40)
        let both = overview(UsageMerger.rebuildOcxReport(from: mapped, matchingDays: mapped.days))
        let rows = both.models + both.providers
        #expect(rows.count == 2)
        for row in rows {
            #expect(row.totalTokens == 60)
            #expect(row.tokenSplit == nil)
            #expect(!row.tableFields.contains(.metered))
        }
    }

    @Test("Resolving or clearing a route preserves the original row's missing counters")
    func resolvedRoutes() throws {
        let counters = """
        "provider":"opencode-go","model":"fast-route","requests":1,"inputTokens":20,"totalTokens":20
        """
        let mapped = try usage("""
        "summary":{"requests":1,"totalTokens":20},
        "models":[{\(counters),"resolvedModel":"kimi-k3","measuredRequests":1}],
        "days":[{"date":"2026-12-05","requests":1,"totalTokens":20,"models":[{\(counters)}]}]
        """)
        let rebuilt = UsageMerger.rebuildOcxReport(from: mapped, matchingDays: mapped.days)
        let resolved = try #require(overview(rebuilt).models.first)
        #expect(resolved.key == "kimi-k3")
        #expect(resolved.tokenSplit == nil)
        #expect(!resolved.tableFields.contains(.metered))

        let conflict = try usage("""
        "summary":{"requests":1,"totalTokens":20},
        "models":[{\(counters),"resolvedModel":"kimi-k3","estimatedCostUsd":0.25}],
        "days":[{"date":"2026-12-05","requests":1,"totalTokens":20,
                 "models":[{\(counters),"resolvedModel":"glm-5.3"}]}]
        """)
        let cleared = try #require(overview(conflict).models.first)
        #expect(cleared.key == "fast-route")
        #expect(cleared.tokenSplit == nil)
        #expect(!cleared.tableFields.contains(.metered))
    }

    @Test("A missing component prevents a complete merged split and metered count")
    func partialSources() throws {
        let report = overview(try usage("""
        "summary":{"requests":2,"totalTokens":100},
        "models":[
            {"provider":"openai","model":"alpha","requests":1,"measuredRequests":1,
             "inputTokens":60,"outputTokens":10,"totalTokens":70,"cacheReadInputTokens":30,"cacheObservedInputTokens":60},
            {"provider":"cursor","model":"alpha","requests":1,"outputTokens":30,"totalTokens":30,
             "cacheReadInputTokens":20}
        ]
        """))
        let model = try #require(report.models.first)
        #expect(model.sources.count == 2)
        #expect(model.tokenSplit == nil)
        #expect(!model.tableFields.contains(.metered))
        #expect(model.totalCacheReadTokens == 50)
        #expect(model.cacheHitRate == 0.5)
        let complete = try #require(model.sources.first { $0.providerKey == "openai" })
        #expect(complete.tableFields.contains(.metered))
        #expect(complete.tokenSplit?.input == 60)
        let partial = try #require(model.sources.first { $0.providerKey == "cursor" })
        #expect(!partial.tableFields.contains(.metered))
        #expect(partial.tokenSplit == nil)
    }

    @Test("Known free rows have a zero sort value without manufacturing a dollar estimate")
    func freePrice() throws {
        let report = overview(try usage("""
        "summary":{"requests":2,"totalTokens":20},
        "models":[{"provider":"opencode-free","model":"deepseek-v4-flash-free",
                   "requests":2,"unpricedRequests":2,"totalTokens":20}],
        "providers":[{"provider":"opencode-free","requests":2,"unpricedRequests":2,"totalTokens":20}]
        """))
        let model = try #require(report.models.first)
        let provider = try #require(report.providers.first)
        for row in [model, provider] {
            #expect(row.estimatedCostUsd == nil)
            #expect(row.excludedRequests == 2)
            let price = UsageTablePrice(dollars: row.estimatedCostUsd, isFree: row.isFree)
            #expect(price == .free)
            #expect(price.sortValue == 0)
        }
        let source = try #require(model.sources.first)
        #expect(UsageTablePrice(dollars: source.estimatedCostUsd, isFree: source.isFree) == .free)
        #expect(UsageTablePrice(dollars: nil, isFree: false).sortValue == nil)
        #expect(UsageTablePrice(dollars: 0, isFree: true) == .amount(0))
        #expect(UsageTablePrice(dollars: 0.25, isFree: true) == .amount(0.25))
    }

    @Test("Token-only client usage has no request or metered count")
    func tokenOnlyClient() throws {
        var history = ClientUsageHistory(timeZone: .gmt)
        let key = ClientUsageKey(date: "2026-12-05", model: "alpha", origin: nil)
        history.ledgers[.vscode] = ClientLedger(records: [key: ClientCounts(input: 9, output: 1)])
        let report = OverviewReport.build(ocx: nil, agy: nil, range: .all, timeZone: .gmt, clientHistory: history)
        let rows = report.models + report.providers + report.apps
        #expect(rows.count == 3)
        for row in rows {
            #expect(row.tableFields.requestEvidence(for: row.requests) == .unavailable)
            #expect(!row.tableFields.contains(.metered))
        }
        let source = try #require(report.models.first?.sources.first)
        #expect(!source.tableFields.contains(.cacheRead))
        #expect(!source.tableFields.contains(.cacheWrite))
    }

    @Test("Legacy caches retain known counters without treating default zeros as evidence")
    func legacyCache() throws {
        let mapped = try usage("""
        "summary":{"requests":1,"totalTokens":20},
        "models":[{"provider":"openai","model":"alpha","requests":1,"inputTokens":20,"totalTokens":20}],
        "providers":[{"provider":"openai","requests":1,"measuredRequests":1,"inputTokens":18,"outputTokens":2,"totalTokens":20}],
        "apps":[{"client":"client","requests":1,"totalTokens":20}],
        "accounts":[{"accountLogLabel":"account","requests":1,"inputTokens":18,"totalTokens":20}]
        """)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(mapped)) as? [String: Any])
        for key in ["models", "providers", "accounts", "apps"] {
            var rows = try #require(object[key] as? [[String: Any]])
            rows[0].removeValue(forKey: "tableFields")
            object[key] = rows
        }
        let data = try JSONSerialization.data(withJSONObject: object)
        let report = overview(try JSONDecoder().decode(UsageReport.self, from: data))
        let model = try #require(report.models.first)
        #expect(model.tokenSplit == nil)
        #expect(!model.tableFields.contains(.metered))
        #expect(report.providers.first?.tokenSplit?.input == 18)
        #expect(report.providers.first?.tableFields.contains(.metered) == true)
        #expect(report.accounts.first?.tokenSplit == nil)
        #expect(report.apps.first?.tableFields.contains(.metered) == false)
    }
}
