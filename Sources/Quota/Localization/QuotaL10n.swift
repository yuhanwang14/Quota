import Foundation
import QuotaCore

enum QuotaL10n {
    static let bundle = Bundle.module

    static func resource(
        _ key: StaticString,
        defaultValue: String.LocalizationValue,
        table: String? = nil
    ) -> LocalizedStringResource {
        LocalizedStringResource(
            key,
            defaultValue: defaultValue,
            table: table,
            bundle: .atURL(bundle.bundleURL)
        )
    }

    static func resource(_ key: String.LocalizationValue, table: String? = nil) -> LocalizedStringResource {
        LocalizedStringResource(
            key,
            table: table,
            bundle: .atURL(bundle.bundleURL)
        )
    }

    static func string(_ key: String, table: String? = nil, locale: Locale) -> String {
        let code = AppLocalization.resolvedLanguageCode(for: locale)
        return string(key, table: table, languageCode: code)
    }

    static func string(_ key: String, table: String? = nil, languageCode: String) -> String {
        let code = AppLocalization.resolveLanguageCode(preferredLanguages: [languageCode])
        let targetBundle = AppLocalization.localizedBundle(for: code, in: bundle)
        let direct = targetBundle.localizedString(forKey: key, value: nil, table: table)
        if direct != key {
            return direct
        }
        var res = LocalizedStringResource(
            String.LocalizationValue(stringLiteral: key),
            table: table,
            bundle: .atURL(bundle.bundleURL)
        )
        res.locale = Locale(identifier: code)
        let resolved = String(localized: res)
        if resolved != key {
            return resolved
        }
        return direct
    }

    static func format(_ key: String, table: String? = nil, locale: Locale, _ arguments: CVarArg...) -> String {
        let code = AppLocalization.resolvedLanguageCode(for: locale)
        let template = string(key, table: table, languageCode: code)
        return String(format: template, locale: Locale(identifier: code), arguments: arguments)
    }

    static func format(_ key: String, table: String? = nil, languageCode: String, _ arguments: CVarArg...) -> String {
        let code = AppLocalization.resolveLanguageCode(preferredLanguages: [languageCode])
        let template = string(key, table: table, languageCode: code)
        return String(format: template, locale: Locale(identifier: code), arguments: arguments)
    }

    static func sanitizeDisplay(_ text: String, locale: Locale) -> String {
        localizeSanitized(TextSanitizer.sanitize(text), locale: locale)
    }

    static func sanitizeErrorDisplay(_ text: String, locale: Locale) -> String {
        localizeSanitized(TextSanitizer.sanitizeErrorSummary(text), locale: locale)
    }

    static func localizeSanitized(_ sanitizedText: String, locale: Locale) -> String {
        let hidden = string("common.redacted_placeholder", locale: locale)
        let path = string("common.path_redacted_placeholder", locale: locale)
        return sanitizedText
            .replacingOccurrences(of: TextSanitizer.redactedPlaceholder, with: hidden)
            .replacingOccurrences(of: TextSanitizer.pathRedactedPlaceholder, with: path)
    }
}

extension SourceError {
    func displayShortDescription(locale: Locale) -> String {
        QuotaL10n.localizeSanitized(shortDescription(locale: locale), locale: locale)
    }
}

extension DiagnosticsFormatter {
    static func sanitizedPathDisplay(_ path: String, locale: Locale) -> String {
        QuotaL10n.localizeSanitized(sanitizePath(path), locale: locale)
    }

    static func sanitizedTextDisplay(_ text: String, locale: Locale) -> String {
        QuotaL10n.localizeSanitized(sanitizeDiagnosticText(text), locale: locale)
    }
}
