import Foundation
import Testing
@testable import QuotaShared

@Suite("Usage by model family")
struct FamilyUsageDistributionTests {
    @Test("Ranking follows volume, ties follow the catalogue and cards keep the original order")
    func order() {
        let data = FamilyUsageDistribution([
            .init(family: .qwen, tokens: 30), .init(family: .deepseek, tokens: 3),
            .init(family: .claude, tokens: 20), .init(family: .other, tokens: 25),
            .init(family: .gpt, tokens: 20), .init(family: .deepseek, tokens: 2),
            .init(family: .kimi, tokens: -1), .init(family: .gemini, tokens: 0)
        ])
        #expect(data.cards.map(\.family) == [.claude, .gpt, .deepseek, .qwen, .other])
        #expect(data.ranked.map(\.id) == [.qwen, .other, .claude, .gpt, .deepseek])
        #expect(data.ranked.map(\.rank) == [1, 2, 3, 4, 5])
        #expect(data.ranked.map(\.share) == [0.30, 0.25, 0.20, 0.20, 0.05])
        #expect(data.ranked.map(\.percentage) == ["30.0%", "25.0%", "20.0%", "20.0%", "5.0%"])
        #expect(data.ranked.last?.usage.tokens == 5)
        #expect(FamilyUsageDistribution(data.cards.reversed()) == data)
    }

    @Test("Empty periods have no rows, and a single family occupies the full ring")
    func sparse() {
        let empty = FamilyUsageDistribution([.init(family: .gpt, tokens: 0)])
        #expect(empty.cards.isEmpty && empty.ranked.isEmpty)
        #expect(empty.entry(atTurn: 0) == nil)
        let one = FamilyUsageDistribution([.init(family: .other, tokens: 1)])
        #expect(one.ranked.first?.percentage == "100%")
        #expect(one.ranked.first?.sector == 0.0..<1.0)
        #expect(one.entry(atTurn: 1.0.nextDown)?.id == .other)
    }

    @Test("A sector starts at its boundary and ends before its neighbour")
    func sectors() {
        let data = FamilyUsageDistribution(FamilyUsage.ordered([.gpt: 5, .grok: 3, .gemini: 2]))
        #expect(data.entry(atTurn: 0)?.id == .gpt)
        #expect(data.entry(atTurn: 0.5.nextDown)?.id == .gpt)
        #expect(data.entry(atTurn: 0.5)?.id == .grok)
        #expect(data.entry(atTurn: 0.8)?.id == .gemini)
        #expect(data.entry(atTurn: 1.0.nextDown)?.id == .gemini)
        for invalid in [1.0, -0.01, .infinity, .nan] {
            #expect(data.entry(atTurn: invalid) == nil)
        }
        for entry in data.ranked {
            let middle = (entry.sector.lowerBound + entry.sector.upperBound) / 2
            #expect(data.entry(atTurn: middle) == entry)
        }
    }

    @Test("Very small positive shares never become 0% or turn a dominant family into 100%")
    func precision() {
        let data = FamilyUsageDistribution(FamilyUsage.ordered([.claude: 99_969, .gpt: 20, .glm: 10, .kimi: 1]))
        #expect(data.ranked.map(\.percentage) == [">99.9%", "0.02%", "0.01%", "<0.01%"])
        let saturated = FamilyUsageDistribution([
            .init(family: .gpt, tokens: .max), .init(family: .gpt, tokens: 2), .init(family: .glm, tokens: .max)
        ])
        #expect(saturated.cards.first?.tokens == .max)
        #expect(saturated.ranked.map(\.share) == [0.5, 0.5])
        let tail = FamilyUsageDistribution(FamilyUsage.ordered([.claude: .max, .other: 1]))
        #expect(tail.ranked.map(\.percentage) == [">99.9%", "<0.01%"])
    }

    @Test("The full synced total survives the five-model Watch limit, with no new rings")
    func projections() throws {
        let date = Date(timeIntervalSince1970: 1_768_000_000)
        let source = CompanionSnapshot.demo(now: date, includesBrands: true)
        let expected = FamilyUsageDistribution(try #require(source.currentDay(at: date)).familyUsage)
        let phone = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(source))
        let watch = try #require(WatchSummary.read(WatchSummary.context(snapshot: phone, isExample: false)))
        #expect(watch.topModels?.count == 5)
        #expect(expected.ranked.count == 9)
        #expect(FamilyUsageDistribution(try #require(phone.currentDay(at: date)).familyUsage) == expected)
        #expect(FamilyUsageDistribution(try #require(watch.families)) == expected)
        #expect(expected.ranked.reduce(Int64(0)) { $0 + $1.usage.tokens } == watch.todayTokens)
        #expect(watch.rings.map(\.family) == [.claude, .gpt, .gemini])
    }

    @Test("Incomplete model lists retain the measured daily evidence and unclassified remainder")
    func fallback() {
        let sparse = FamilyUsage.totals(
            models: [(.qwen, 500)], totalTokens: 1_000,
            daily: [[.qwen: 500, .deepseek: 360]]
        )
        let data = FamilyUsageDistribution(sparse)
        #expect(data.ranked.map(\.id) == [.qwen, .deepseek, .other])
        #expect(data.ranked.map(\.share) == [0.50, 0.36, 0.14])
    }
}
