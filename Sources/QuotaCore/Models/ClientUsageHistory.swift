import Foundation
import QuotaShared

extension DataSourceKind {
    public static let localAdditions: Set<Self> = [.splash, .claudeDesktop, .openCode, .pi, .vscode, .ccSwitch]
    public static let meteredClients: Set<Self> = [.claude, .claudeDesktop, .openCode, .pi, .vscode, .ccSwitch]

    var usageProvider: ProviderID {
        let value: String = switch self {
        case .claude: "claude-project"
        case .claudeDesktop: "claude-desktop"
        case .openCode: "open-code"
        case .pi: "pi-agent"
        case .vscode: "vs-code"
        case .ccSwitch: "cc-switch"
        default: rawValue
        }
        return ProviderID(rawValue: value)
    }

    static func client(named name: String) -> Self? {
        switch name.lowercased() {
        case "claude", "claude-code", "claude_code", "claudecode": .claude
        case "claude-desktop", "claude_desktop": .claudeDesktop
        case "codex": .codex
        case "agy", "antigravity": .agy
        case "opencode", "open-code": .openCode
        case "pi", "pi-agent": .pi
        case "vscode", "vs-code": .vscode
        default: nil
        }
    }
}

struct ClientUsageKey: Hashable, Sendable {
    let date: String
    let model: String
    let origin: DataSourceKind?
    let archiveDay: String?

    init(date: String, model: String, origin: DataSourceKind?, archiveDay: String? = nil) {
        self.date = date
        self.model = model
        self.origin = origin
        self.archiveDay = archiveDay
    }

    func coveredByArchive(through cutoff: String) -> Bool {
        (archiveDay ?? date) <= cutoff
    }
}

struct ClientCounts: Hashable, Sendable {
    var input: Int64 = 0
    var output: Int64 = 0
    var read: Int64 = 0
    var write: Int64 = 0
    var observed: Int64 = 0
    var requests = 0
    var unpricedRequests = 0
    var unpriced: Int64 = 0
    var cost: Double?

    var total: Int64 { SaturatingMath.add(input, output) }

    mutating func merge(_ other: Self) {
        input = SaturatingMath.add(input, other.input)
        output = SaturatingMath.add(output, other.output)
        read = SaturatingMath.add(read, other.read)
        write = SaturatingMath.add(write, other.write)
        observed = SaturatingMath.add(observed, other.observed)
        requests = SaturatingMath.addInt(requests, other.requests)
        unpricedRequests = SaturatingMath.addInt(unpricedRequests, other.unpricedRequests)
        unpriced = SaturatingMath.add(unpriced, other.unpriced)
        if let amount = other.cost, amount.isFinite {
            cost = min(Double.greatestFiniteMagnitude, (cost ?? 0) + max(0, amount))
        }
    }

    func row(source: DataSourceKind, model: String) -> UsageModelRow {
        UsageModelRow(
            provider: source.usageProvider, model: model,
            requests: requests, measuredRequests: requests, excludedRequests: unpricedRequests,
            inputTokens: input, outputTokens: output, cacheReadInputTokens: read,
            cacheCreationInputTokens: write, cacheObservedInputTokens: observed > 0 ? observed : nil,
            totalTokens: total, estimatedCostUsd: cost, unpricedTokens: unpriced
        )
    }
}

struct ClientLedger: Hashable, Sendable {
    struct ForeignKey: Hashable, Sendable {
        let row: ClientUsageKey
        let currency: String
    }

    struct ForeignCharge: Hashable, Sendable {
        var amount: Double = 0
        var tokens: Int64 = 0
        var requests = 0
        var reference: ExchangeRateReference?
    }

    var records: [ClientUsageKey: ClientCounts] = [:]
    var incomplete = false
    var foreignCharges: [ForeignKey: ForeignCharge] = [:]

