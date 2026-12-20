public extension QuotaAccount {
    var quotaProvider: ProviderID {
        source == .ocx && provider == .antigravity ? .googleAntigravity : provider
    }

    var showsQuotaCard: Bool {
        if quotaProvider.visualGroup != .other || needsReauth || isPaused || health.isAbnormal {
            return true
        }
        return primaryWindows.contains(where: \.hasDisplayableMetric)
            || secondaryWindows.contains(where: \.hasDisplayableMetric)
    }
}

private extension QuotaWindow {
    var hasDisplayableMetric: Bool {
        switch metric {
        case .utilization(let usedFraction):
            usedFraction.isFinite && usedFraction >= 0
        case .balance, .unlimited, .disabled:
            true
        case .unavailable:
            false
        }
    }
}
