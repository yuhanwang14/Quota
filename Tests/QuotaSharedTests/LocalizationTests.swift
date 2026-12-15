import Foundation
import Testing
@testable import QuotaShared

@Suite("QuotaShared Localization")
struct QuotaSharedLocalizationTests {
    @Test("lproj sub-bundle helper resolves distinct en and zh-Hans strings")
    func lprojSubbundleLookup() {
        let baseBundle = Bundle.module
        let enBundle = AppLocalization.localizedBundle(for: "en", in: baseBundle)
        let zhBundle = AppLocalization.localizedBundle(for: "zh-Hans", in: baseBundle)

        #expect(enBundle != zhBundle)
        #expect(enBundle.bundleURL.lastPathComponent == "en.lproj")
        #expect(zhBundle.bundleURL.lastPathComponent == "zh-Hans.lproj")

        #expect(enBundle.localizedString(forKey: "metric.relative.just_now", value: nil, table: nil) == "Just now")
        #expect(zhBundle.localizedString(forKey: "metric.relative.just_now", value: nil, table: nil) == "刚刚")

        #expect(AppLocalization.string("metric.countdown.awaiting_refresh", bundle: baseBundle, languageCode: "en") == "Awaiting refresh")
        #expect(AppLocalization.string("metric.countdown.awaiting_refresh", bundle: baseBundle, languageCode: "zh-Hans") == "等待刷新")
        #expect(AppLocalization.string("metric.countdown.resets_soon", bundle: baseBundle, locale: Locale(identifier: "zh_CN")) == "即将重置")
        #expect(AppLocalization.string("metric.countdown.resets_soon", bundle: baseBundle, locale: Locale(identifier: "ja")) == "Resets soon")
    }

    @Test("Desktop widget App Group language round-trips through UserDefaults")
    func desktopWidgetLanguageStorage() {
        let suiteName = "com.yuhanwang.quota.tests.widgetlang.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(DesktopWidgetCache.readLanguageCode(defaults: defaults) == nil)
        DesktopWidgetCache.writeLanguageCode("en", defaults: defaults)
        #expect(DesktopWidgetCache.readLanguageCode(defaults: defaults) == "en")
        DesktopWidgetCache.writeLanguageCode("zh-Hans", defaults: defaults)
        #expect(DesktopWidgetCache.readLanguageCode(defaults: defaults) == "zh-Hans")
    }
}