    mutating func settle(using rates: ExchangeRates?) {
        guard !foreignCharges.isEmpty else { return }
        let reference = ExchangeRateReference(rates)
        for (key, charge) in foreignCharges {
            if case .published = charge.reference { continue }
            guard var row = records[key.row], let multiplier = rates?.dollarsPerUnit(key.currency) else {
                foreignCharges[key]?.reference = .unavailable
                continue
            }
            let dollars = charge.amount * multiplier
            guard dollars.isFinite else { continue }
            row.cost = (row.cost ?? 0) + dollars
            row.unpriced = SaturatingMath.clampedSub(row.unpriced, charge.tokens)
            row.unpricedRequests = max(0, row.unpricedRequests - charge.requests)
            records[key.row] = row
            foreignCharges[key]?.reference = reference
        }
    }

    mutating func record(
        model raw: String, day: String, counts: PricedTokenCounts, origin: DataSourceKind? = nil,
        billing: ModelPriceCatalog.Billing = .standard, hasCache: Bool = true, hasRequest: Bool = true, archiveTimestamp: Date? = nil
    ) {
        guard counts.uncachedInput >= 0, counts.output >= 0, counts.cacheRead >= 0, counts.cacheWrite >= 0,
              counts.promptTokens > 0 || counts.output > 0,
              !raw.isEmpty, raw.utf8.count <= 180 else { return }
        let lower = raw.lowercased()
        guard lower != ModelPriceCatalog.managedLocalModel.lowercased(),
              lower != "qwen-local/" + ModelPriceCatalog.managedLocalModel.lowercased(),
              lower != "<synthetic>" else { return }
        let id = ModelCanonicalizer.canonicalID(raw)
        let safeModel = ModelCanonicalizer.family(ofCanonicalID: id) != .other
            && id.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || [45, 46, 95].contains($0) }
        let model = safeModel ? TextSanitizer.sanitizeField(id) : ModelCanonicalizer.unclassifiedID
        let key = ClientUsageKey(
            date: day, model: model, origin: origin,
            archiveDay: archiveTimestamp.map { TimestampNormalizer.utcDayString(from: $0) }
        )
        guard records.count < 40_000 || records[key] != nil else { incomplete = true; return }
        var row = ClientCounts(
            input: counts.promptTokens, output: counts.output, read: counts.cacheRead, write: counts.cacheWrite,
            observed: hasCache ? counts.promptTokens : 0, requests: hasRequest ? 1 : 0
        )
        let route = ModelPriceCatalog.billing(model: raw, provider: billing)
        if route == .free {
            row.cost = 0
        } else if safeModel, route == .standard, origin != .splash, let price = ModelPriceCatalog.listPrice(for: raw, onDay: day) {
            let amount = ModelPriceCatalog.cost(of: counts, at: price)
            if price.currency == "USD" {
                row.cost = amount
            } else {
                let chargeKey = ForeignKey(row: key, currency: price.currency)
                var charge = foreignCharges[chargeKey] ?? ForeignCharge()
                if case .published = charge.reference { charge = ForeignCharge() }
                charge.amount += amount
                charge.tokens = SaturatingMath.add(charge.tokens, row.total)
                charge.requests = SaturatingMath.addInt(charge.requests, row.requests)
                foreignCharges[chargeKey] = charge
            }
        }
        if row.cost == nil {
            row.unpricedRequests = row.requests
            row.unpriced = row.total
        }
        records[key, default: ClientCounts()].merge(row)
    }
}

public struct ClientUsageHistory: Equatable, Hashable, Sendable {
    public let timeZone: TimeZone
    var ledgers: [DataSourceKind: ClientLedger] = [:]
    var claudeActivityDates: Set<String> = []

    public var hasClaudeHistory: Bool { hasUsage(.claude) || !claudeActivityDates.isEmpty }

    public init(timeZone: TimeZone) { self.timeZone = timeZone }

    public func hasUsage(_ source: DataSourceKind) -> Bool {
        ledgers[source]?.records.isEmpty == false
    }

    public var hasUsage: Bool { ledgers.values.contains { !$0.records.isEmpty } }

    func priced(using store: ExchangeRateStore) async -> Self {
        guard ledgers.values.contains(where: { ledger in
            ledger.foreignCharges.values.contains { charge in
                if case .published = charge.reference { return false }
                return true
            }
        }) else { return self }
        let rates = await store.latest()
        var result = self
        for source in ledgers.keys {
            result.ledgers[source]?.settle(using: rates)
        }
        return result
    }

