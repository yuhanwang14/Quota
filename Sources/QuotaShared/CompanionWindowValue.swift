import Foundation

public enum CompanionWindowValue: Codable, Sendable, Equatable {
    case money(String)
    case credits(Double)
    case unlimited

    public var isValid: Bool {
        switch self {
        case .money(let amount):
            amount.utf8.count <= 48 && amount.wholeMatch(of: #/([$¥€]|[A-Z]{3} )-?[0-9]+(?:\.[0-9]+)?/#) != nil
        case .credits(let amount):
            amount.isFinite
        case .unlimited:
            true
        }
    }

    public func displayText(locale: Locale, label: String) -> String {
        guard isValid else { return "—" }
        switch self {
        case .money(let amount): return amount
        case .unlimited: return AppLocalization.string("window.service.unlimited", bundle: .module, locale: locale)
        case .credits(let amount):
            let number = amount.formatted(.number.locale(locale).precision(.fractionLength(0...12)))
            if label == "DIEM balance" { return number }
            return AppLocalization.format("window.service.credit_count", bundle: .module, locale: locale, number)
        }
    }

    public static func expiryText(_ date: Date, now: Date, locale: Locale) -> String {
        let formatted = date.formatted(.dateTime.month(.abbreviated).day().locale(locale))
        let key = date > now ? "window.service.expiry" : "window.service.expired"
        return AppLocalization.format(key, bundle: .module, locale: locale, formatted)
    }

    public static func referenceText(locale: Locale) -> String {
        AppLocalization.string("window.service.reference", bundle: .module, locale: locale)
    }

    public static func localizeLabel(_ label: String, locale: Locale) -> String {
        let key: String
        switch label {
        case "Coding Plan 5-hour": key = "window.service.coding_five"
        case "Coding Plan weekly": key = "window.service.coding_weekly"
        case "Total subscription credits": key = "window.service.subscription_credits"
        case "First-party models": key = "window.service.first_party"
        case "API usage": key = "window.service.api"
        case "API balance": key = "window.service.api_balance"
        case "Balance": key = "window.service.balance"
        case "Prepaid balance": key = "window.service.prepaid_balance"
        case "USD balance": key = "window.service.usd"
        case "DIEM balance": key = "window.service.diem"
        case "API credits": key = "window.service.api_credits"
        case "Unlimited API credits": key = "window.service.api_unlimited"
        case "Plan credits": key = "window.service.plan_credits"
        case "Bonus credits": key = "window.service.bonus_credits"
        case "Credits": key = "window.service.credits"
        case "Free trial": key = "window.service.trial"
        case "Prepaid credits": key = "window.service.prepaid"
        case "Search hourly": key = "window.service.search_hourly"
        case "Short": key = "window.service.short"
        case "Plan": key = "window.service.plan"
        case "Bonus": key = "window.service.bonus"
        case "Add-on": key = "window.service.addon"
        case "Benefit": key = "window.service.benefit"
        case "Other": key = "window.service.other"
        default: return label
        }
        return AppLocalization.string(key, bundle: .module, locale: locale)
    }
}
