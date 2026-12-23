import Foundation
import Testing
@testable import QuotaShared

@Suite("Companion model ranking")
struct CompanionModelRankingTests {
    private func row(_ name: String, _ tokens: Int64 = 1, _ requests: Int = 1, _ cost: Double? = nil, unknown: Bool? = false) -> CompanionModelRow {
        CompanionModelRow(
            displayName: name, isUnclassified: unknown, family: .other,
            requests: requests, totalTokens: tokens, estimatedCostUsd: cost
        )
    }

    private func snapshot(_ models: [CompanionModelRow]) -> CompanionSnapshot {
        let usage = CompanionUsageSummary(
            range: .today, requests: 100, totalTokens: 1000, inputTokens: 900,
            outputTokens: 100, cacheReadTokens: 0, cacheHitRate: nil, estimatedCostUsd: 1,
            unpricedTokens: 0, daily: [], models: models
        )
        return CompanionSnapshot(
            generatedAt: Date(timeIntervalSince1970: 1000), timeZoneIdentifier: "UTC",
            quotaUpdatedAt: nil, usageUpdatedAt: nil, rings: [], overallAlertLevel: .none,
            groups: [], usage: [usage]
        )
    }

    @Test("A collapsed subtotal is shown only when every model has a complete count")
    func incompleteRemainder() {
        let first = (0..<5).map { row("Top \($0)", 100) }
        let known = row("Known", 8, 3)
        let archive = row("Archive", 9, 0)
        let mixed = CompanionModelRow(
            displayName: "Mixed", family: .claude, requests: 12, totalTokens: 50,
            estimatedCostUsd: nil, requestCountIncomplete: true
        )
        #expect(CompanionModelRanking(models: first + [known]).completeRemainingRequests == 3)
        #expect(CompanionModelRanking(models: first + [archive, known]).completeRemainingRequests == nil)
        #expect(CompanionModelRanking(models: first + [mixed, known]).completeRemainingRequests == nil)
    }

