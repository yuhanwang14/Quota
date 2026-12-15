import Foundation
import Testing
@testable import QuotaCore

@Suite("App Language & Migration")
struct QuotaCoreLocalizationTests {
    @Test("New preferences default to system and existing preferences without appLanguage migrate to simplifiedChinese")
    func appLanguageDefaultsAndMigration() throws {
        let fresh = UserPreferences()
        #expect(fresh.appLanguage == .system)

        let legacyJSON = Data(#"{"displayDirection":"used","ocxPollIntervalSeconds":10,"agyPollIntervalSeconds":30}"#.utf8)
        let decodedLegacy = try JSONDecoder().decode(UserPreferences.self, from: legacyJSON)
        #expect(decodedLegacy.appLanguage == .simplifiedChinese)

        let explicitEnglishJSON = Data(#"{"appLanguage":"english"}"#.utf8)
        let decodedEnglish = try JSONDecoder().decode(UserPreferences.self, from: explicitEnglishJSON)
        #expect(decodedEnglish.appLanguage == .english)

        let explicitSystemJSON = Data(#"{"appLanguage":"system"}"#.utf8)
        let decodedSystem = try JSONDecoder().decode(UserPreferences.self, from: explicitSystemJSON)
        #expect(decodedSystem.appLanguage == .system)

        let suiteName = "com.yuhanwang.quota.tests.lang.\(UUID().uuidString)"
        let key = "prefs"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = PreferencesStore(suiteName: suiteName, preferencesKey: key)
        let brandNew = store.load()
        #expect(brandNew.appLanguage == .system)
        #expect(defaults.data(forKey: key) == nil)

        defaults.set(legacyJSON, forKey: key)
        let migrated = store.load()
        #expect(migrated.appLanguage == .simplifiedChinese)
        #expect(migrated.displayDirection == .used)

        let persistedData = try #require(defaults.data(forKey: key))
        let persisted = try JSONDecoder().decode(UserPreferences.self, from: persistedData)
        #expect(persisted.appLanguage == .simplifiedChinese)

        var updated = migrated
        updated.appLanguage = .system
        store.save(updated)
        #expect(store.load().appLanguage == .system)
    }

    @Test("System language resolves zh-Hans or en and falls back to en")
    func systemLanguageResolution() {
        #expect(AppLanguage.resolveSystemLanguageCode(preferredLanguages: ["zh-Hans-CN", "en-US"]) == "zh-Hans")
        #expect(AppLanguage.resolveSystemLanguageCode(preferredLanguages: ["zh-CN"]) == "zh-Hans")
        #expect(AppLanguage.resolveSystemLanguageCode(preferredLanguages: ["en-US", "zh-Hans-CN"]) == "en")
        #expect(AppLanguage.resolveSystemLanguageCode(preferredLanguages: ["ja-JP", "fr-FR"]) == "en")
        #expect(AppLanguage.resolveSystemLanguageCode(preferredLanguages: []) == "en")

        #expect(AppLanguage.system.resolvedLanguageCode(preferredLanguages: ["zh-Hans-CN"]) == "zh-Hans")
        #expect(AppLanguage.system.resolvedLocale(preferredLanguages: ["zh-Hans-CN"]).identifier == "zh-Hans")
        #expect(AppLanguage.system.resolvedLanguageCode(preferredLanguages: ["fr-FR"]) == "en")
        #expect(AppLanguage.english.resolvedLanguageCode(preferredLanguages: ["zh-Hans-CN"]) == "en")
        #expect(AppLanguage.simplifiedChinese.resolvedLanguageCode(preferredLanguages: ["en-US"]) == "zh-Hans")
    }

    @Test("QuotaCore lproj sub-bundles resolve distinct strings for en and zh-Hans")
    func quotaCoreLprojSubbundles() {
        #expect(AppLanguage.system.displayTitle(in: "en") == "System")
        #expect(AppLanguage.system.displayTitle(in: "zh-Hans") == "跟随系统")
        #expect(AppLanguage.english.displayTitle(in: "en") == "English")
        #expect(AppLanguage.english.displayTitle(in: "zh-Hans") == "English")
        #expect(AppLanguage.simplifiedChinese.displayTitle(in: "en") == "简体中文")
        #expect(AppLanguage.simplifiedChinese.displayTitle(in: "zh-Hans") == "简体中文")
    }
}
