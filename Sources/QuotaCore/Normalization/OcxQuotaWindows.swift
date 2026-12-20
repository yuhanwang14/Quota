import Foundation

struct OcxQuotaWindows: Decodable {
    private enum CodingKeys: String, CodingKey {
        case updatedAt, fiveHourPercent, fiveHourResetAt, shortPercent, shortWindowSeconds, shortResetAt
        case weeklyPercent, weeklyResetAt, monthlyPercent, monthlyResetAt
        case creditsUsd, workbuddyCredits, kiroCreditsUsed, kiroCreditsLimit
        case customWindows, displayWindows
    }

    private struct USDCredits: Decodable {
        private enum CodingKeys: String, CodingKey {
            case remaining, limit, percent, unlimited, expiresAt
        }

        let remaining: Double?
        let limit: Double?
        let percent: Double?
        let unlimited: Bool?
        let expiresAt: FlexibleTimestamp?

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            remaining = try? values.decode(Double.self, forKey: .remaining)
            limit = try? values.decode(Double.self, forKey: .limit)
            percent = try? values.decode(Double.self, forKey: .percent)
            unlimited = try? values.decode(Bool.self, forKey: .unlimited)
            expiresAt = try? values.decode(FlexibleTimestamp.self, forKey: .expiresAt)
        }
    }

    private enum USDCreditMetric {
        case utilization, balance, unlimited
    }

    private enum WindowGroup {
        case usdCredits([QuotaWindow])
        case other([QuotaWindow])
    }

    private struct WorkBuddyCredits: Decodable {
        struct Group: Decodable {
            let kind: String
            let remaining: Double

            var label: String? {
                switch kind {
                case "plan_base": "Plan"
                case "plan_bonus": "Bonus"
                case "addon": "Add-on"
                case "benefit": "Benefit"
                case "other": "Other"
                default: nil
                }
            }
        }

        let remaining: Double?
        let groups: LossyDecodableArray<Group>?
    }

    private struct Window: Decodable {
        let label: String?
        let displayLabel: String?
        let scope: String?
        let modelId: String?
        let percent: Double?
        let rejected: Bool?
        let resetAt: FlexibleTimestamp?
        let weeklyAllowancePercent: Double?

        func clean(_ text: String?) -> String? {
            guard let text else { return nil }
            if let modelId, !modelId.isEmpty, text.contains(modelId) { return nil }
            let value = TextSanitizer.sanitizeField(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return value.isEmpty ? nil : String(value.prefix(160))
        }
    }

    let updatedAt: FlexibleTimestamp?
    private let shared: [QuotaWindow]
    private let usd: USDCredits?
    private let workBuddy: WorkBuddyCredits?
    private let kiroRemaining: Double?
    private let custom: [Window]
    private let display: [Window]

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        updatedAt = try? values.decode(FlexibleTimestamp.self, forKey: .updatedAt)
        var windows: [QuotaWindow] = []
        func append(_ key: CodingKeys, _ reset: CodingKeys, _ kind: QuotaWindowKind, _ id: String, _ label: String) {
            guard let percent = try? values.decode(Double.self, forKey: key),
                  let metric = Self.utilization(percent) else { return }
            let date = try? values.decode(FlexibleTimestamp.self, forKey: reset)
            windows.append(QuotaWindow(id: id, label: label, kind: kind, metric: metric, resetAt: date?.date))
        }

        append(.fiveHourPercent, .fiveHourResetAt, .fiveHour, "5h", "5h")
        if windows.isEmpty {
            let seconds = try? values.decode(Int.self, forKey: .shortWindowSeconds)
            if seconds == 18_000 {
                append(.shortPercent, .shortResetAt, .fiveHour, "5h", "5h")
            } else {
                append(.shortPercent, .shortResetAt, .custom, "short", Self.shortLabel(seconds))
            }
        }
        append(.weeklyPercent, .weeklyResetAt, .weekly, "weekly", "week")
        append(.monthlyPercent, .monthlyResetAt, .monthly, "monthly", "month")
        shared = windows

        usd = try? values.decode(USDCredits.self, forKey: .creditsUsd)
        workBuddy = try? values.decode(WorkBuddyCredits.self, forKey: .workbuddyCredits)
        if let used = try? values.decode(Double.self, forKey: .kiroCreditsUsed), used.isFinite, used >= 0,
           let limit = try? values.decode(Double.self, forKey: .kiroCreditsLimit), limit.isFinite, limit > 0 {
            kiroRemaining = max(0, limit - used)
        } else {
            kiroRemaining = nil
        }
        custom = (try? values.decode(LossyDecodableArray<Window>.self, forKey: .customWindows))?.elements ?? []
        display = (try? values.decode(LossyDecodableArray<Window>.self, forKey: .displayWindows))?.elements ?? []
    }

    private static func shortLabel(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return "Short" }
        if seconds.isMultiple(of: 3600) { return "\(seconds / 3600)h" }
        if seconds.isMultiple(of: 60) { return "\(seconds / 60)m" }
        return "\(seconds)s"
    }

    private static func utilization(_ percent: Double?) -> QuotaMetric? {
        guard let percent, percent.isFinite, percent >= 0 else { return nil }
        return .utilization(usedFraction: percent / 100)
    }

    func windows(for provider: ProviderID) -> ([QuotaWindow], [QuotaWindow]) {
        var primary = shared
        var secondary: [QuotaWindow] = []
        func add(_ window: QuotaWindow, detail: Bool = false) {
            if detail || !shared.isEmpty {
                secondary.append(window)
            } else {
                primary.append(window)
            }
        }

        var creditMetrics = Set<USDCreditMetric>()
        func addCredit(_ window: QuotaWindow, detail: Bool = false) {
            let metric: USDCreditMetric
            switch window.metric {
            case .utilization: metric = .utilization
            case .balance: metric = .balance
            case .unlimited: metric = .unlimited
            case .disabled, .unavailable: return
            }
            guard creditMetrics.insert(metric).inserted else { return }
            add(window, detail: detail || (provider.rawValue == "ollama-cloud" && window.kind != .balance))
        }
        for window in usdWindows() { addCredit(window) }
        if let remaining = kiroRemaining {
            add(Self.credits("kiro", "Plan credits", remaining))
        }
        if let remaining = workBuddy?.remaining, remaining.isFinite, remaining >= 0 {
            add(Self.credits("workbuddy", "Credits", remaining))
        }
        for (index, group) in (workBuddy?.groups?.elements ?? []).enumerated() {
            guard let label = group.label, group.remaining.isFinite, group.remaining >= 0 else { continue }
            secondary.append(Self.credits("workbuddy-\(index)", label, group.remaining))
        }

        var customLabels = Set<String>()
        func append(_ items: [Window], displayOnly: Bool) {
            for (index, item) in items.enumerated() {
                let label = item.clean(item.label)
                if displayOnly, let label, customLabels.contains(label) { continue }
                let isPool = provider == .cursor || provider == .googleAntigravity || provider.rawValue == "mistral"
                    || (provider.rawValue == "kiro" && (label == "Free trial" || label == "Bonus credits"))
                    || (provider.rawValue == "synthetic" && label == "Search hourly")
                switch Self.convert(item, label: label, index: index, display: displayOnly) {
                case .usdCredits(let windows):
                    for window in windows { addCredit(window, detail: displayOnly || isPool) }
                case .other(let windows):
                    if !displayOnly, !windows.isEmpty, let label { customLabels.insert(label) }
                    for window in windows {
                        let isDiemUsage = provider.rawValue == "venice" && window.label == "DIEM"
                        add(window, detail: displayOnly || isPool || isDiemUsage || window.kind == .modelScoped)
                    }
                }
            }
        }
        append(custom, displayOnly: false)
        append(display, displayOnly: true)
        return (primary, secondary)
    }

    private static func credits(_ id: String, _ label: String, _ amount: Double) -> QuotaWindow {
        let number = amount.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.fractionLength(0...12)))
        let metric = QuotaMetric.balance(displayAmount: number, isZero: amount == 0, currency: "credits", amount: amount, grantedAmount: nil)
        return QuotaWindow(id: id, label: label, kind: .balance, metric: metric)
    }

    private func usdWindows() -> [QuotaWindow] {
        guard let usd else { return [] }
        let expiry = usd.expiresAt?.date
        if usd.unlimited == true {
            let label = "Unlimited API credits"
            return [QuotaWindow(id: "usd", label: label, kind: .custom, metric: .unlimited(label: label), resetAt: expiry, isExpiry: expiry != nil)]
        }
        var result: [QuotaWindow] = []
        if let limit = usd.limit, limit.isFinite, limit > 0, let metric = Self.utilization(usd.percent) {
            result.append(QuotaWindow(id: "usd-usage", label: "API credits", kind: .custom, metric: metric, resetAt: expiry, isExpiry: expiry != nil))
        }
        if let amount = usd.remaining, amount.isFinite {
            let text = String(format: "$%.2f", locale: Locale(identifier: "en_US_POSIX"), amount)
            let metric = QuotaMetric.balance(displayAmount: text, isZero: amount == 0, currency: "USD", amount: amount, grantedAmount: nil)
            result.append(QuotaWindow(id: "usd", label: "USD balance", kind: .balance, metric: metric, resetAt: expiry, isExpiry: expiry != nil))
        }
        return result
    }

    private static func convert(
        _ item: Window, label: String?, index: Int, display: Bool
    ) -> WindowGroup {
        let id = display ? "display-\(index)" : "custom-\(index)"
        let fallback = display ? "subwindow-\(index + 1)" : "custom-\(index + 1)"
        let scoped = item.scope == "model" || item.modelId != nil
        let allowance = item.weeklyAllowancePercent.map { min(1, max(0, $0 / 100)) }
        let description = item.clean(item.displayLabel)
        func window(_ title: String, _ metric: QuotaMetric, balance: Bool = false) -> QuotaWindow {
            QuotaWindow(
                id: balance ? "\(id)-balance" : id,
                label: title,
                kind: balance ? .balance : (scoped ? .modelScoped : .custom),
                fallbackKind: label == nil ? (display ? .subwindow : .custom) : nil,
                fallbackIndex: label == nil ? index + 1 : nil,
                metric: metric,
                resetAt: item.resetAt?.date,
                weeklyAllowanceFraction: allowance,
                humanDescription: description,
                isDisplayOnly: display
            )
        }

        let metric = utilization(item.percent)
        if item.rejected == true && (metric == nil || item.percent == 100) {
            return .other([window(label ?? fallback, .disabled(reason: nil))])
        }
        if !scoped, let label {
            if label.caseInsensitiveCompare("Unlimited API credits") == .orderedSame {
                return .usdCredits([window(label, .unlimited(label: label))])
            }
            if let cap = label.wholeMatch(of: #/(?i)API credits \((\$[0-9]+\.[0-9]+) of \$[0-9]+\.[0-9]+ remaining\)/#),
               let amount = Double(cap.1.dropFirst()), amount.isFinite {
                let balance = QuotaMetric.balance(displayAmount: String(cap.1), isZero: amount == 0, currency: "USD", amount: amount, grantedAmount: nil)
                var result = metric.map { [window("API credits", $0)] } ?? []
                result.append(window("API credits", balance, balance: true))
                return .usdCredits(result)
            }
            if let wallet = wallet(label) {
                var result = [window(wallet.title, wallet.metric, balance: true)]
                if wallet.title == "DIEM balance", let metric, item.percent != 0 {
                    result.append(window("DIEM", metric))
                }
                return .other(result)
            }
            if label.contains(#/(?i)\bbalance\b/#) {
                return .other([window(label, .unavailable)])
            }
        }
        guard let metric else { return .other([]) }
        return .other([window(label ?? fallback, metric)])
    }

    private static func wallet(_ label: String) -> (title: String, metric: QuotaMetric)? {
        guard let wallet = label.wholeMatch(of: #/(?i)(API balance|Balance|Prepaid balance|USD balance|DIEM balance) \(([^,)]+)(?:, ([^)]+))?\)/#),
              let total = wallet.2.wholeMatch(of: #/(?i)([$¥€]|[A-Z]{3} )?(-?[0-9]+(?:\.[0-9]+)?)(?: total| (?:USD|CNY) available)?/#),
              let amount = Double(total.2), amount.isFinite else { return nil }
        let title: String
        switch wallet.1.lowercased() {
        case "api balance": title = "API balance"
        case "prepaid balance": title = "Prepaid balance"
        case "usd balance": title = "USD balance"
        case "diem balance": title = "DIEM balance"
        default: title = "Balance"
        }
        let prefix = total.1?.uppercased() ?? ""
        let currency: String
        switch prefix {
        case "$": currency = "USD"
        case "¥": currency = "CNY"
        case "€": currency = "EUR"
        case "" where title == "DIEM balance": currency = "credits"
        case "": return nil
        default: currency = String(prefix.dropLast())
        }
        let granted = wallet.3.flatMap { part -> Double? in
            guard !prefix.isEmpty, part.uppercased().hasPrefix(prefix),
                  let grant = part.dropFirst(prefix.count).wholeMatch(of: #/(?i)([0-9]+(?:\.[0-9]+)?) (?:granted|voucher)/#),
                  let value = Double(grant.1), value.isFinite else { return nil }
            return value
        }
        return (title, .balance(
            displayAmount: prefix + String(total.2), isZero: amount == 0, currency: currency,
            amount: amount, grantedAmount: granted
        ))
    }
}
