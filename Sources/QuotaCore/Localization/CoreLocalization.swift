import Foundation
import QuotaShared

enum CoreL10n {
    static func resource(
        _ key: StaticString,
        defaultValue: String.LocalizationValue
    ) -> LocalizedStringResource {
        LocalizedStringResource(
            key,
            defaultValue: defaultValue,
            bundle: .atURL(Bundle.module.bundleURL)
        )
    }

    static func string(_ resource: LocalizedStringResource, locale: Locale = .current) -> String {
        AppLocalization.string(resource, locale: locale)
    }

    static func string(_ key: String, locale: Locale = .current) -> String {
        AppLocalization.string(key, bundle: .module, locale: locale)
    }

    static func format(_ key: String, locale: Locale = .current, _ arguments: CVarArg...) -> String {
        let resolvedCode = AppLocalization.resolvedLanguageCode(for: locale)
        let template = AppLocalization.string(key, bundle: .module, languageCode: resolvedCode)
        return String(format: template, locale: Locale(identifier: resolvedCode), arguments: arguments)
    }
}
