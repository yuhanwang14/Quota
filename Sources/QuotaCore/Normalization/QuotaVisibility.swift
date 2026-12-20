public extension QuotaAccount {
    var showsQuotaCard: Bool {
        if provider.visualGroup != .other || needsReauth || isPaused || health.isAbnormal {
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
