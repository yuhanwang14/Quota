import QuotaCore
import Testing

@Suite("Quota card visibility")
struct QuotaVisibilityTests {
    private func account(
        _ id: String = "a",
        source: DataSourceKind = .ocx,
        provider: ProviderID = .cursor,
        plan: String? = nil,
        primary: QuotaMetric? = nil,
        secondary: QuotaMetric? = nil,
        paused: Bool = false,
        needsReauth: Bool = false,
        health: AccountHealth = .unknown
    ) -> QuotaAccount {
        QuotaAccount(
            id: id, source: source, provider: provider, accountKind: source == .agy ? .modelGroup : .oauth, displayName: "Account",
            plan: plan, isActive: true, isPaused: paused, needsReauth: needsReauth, health: health,
            quotaUnavailable: primary == nil && secondary == nil,
            primaryWindows: primary.map { [QuotaWindow(id: "week", label: "Week", kind: .weekly, metric: $0)] } ?? [],
            secondaryWindows: secondary.map { [QuotaWindow(id: "extra", label: "Extra", kind: .custom, metric: $0)] } ?? []
        )
    }

    @Test("Main groups and explicit account warnings stay visible without quota")
    func emptyAccounts() {
        for provider in [ProviderID.openai, .anthropic, .anthropic2] {
            #expect(account(provider: provider).showsQuotaCard)
        }
        #expect(account(source: .agy, provider: .antigravity).showsQuotaCard)
        #expect(!account(provider: .antigravity).showsQuotaCard)
        #expect(!account(provider: .googleAntigravity).showsQuotaCard)
        #expect(!account().showsQuotaCard)
        #expect(!account(plan: "Pro").showsQuotaCard)
        #expect(!account(provider: .opencodeGo, primary: .unavailable, secondary: .unavailable).showsQuotaCard)
        #expect(account(needsReauth: true).showsQuotaCard)
        #expect(account(paused: true).showsQuotaCard)
        #expect(account(health: .degraded("Limited")).showsQuotaCard)
        #expect(account(health: .error("Failure")).showsQuotaCard)
    }

    @Test("Either window list can supply a reading including zero or an explicit status")
    func displayableMetrics() {
        let metrics: [QuotaMetric] = [
            .utilization(usedFraction: 0), .utilization(usedFraction: 0.5), .utilization(usedFraction: 1),
            .balance(displayAmount: "$0", isZero: true, currency: "USD", amount: 0, grantedAmount: nil),
            .unlimited(label: "Unlimited"), .disabled(reason: nil)
        ]
        for metric in metrics {
            #expect(account(primary: metric).showsQuotaCard)
            #expect(account(provider: .opencodeGo, primary: .unavailable, secondary: metric).showsQuotaCard)
        }
        #expect(account(secondary: .utilization(usedFraction: 0)).showsQuotaCard)
        #expect(!account(primary: .utilization(usedFraction: .nan)).showsQuotaCard)
    }

    @Test("The first visible row for each ID wins in input order")
    func visibleOrder() {
        let first = account("b", primary: .utilization(usedFraction: 0))
        let second = account("a", primary: .utilization(usedFraction: 0.5))
        let rows = [account("a"), first, second, account("b", needsReauth: true)]
        #expect(FocusAggregator.visibleQuotaAccounts(rows) == [first, second])
    }

    @Test("A duplicate ID contributes its capacity only once")
    func weightedReadings() {
        let a = account("a", provider: .openai, primary: .utilization(usedFraction: 0.75))
        let b = account("b", provider: .openai, primary: .utilization(usedFraction: 0.25))
        let readings = FocusAggregator.capacityWeightedReadingsByGroup(
            accounts: [a, b, a], focusedIDs: [a.id, b.id],
            capacityMultiplier: { $0.id == a.id ? 3 : 1 }
        )
        #expect(readings[.codex]?.weekly == 0.375)
    }
}
