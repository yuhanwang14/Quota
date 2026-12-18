#if os(iOS)
import Foundation
import QuotaShared

enum CompanionPreferences {
    private static let legacyDemoKey = "showsDemoSnapshot"
    private static let subscribedUserKey = "subscribedUserHash"
    private static let appLanguageKey = "appLanguage"

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: CompanionCloudSchema.appGroupIdentifier)
    }

    static var legacyDemoEnabled: Bool {
        defaults?.bool(forKey: legacyDemoKey) == true
    }

    static func removeLegacyDemoPreference() -> Bool {
        guard let defaults, defaults.object(forKey: legacyDemoKey) != nil else { return false }
        let wasEnabled = defaults.bool(forKey: legacyDemoKey)
        defaults.removeObject(forKey: legacyDemoKey)
        return wasEnabled
    }

    static var cachedUserHash: String? {
        get { defaults?.string(forKey: "cachedUserHash") }
        set { defaults?.set(newValue, forKey: "cachedUserHash") }
    }

    static var subscribedUserHash: String? {
        get { defaults?.string(forKey: subscribedUserKey) }
        set { defaults?.set(newValue, forKey: subscribedUserKey) }
    }

    static var appLanguage: String? {
        get { defaults?.string(forKey: appLanguageKey) }
        set { defaults?.set(newValue, forKey: appLanguageKey) }
    }
}
#endif
