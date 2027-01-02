import Foundation

public actor ExchangeRateStore {
    public static let shared = ExchangeRateStore(fetch: ExchangeRateClient.fetch)

    private struct Saved: Codable {
        let rates: ExchangeRates
        let checkedAt: Date

        func accepts(_ now: Date) -> Bool {
            rates.usable(at: checkedAt) && rates.usable(at: now)
                && ModelPriceCatalog.foreignCurrencies.contains { rates.dollarsPerUnit($0) != nil }
        }
    }

    private static let cacheKey = "Quota.ecbDailyReferenceRates.v1"
    private let defaults: UserDefaults
    private let fetch: @Sendable () async throws -> Data
    private let clock: @Sendable () -> Date
    private var saved: Saved?
    private var lastFailure: Date?
    private var pending: Task<ExchangeRates?, Never>?

    init(
        suite: String? = nil,
        clock: @escaping @Sendable () -> Date = { Date() },
        fetch: @escaping @Sendable () async throws -> Data
    ) {
        let defaults = suite.flatMap { UserDefaults(suiteName: $0) } ?? .standard
        self.defaults = defaults
        self.clock = clock
        self.fetch = fetch
        self.saved = Self.read(defaults)
    }

    private static func read(_ defaults: UserDefaults) -> Saved? {
        guard let data = defaults.data(forKey: cacheKey), data.count <= ExchangeRateClient.byteLimit else { return nil }
        return try? JSONDecoder().decode(Saved.self, from: data)
    }

    static func cached(at now: Date = Date()) -> ExchangeRates? {
        guard let saved = read(.standard), saved.accepts(now) else { return nil }
        return saved.rates
    }

    func fresh() -> ExchangeRates? {
        let now = clock()
        guard let saved, saved.accepts(now), (0..<21_600).contains(now.timeIntervalSince(saved.checkedAt)) else { return nil }
        return saved.rates
    }

    func latest() async -> ExchangeRates? {
        if let rates = fresh() { return rates }
        let now = clock()
        let current = saved.flatMap { $0.accepts(now) ? $0 : nil }
        if let lastFailure, (0..<900).contains(now.timeIntervalSince(lastFailure)) {
            return current?.rates
        }
        if let pending { return await pending.value }
        guard !Task.isCancelled else { return current?.rates }
        let work = Task { await self.refresh(previous: current) }
        pending = work
        return await work.value
    }

    private func refresh(previous: Saved?) async -> ExchangeRates? {
        defer { pending = nil }
        let data = try? await fetch()
        let now = clock()
        if let data, let rates = ExchangeRates.parse(data), rates.referenceDay >= (previous?.rates.referenceDay ?? "") {
            let next = Saved(rates: rates, checkedAt: now)
            if next.accepts(now), let encoded = try? JSONEncoder().encode(next) {
                defaults.set(encoded, forKey: Self.cacheKey)
                saved = next
                lastFailure = nil
                return rates
            }
        }
        lastFailure = now
        return previous.flatMap { $0.accepts(now) ? $0.rates : nil }
    }
}