    @Test("Old payloads preserve observed counts without claiming complete coverage", arguments: [0, 12])
    func legacyCounts(_ count: Int) throws {
        func removeFlags<Value: Codable>(_ input: Value) throws -> Value {
            let data = try JSONEncoder().encode(input)
            var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            object["requestCountIncomplete"] = nil
            object["requests"] = count
            return try JSONDecoder().decode(Value.self, from: JSONSerialization.data(withJSONObject: object))
        }
        let source = snapshot([row("Test", 100)])
        let legacy = try removeFlags(#require(source.usage(for: .today)))
        #expect(legacy.observedRequests == (count == 0 ? nil : count))
        #expect(legacy.completeRequests == nil)
        #expect(try removeFlags(legacy.models[0]).completeRequests == nil)
        let watch = try removeFlags(WatchSummary(snapshot: source, isExample: false))
        #expect(watch.completeRequests == nil)
        let watchModel = try #require(watch.topModels?.first)
        #expect(try removeFlags(watchModel).completeRequests == nil)
    }

    @Test("Only more than five named models need a disclosure", arguments: [0, 1, 4, 5, 6, 30, 65])
    func split(_ count: Int) {
        let models = (0..<count).map { row("M\($0)", Int64($0)) }
        let unknown = row("Unknown", Int64.max, unknown: true)
        let rank = CompanionModelRanking(models: [unknown] + models)
        #expect(rank.top.count == min(count, 5))
        #expect(rank.remaining.count == max(count - 5, 0))
        #expect(rank.top + rank.remaining == Array(models.reversed()))
        #expect(rank.unclassified == [unknown])
    }

    @Test("Token ties use request count then preserve Mac order, with legacy unclassified labels kept separate")
    func stableOrdering() {
        let rows = [
            row("未归类", 1000, unknown: nil), row("Unclassified", 999, unknown: nil),
            row("Z", 100, 7), row("A", 100, 7), row("B", 100, 9),
            row("Unclassified", 10), row("Other", 9), row("X", 8, 5, 1.5), row("Y", 7, 6)
        ]
        let rank = CompanionModelRanking(models: rows)
        #expect(rank.top.map(\.displayName) == ["B", "Z", "A", "Unclassified", "Other"])
        #expect(rank.unclassified == Array(rows.prefix(2)))
        #expect(rank.remainingTokens == 15)
        #expect(rank.remainingRequests == 11)
        #expect(rank.remainingCostUsd == 1.5)
    }

    @Test("The collapsed total saturates counts and distinguishes missing prices from free usage")
    func totals() {
        let top = Array(repeating: row("Leader", .max, .max), count: 5)
        let unavailable = CompanionModelRanking(models: top + [row("A", .max, .max), row("B", 1, 2, -5), row("C", 3, 3, .infinity)])
        #expect(unavailable.remainingTokens == .max)
        #expect(unavailable.remainingRequests == .max)
        #expect(unavailable.remainingCostUsd == nil)
        #expect(CompanionModelRanking(models: top + [row("D", 1, 0, 0)]).remainingCostUsd == 0)
        #expect(CompanionModelRanking(models: top + Array(repeating: row("E", 1, 1, .greatestFiniteMagnitude), count: 2)).remainingCostUsd == nil)
    }

    @Test("Extended model lists round-trip with a 30-row legacy view")
    func compatibleList() throws {
        struct OriginalSummary: Decodable { let models: [CompanionModelRow] }
        let rows = (1...65).map { row("Model \($0)", Int64(66 - $0)) }
        let source = snapshot(rows)
        let encoded = try CompanionSnapshotCodec.encode(source)
        let decoded = try CompanionSnapshotCodec.decode(encoded)
        let usage = try #require(decoded.usage.first)
        #expect(usage.allModels == rows)
        let legacy = try JSONDecoder().decode(OriginalSummary.self, from: JSONEncoder().encode(usage))
        #expect(legacy.models == Array(rows.prefix(30)))
        let original = try #require(snapshot(legacy.models).usage.first)
        let originalJSON = try JSONEncoder().encode(original)
        #expect(!String(decoding: originalJSON, as: UTF8.self).contains("additionalModels"))
        #expect(try JSONDecoder().decode(CompanionUsageSummary.self, from: originalJSON).allModels == legacy.models)
        let ranking = CompanionModelRanking(models: usage.allModels)
        #expect(ranking.remaining.count == 60)
        #expect(ranking.remainingTokens == 1830)
        let watch = try #require(WatchSummary.read(WatchSummary.context(snapshot: decoded, isExample: false)))
        #expect(watch.topModels?.map(\.displayName) == Array(rows.prefix(5)).map(\.displayName))
        #expect(watch.remainingModelCount == 60)
        #expect(watch.remainingModelTokens == 1830)
        #expect(decoded.desktopProjection().usage.first?.allModels.isEmpty == true)
    }

    @Test("Long model names stay ranked on Apple Watch without breaking composed characters")
    func watchModelNames() throws {
        let name = String(repeating: "👩🏽‍💻", count: 64)
        let models = [row(name, 100)] + (1...6).map { row("Model \($0)", Int64($0)) }
        let source = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(snapshot(models)))
        let summary = try #require(WatchSummary.read(WatchSummary.context(snapshot: source, isExample: false)))
        let first = try #require(summary.topModels?.first)
        #expect(first.displayName.utf8.count <= 256)
        #expect(first.displayName.hasSuffix("…"))
        #expect(name.hasPrefix(first.displayName.dropLast()))
        #expect(summary.topModels?.map(\.totalTokens) == [100, 6, 5, 4, 3])
        #expect(summary.remainingModelCount == 2)
        #expect(summary.remainingModelTokens == 3)
        let unsafe = WatchSummary(snapshot: snapshot([row("private@example.invalid", 101)] + models), isExample: false)
        #expect(unsafe.topModels == summary.topModels)
        #expect(unsafe.remainingModelTokens == summary.remainingModelTokens)
    }

    @Test("Extended rows obey the same validation and size limits")
    func bounds() throws {
        let rows = Array(repeating: row("Ok"), count: CompanionSnapshotCodec.maximumModelRows)
        let encoded = try CompanionSnapshotCodec.encode(snapshot(rows))
        #expect(try CompanionSnapshotCodec.decode(encoded).usage.first?.allModels.count == rows.count)
        #expect(throws: CompanionSnapshotError.invalidContent(field: "usage")) {
            try CompanionSnapshotCodec.encode(snapshot(rows + [row("Too many")]))
        }
        #expect(throws: CompanionSnapshotError.invalidContent(field: "model.displayName")) {
            try CompanionSnapshotCodec.encode(snapshot(Array(rows.prefix(30)) + [row("private@example.invalid")]))
        }
    }

    @Test("Demo data includes a folded tail for every period and matches the summary")
    func demonstration() {
        for summary in CompanionSnapshot.demo().usage {
            let rank = CompanionModelRanking(models: summary.allModels)
            #expect(rank.top.count == 5)
            #expect(!rank.remaining.isEmpty)
            #expect(summary.requests == rank.top.reduce(rank.remainingRequests) { $0 + $1.requests })
            #expect(summary.totalTokens == rank.top.reduce(rank.remainingTokens) { $0 + $1.totalTokens })
        }
    }
}
