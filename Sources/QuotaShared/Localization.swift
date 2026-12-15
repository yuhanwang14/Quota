import Foundation

public enum AppLocalization {
    public static let supportedLanguageCodes = ["en", "zh-Hans"]

    public static func resolveLanguageCode(
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> String {
        guard let resolved = Bundle.preferredLocalizations(
            from: supportedLanguageCodes,
            forPreferences: preferredLanguages
        ).first, supportedLanguageCodes.contains(resolved) else {
            return "en"
        }
        return resolved
    }

    public static func resolvedLanguageCode(for locale: Locale) -> String {
        resolveLanguageCode(preferredLanguages: [locale.identifier])
    }

    public static func localizedBundle(for languageCode: String, in baseBundle: Bundle) -> Bundle {
        let resolved = resolveLanguageCode(preferredLanguages: [languageCode])
        if let url = baseBundle.url(forResource: resolved, withExtension: "lproj"),
           let subBundle = Bundle(url: url) {
            return subBundle
        }
        if let fallbackURL = baseBundle.url(forResource: "en", withExtension: "lproj"),
           let fallbackBundle = Bundle(url: fallbackURL) {
            return fallbackBundle
        }
        return baseBundle
    }

    public static func localizedBundle(for locale: Locale, in baseBundle: Bundle) -> Bundle {
        localizedBundle(for: resolvedLanguageCode(for: locale), in: baseBundle)
    }

    public static func string(
        _ key: String,
        bundle baseBundle: Bundle,
        languageCode: String
    ) -> String {
        let resolvedCode = resolveLanguageCode(preferredLanguages: [languageCode])
        let targetBundle = localizedBundle(for: resolvedCode, in: baseBundle)
        let direct = targetBundle.localizedString(forKey: key, value: nil, table: nil)
        if direct != key {
            return direct
        }
        if targetBundle !== baseBundle {
            var resource = LocalizedStringResource(
                String.LocalizationValue(stringLiteral: key),
                bundle: .atURL(baseBundle.bundleURL)
            )
            resource.locale = Locale(identifier: resolvedCode)
            let resolved = String(localized: resource)
            if resolved != key {
                return resolved
            }
        }
        return direct
    }

    public static func string(
        _ key: String,
        bundle baseBundle: Bundle,
        locale: Locale = .current
    ) -> String {
        string(key, bundle: baseBundle, languageCode: resolvedLanguageCode(for: locale))
    }

    public static func format(
        _ key: String,
        bundle baseBundle: Bundle,
        languageCode: String,
        _ arguments: CVarArg...
    ) -> String {
        let resolvedCode = resolveLanguageCode(preferredLanguages: [languageCode])
        let template = string(key, bundle: baseBundle, languageCode: resolvedCode)
        return String(format: template, locale: Locale(identifier: resolvedCode), arguments: arguments)
    }

    public static func format(
        _ key: String,
        bundle baseBundle: Bundle,
        locale: Locale = .current,
        _ arguments: CVarArg...
    ) -> String {
        let resolvedCode = resolvedLanguageCode(for: locale)
        let template = string(key, bundle: baseBundle, languageCode: resolvedCode)
        return String(format: template, locale: Locale(identifier: resolvedCode), arguments: arguments)
    }

    public static func string(_ resource: LocalizedStringResource, locale: Locale = .current) -> String {
        var localized = resource
        localized.locale = Locale(identifier: resolvedLanguageCode(for: locale))
        return String(localized: localized)
    }
}