    func excludingArchive(_ archive: ClaudeArchiveSummary?) -> Self {
        guard let cutoff = ClientContribution.archiveBoundary(archive) else { return self }
        var result = self
        for kind in [DataSourceKind.claude, .claudeDesktop] {
            guard let records = ledgers[kind]?.records,
                  records.keys.contains(where: { $0.coveredByArchive(through: cutoff) }) else { continue }
            result.ledgers[kind]?.records = records.filter { !$0.key.coveredByArchive(through: cutoff) }
            result.ledgers[kind]?.foreignCharges = ledgers[kind]?.foreignCharges.filter {
                !$0.key.row.coveredByArchive(through: cutoff)
            } ?? [:]
        }
        return result
    }

    public func excluding(_ disabled: Set<DataSourceKind>) -> Self {
        var result = self
        for source in disabled { result.ledgers.removeValue(forKey: source) }
        if disabled.contains(.claude) { result.claudeActivityDates = [] }
        return result
    }

    var meteringOnly: Self {
        var result = self
        result.claudeActivityDates = []
        return result
    }
}

extension ClientUsageHistory {
    public func filtered(to filter: OverviewSourceFilter) -> Self? {
        guard filter != .all else { return meteringOnly }
        guard let source = filter.sourceKind else { return nil }
        var single = ClientUsageHistory(timeZone: timeZone)
        single.ledgers[source] = ledgers[source]
        if source == .claude { single.claudeActivityDates = claudeActivityDates }
        return single.ledgers.isEmpty && single.claudeActivityDates.isEmpty ? nil : single
    }

    public func isIncomplete(_ source: DataSourceKind) -> Bool {
        ledgers[source]?.incomplete == true
    }
}

extension CoordinatorSnapshot {
    public var exchangeRateReferences: Set<ExchangeRateReference> {
        let ocx = UsageRange.allCases.compactMap { usageState(for: $0).value?.exchangeRateReference }
        let surfaces = ocxUsageBySurface.values.compactMap { $0.value?.exchangeRateReference }
        let clients = clientHistory?.ledgers.values.flatMap { $0.foreignCharges.values.compactMap(\.reference) } ?? []
        return Set(ocx + surfaces + clients)
    }

    public mutating func attachLocalUsage(
        model: LocalModelSnapshot?, history: ClientUsageHistory?, updatedAt: Date?, disabled: Set<DataSourceKind>
    ) {
        localModel = disabled.contains(.splash) ? nil : model
        let archive = disabled.contains(.claude) ? nil : claudeHistory.value
        clientHistory = history?.excluding(disabled).excludingArchive(archive)
        clientsUpdatedAt = clientHistory?.hasUsage == true ? updatedAt : nil
        for kind in DataSourceKind.localAdditions {
            let present = kind == .splash ? localModel != nil : clientHistory?.hasUsage(kind) == true
            sourceAvailability.availability[kind] = disabled.contains(kind) ? .disabled : (present ? .installed : .notInstalled)
        }
        if clientHistory?.hasClaudeHistory == true {
            sourceAvailability.availability[.claude] = .installed
            if claudeHistory.lastError == .fileMissing { claudeHistory.lastError = nil }
        }
    }

    public func clientUsageSpan(for source: DataSourceKind) -> DateSpan? {
        guard sourceAvailability.isActive(source) else { return nil }
        let archive = source == .claude ? claudeHistory.value : nil
        let legacy = archive?.tokenSpan ?? archive?.activitySpan
        let dates = clientHistory?.ledgers[source]?.records.keys.map(\.date) ?? []
        guard let start = [legacy?.start, dates.min()].compactMap({ $0 }).min(),
              let end = [legacy?.end, dates.max()].compactMap({ $0 }).max() else { return nil }
        return DateSpan(start: start, end: end)
    }

    func companionClients(disabled: Set<DataSourceKind>) -> ClientUsageHistory? {
        let inactive = DataSourceKind.meteredClients.filter { !sourceAvailability.isActive($0) }
        return clientHistory?.excluding(disabled.union(inactive)).meteringOnly
    }
}
