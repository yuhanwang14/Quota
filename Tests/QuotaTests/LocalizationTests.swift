import Foundation
import Testing
@testable import Quota
import QuotaCore

@Suite("Quota App Localization")
struct QuotaAppLocalizationTests {
    @Test("Quota bundle resolves en and zh-Hans lproj sub-bundles")
    func quotaBundleLookup() {
        let baseBundle = Bundle.module
        let enBundle = AppLocalization.localizedBundle(for: "en", in: baseBundle)
        let zhBundle = AppLocalization.localizedBundle(for: "zh-Hans", in: baseBundle)

        #expect(enBundle != zhBundle)
        #expect(enBundle.localizedString(forKey: "panel.tab.quota", value: nil, table: nil) == "Quota")
        #expect(zhBundle.localizedString(forKey: "panel.tab.quota", value: nil, table: nil) == "额度")
        #expect(AppLocalization.string("panel.tab.usage", bundle: baseBundle, languageCode: "en") == "Usage")
        #expect(AppLocalization.string("panel.tab.usage", bundle: baseBundle, languageCode: "zh-Hans") == "用量")
        #expect(AppLocalization.string("menu.status.refresh_now", bundle: baseBundle, languageCode: "en") == "Refresh Now")
        #expect(AppLocalization.string("menu.status.refresh_now", bundle: baseBundle, languageCode: "zh-Hans") == "立即刷新")
        #expect(AppLocalization.string("menu.edit.title", bundle: baseBundle, languageCode: "en") == "Edit")
        #expect(AppLocalization.string("menu.edit.title", bundle: baseBundle, languageCode: "zh-Hans") == "编辑")
        #expect(AppLocalization.string("settings.language.title", bundle: baseBundle, languageCode: "en") == "Language")
        #expect(AppLocalization.string("settings.language.title", bundle: baseBundle, languageCode: "zh-Hans") == "语言")
    }

    @Test("AppStore updates resolved locale and notifies when switching appLanguage")
    @MainActor
    func appStoreLanguageSwitching() throws {
        let suiteName = "com.yuhanwang.quota.tests.appstore.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("quota-appstore-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempCache) }

        let store = AppStore(
            preferencesStore: PreferencesStore(suiteName: suiteName, preferencesKey: "prefs"),
            cacheStore: SnapshotCacheStore(fileURL: tempCache),
            defaults: defaults
        )

        var changeCount = 0
        store.onLanguageDidChange = {
            changeCount += 1
        }

        store.setAppLanguage(.english)
        #expect(store.resolvedLanguageCode == "en")
        #expect(store.locale.identifier == "en")

        store.setAppLanguage(.simplifiedChinese)
        #expect(store.resolvedLanguageCode == "zh-Hans")
        #expect(store.locale.identifier == "zh-Hans")
        #expect(changeCount >= 1)

        let beforeEnglishCount = changeCount
        store.setAppLanguage(.english)
        #expect(store.resolvedLanguageCode == "en")
        #expect(changeCount == beforeEnglishCount + 1)
    }
}
