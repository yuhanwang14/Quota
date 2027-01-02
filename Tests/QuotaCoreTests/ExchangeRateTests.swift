import Foundation
import QuotaShared
import Testing
@testable import QuotaCore

@Suite("USD conversion")
struct ExchangeRateTests {
    private static let now = TimestampNormalizer.date(fromISO8601: "2027-01-02T08:00:00Z")!
    private static let cny = 1.0585 / 7.0565
    private static let quote = ExchangeRates(referenceDay: "2026-12-31", perEuro: ["USD": 1.0585, "CNY": 7.0565])!
    private static let model = "ling-3.3-flash"
    private static let sample = PricedTokenCounts(uncachedInput: 1_200_000, cacheRead: 800_000, output: 200_000)
    private static let expected = 0.6864162120031178

    private static func xml(day: String = "2026-12-31", usd: String = "1.0585", cny: String = "7.0565", extra: String = "") -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <gesmes:Envelope xmlns:gesmes="urn:test" xmlns="urn:reference">
          <gesmes:subject>Reference rates</gesmes:subject>
          <Cube><Cube time="\(day)">
            <Cube currency='USD' rate='\(usd)'/><Cube currency='CNY' rate='\(cny)'/>\(extra)
          </Cube></Cube>
        </gesmes:Envelope>
        """.utf8)
    }

    private actor Feed {
        private(set) var calls = 0
        let data: Data?

        init(_ data: Data? = xml()) { self.data = data }

        func fetch() async throws -> Data {
            calls += 1
            guard let data else { throw URLError(.notConnectedToInternet) }
            return data
        }
    }

    private func isolatedStore(_ feed: Feed, suite: String, offset: TimeInterval = 0) -> ExchangeRateStore {
        ExchangeRateStore(suite: suite, clock: { Self.now.addingTimeInterval(offset) }, fetch: { try await feed.fetch() })
    }

    @Test func validatesDailyFeedAndCrossRates() throws {
        let rates = try #require(ExchangeRates.parse(Self.xml(extra: "<Cube currency='JPY' rate='173.0'/>")))
        #expect(rates.referenceDay == "2026-12-31")
        #expect(rates.dollarsPerUnit("CNY") == Self.cny)
        #expect(rates.dollarsPerUnit("EUR") == 1.0585)
        #expect(rates.dollarsPerUnit("USD") == 1)
        #expect(rates.dollarsPerUnit("JPY") == 1.0585 / 173)
        #expect(rates.dollarsPerUnit("GBP") == nil)
        #expect(rates.usable(at: Self.now))
        #expect(!rates.usable(at: Self.now.addingTimeInterval(-3 * 86_400)))
        #expect(!rates.usable(at: Self.now.addingTimeInterval(6 * 86_400)))
        #expect(try JSONDecoder().decode(ExchangeRates.self, from: JSONEncoder().encode(rates)) == rates)
    }

    @Test func rejectsUntrustedOrInvalidResponses() {
        for data in [
            Self.xml(day: "2026-02-30"), Self.xml(day: "2026-02-01T00:00:00Z"),
            Self.xml(usd: "0"), Self.xml(cny: "-1"), Self.xml(usd: "NaN"), Self.xml(cny: "inf"),
            Self.xml(extra: "<Cube currency='USD' rate='1'/>"),
            Self.xml(extra: "<Cube currency='EUR' rate='1'/>"),
            Self.xml(extra: "<Cube currency='xxx' rate='1'/>"),
            Self.xml(extra: "<Cube currency='CNY' rate='2'/>"),
            Data("<Cube><Cube time='2026-12-31'><Cube currency='CNY' rate='7'/></Cube></Cube>".utf8),
            Data("<!DOCTYPE example><Cube/>".utf8), Data(Self.xml().dropLast(15)),
            Self.xml(extra: String(repeating: " ", count: ExchangeRateClient.byteLimit))
        ] {
            #expect(ExchangeRates.parse(data) == nil)
        }
    }

    @Test func demandIsCoalescedAndCachedWithOfflineAndExpiryLimits() async throws {
        let suite = "quota-fx-\(UUID())"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let live = Feed()
        let store = isolatedStore(live, suite: suite)
        await withTaskGroup(of: ExchangeRates?.self) { group in
            for _ in 0..<20 {
                group.addTask { await store.latest() }
            }
            for await result in group { #expect(result == Self.quote) }
        }
        #expect(await live.calls == 1)
        let offline = Feed(nil)
        #expect(await isolatedStore(offline, suite: suite, offset: 300).latest() == Self.quote)
        #expect(await offline.calls == 0)
        let later = isolatedStore(offline, suite: suite, offset: 26_000)
        #expect(await later.latest() == Self.quote)
        #expect(await later.latest() == Self.quote)
        #expect(await offline.calls == 1)
        let correctedClock = isolatedStore(offline, suite: suite, offset: -30)
        #expect(await correctedClock.fresh() == nil)
        #expect(await correctedClock.latest() == Self.quote)
        for bad in [Self.xml(day: "2027-01-04"), Self.xml(day: "2026-12-30"), Self.xml(usd: "-1")] {
            let invalid = isolatedStore(Feed(bad), suite: suite, offset: 27_000)
            #expect(await invalid.latest() == Self.quote)
        }
        #expect(await isolatedStore(offline, suite: suite, offset: 6 * 86_400).latest() == nil)
        let next = isolatedStore(Feed(Self.xml(day: "2027-01-04", cny: "7.1")), suite: suite, offset: 2 * 86_400)
        #expect(await next.latest()?.dollarsPerUnit("CNY") == 1.0585 / 7.1)
    }

    @Test func nativePriceAlwaysWinsAndDatedForeignPricesRequireRates() throws {
        let day = "2027-01-02"
        let price = try #require(ModelPriceCatalog.price(for: "inclusionai/Ling-3.3-flash", onDay: day, exchangeRates: Self.quote))
        #expect(price.currency == "USD")
        #expect(abs(ModelPriceCatalog.cost(of: Self.sample, at: price) - Self.expected) < 1e-12)
        #expect(ModelPriceCatalog.price(for: Self.model, onDay: day) == nil)
        #expect(ModelPriceCatalog.price(for: Self.model, onDay: "2026-12-25", exchangeRates: Self.quote) == nil)
        #expect(ModelPriceCatalog.price(for: "ling-3.2-flash", onDay: day, exchangeRates: Self.quote)?.outputPerMTok == 6 * Self.cny)
        #expect(ModelPriceCatalog.price(for: "ling-3.2-air", onDay: day, exchangeRates: Self.quote)?.cachedInputPerMTok == 0.1 * Self.cny)
        #expect(ModelPriceCatalog.price(for: "gemini-helium", onDay: day, exchangeRates: Self.quote)?.inputPerMTok == 1.5)
        #expect(ModelPriceCatalog.price(for: "mlx/ling-3.3-flash", onDay: day, exchangeRates: Self.quote) == nil)
        #expect(ModelPriceCatalog.isFreeOcxUsage(provider: ProviderID(rawValue: "mimo-free"), model: "mimo-v2.6-pro"))
    }
}

extension ExchangeRateTests {
    private func fetchOpenCodex(
        _ store: ExchangeRateStore, provider: String = "ant-ling", model: String = model, native: Double? = nil
    ) async throws -> UsageReport {
        let client = OcxCLIClient(clock: { Self.now }, exchangeRates: store) { invocation in
            guard case .ocxCalendarUsage(let window) = invocation else { throw URLError(.badURL) }
            var summary: [String: Any] = [
                "requests": 1, "measuredRequests": 1, "inputTokens": 2_000_000, "cacheReadInputTokens": 800_000,
                "outputTokens": 200_000, "totalTokens": 2_200_000
            ]
            if let native { summary["estimatedCostUsd"] = native }
            var row = summary
            row["provider"] = provider
            row["model"] = model
            let payload: [String: Any] = [
                "range": window.range.rawValue, "surface": window.surface.rawValue, "customWindow": true,
                "since": window.since, "until": window.until, "generatedAt": window.until,
                "summary": summary, "models": [row]
            ]
            return ProcessOutput(exitCode: 0, stdout: try JSONSerialization.data(withJSONObject: payload), stderr: Data(), durationMs: 1)
        }
        return try await client.fetchUsage(range: .today, surface: .all, timeZone: .gmt)
    }

    @Test func openCodexOnlyFetchesForUnpricedForeignTokens() async throws {
        let suite = "quota-ocx-fx-\(UUID())"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let feed = Feed()
        let store = isolatedStore(feed, suite: suite)
        let native = try await fetchOpenCodex(store, native: 0.57)
        #expect(native.summary.estimatedCostUsd == 0.57)
        #expect(native.exchangeRateReference == nil)
        let hosted = try await fetchOpenCodex(store, provider: "google", model: "gemini-helium")
        #expect(hosted.exchangeRateReference == nil)
        let local = try await fetchOpenCodex(store, provider: "ollama")
        #expect(local.summary.estimatedCostUsd == nil)
        let free = try await fetchOpenCodex(store, provider: "opencode-free")
        #expect(free.summary.supplementedCostUsd == 0)
        let routed = try await fetchOpenCodex(store, provider: "routing", model: "main/opencode-free/ling-3.3-flash")
        #expect(routed.exchangeRateReference == nil)
        #expect(routed.summary.supplementedCostUsd == 0)
        #expect(ModelPriceCatalog.price(for: "mimo-free/mimo-v2.6-pro", onDay: "2027-01-02") == nil)
        #expect(ModelPriceCatalog.price(for: "mimo-free:mimo-v2.6-pro", onDay: "2027-01-02") == nil)
        #expect(ModelPriceCatalog.price(for: Self.model, provider: "opencode-free", onDay: "2027-01-02", exchangeRates: Self.quote) == nil)
        #expect(await feed.calls == 0)
        let report = try await fetchOpenCodex(store)
        #expect(await feed.calls == 1)
        #expect(report.exchangeRateReference == ExchangeRateReference(Self.quote))
        #expect(report.summary.unpricedTokens == 0)
        #expect(abs((report.summary.estimatedCostUsd ?? 0) - Self.expected) < 1e-12)
        #expect(report.models.first?.estimatedCostUsd == report.days.first?.estimatedCostUsd)
        #expect(report.summary.estimatedCostUsd == report.models.first?.estimatedCostUsd)
        #expect(OcxUsageMapper.applyingPricing(to: report, timeZone: .gmt, exchangeRates: Self.quote) == report)
        let different = try #require(ExchangeRates(referenceDay: "2027-01-02", perEuro: ["USD": 1, "CNY": 8]))
        let updated = OcxUsageMapper.applyingPricing(to: report, timeZone: .gmt, exchangeRates: different)
        #expect(abs((updated.summary.estimatedCostUsd ?? 0) - 4.576 / 8) < 1e-12)
        #expect(OcxUsageMapper.applyingPricing(to: native, timeZone: .gmt, exchangeRates: different) == native)
        #expect(await feed.calls == 1)
    }

    @Test func oneDollarEstimateSurvivesTheMacPhoneAndWatchProjections() async throws {
        let suite = "quota-devices-fx-\(UUID())"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = isolatedStore(Feed(), suite: suite)
        let ocx = try await fetchOpenCodex(store)
        let report = OverviewReport.build(ocx: ocx, agy: nil, range: .today, now: Self.now, timeZone: .gmt)
        let snapshot = CompanionSnapshotProjector.project(
            snapshot: CoordinatorSnapshot(ocxUsageToday: SourceFetchState(value: ocx, fetchedAt: Self.now)),
            preferences: UserPreferences(), usageReports: [.today: report], now: Self.now, timeZone: .gmt
        )
        let phone = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(snapshot))
        let usage = try #require(phone.usage(for: .today))
        let watch = WatchSummary(snapshot: phone, isExample: false)
        #expect(report.models.first?.family == .ling)
        #expect(usage.models.first?.family == .ling)
        #expect(watch.topModels?.first?.family == .ling)
        #expect(watch.todayTokens == 2_200_000)
        for estimate in [
            report.models.first?.estimatedCostUsd, usage.estimatedCostUsd, usage.models.first?.estimatedCostUsd,
            usage.daily.first?.estimatedCostUsd, watch.estimatedCostUsd
        ] {
            #expect(abs((estimate ?? 0) - Self.expected) < 1e-12)
        }
    }

    @Test func offlineConversionNeverTurnsMissingRatesIntoZeroOrCnyDollars() async throws {
        let suite = "quota-offline-fx-\(UUID())"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = isolatedStore(Feed(nil), suite: suite)
        let report = try await fetchOpenCodex(store)
        #expect(report.exchangeRateReference == .unavailable)
        #expect(report.summary.estimatedCostUsd == nil)
        #expect(report.summary.unpricedTokens == 2_200_000)
        #expect(report.summary.totalTokens == 2_200_000)
        #expect(report.summary.requests == 1)
        let priced = OcxUsageMapper.applyingPricing(to: report, timeZone: .gmt, exchangeRates: Self.quote)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = SnapshotCacheStore(fileURL: root.appendingPathComponent("snapshot.json"))
        try cache.save(AppSnapshotCache(
            savedAt: Self.now, ocxAccounts: SourceFetchState(), agyAccounts: SourceFetchState(),
            ocxUsageToday: SourceFetchState(value: priced, fetchedAt: Self.now)
        ))
        let restored = try #require(cache.load()?.ocxUsageToday.value)
        #expect(restored.exchangeRateReference == ExchangeRateReference(Self.quote))
        #expect(restored.summary.estimatedCostUsd == priced.summary.estimatedCostUsd)
    }

    @Test func clientQuotesNeverLeakOntoLocalRowsWithTheSameName() async throws {
        let suite = "quota-client-fx-\(UUID())"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let feed = Feed()
        let store = isolatedStore(feed, suite: suite)
        let day = "2026-12-28"
        var base = ClientUsageHistory(timeZone: .gmt)
        var ledger = ClientLedger()
        ledger.record(model: Self.model, day: day, counts: Self.sample, billing: .local)
        ledger.record(model: "opencode-free/ling-3.3-flash", day: day, counts: Self.sample)
        ledger.record(model: "gemini-helium", day: day, counts: .init(uncachedInput: 1_000_000, cacheRead: 0, output: 0))
        base.ledgers[.pi] = ledger
        let local = await base.priced(using: store)
        #expect(await feed.calls == 0)
        #expect(local == base)
        ledger.record(model: Self.model, day: day, counts: Self.sample)
        ledger.record(model: "ant-ling/Ling-3.3-flash", day: day, counts: Self.sample)
        base.ledgers[.pi] = ledger
        let priced = await base.priced(using: store)
        #expect(await feed.calls == 1)
        let key = ClientUsageKey(date: day, model: Self.model, origin: nil)
        let row = try #require(priced.ledgers[.pi]?.records[key])
        #expect(row.requests == 4 && row.unpricedRequests == 1)
        #expect(row.total == 8_800_000 && row.unpriced == 2_200_000)
        #expect(abs((row.cost ?? 0) - Self.expected * 2) < 1e-12)
        #expect(base.ledgers[.pi]?.records[key]?.cost == 0)
        let later = isolatedStore(feed, suite: suite, offset: 26_000)
        #expect(await priced.priced(using: later) == priced)
        #expect(await feed.calls == 1)
        var extended = priced
        extended.ledgers[.pi]?.record(model: Self.model, day: day, counts: Self.sample)
        let additional = await extended.priced(using: later)
        #expect(await feed.calls == 2)
        let combined = try #require(additional.ledgers[.pi]?.records[key])
        #expect(abs((combined.cost ?? 0) - Self.expected * 3) < 1e-12)
        #expect(combined.unpriced == 2_200_000 && combined.unpricedRequests == 1)
        var snapshot = CoordinatorSnapshot()
        snapshot.clientHistory = priced
        #expect(snapshot.exchangeRateReferences == [ExchangeRateReference(Self.quote)])
        #expect(priced.ledgers[.pi]?.records[.init(date: day, model: "gemini-helium", origin: nil)]?.cost == 1.5)
    }
}
