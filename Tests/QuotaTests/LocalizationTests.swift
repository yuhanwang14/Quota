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
        #expect(QuotaL10n.string("status_bar.accessibility.label", languageCode: "en") == "AI Quota")
        #expect(QuotaL10n.string("status_bar.accessibility.label", languageCode: "zh-Hans") == "Quota AI 额度")
        #expect(QuotaL10n.string("detail.overview.sources.section", table: "Detail", languageCode: "en") == "Data Sources")
        #expect(QuotaL10n.string("detail.overview.sources.section", table: "Detail", languageCode: "zh-Hans") == "数据来源")
        #expect(QuotaL10n.string("quota.status.signed_out", languageCode: "en") == "Signed Out")
        #expect(QuotaL10n.string("quota.status.signed_out", languageCode: "zh-Hans") == "需重登")
    }

    @Test("QuotaL10n localizes redacted placeholders by locale")
    func redactedPlaceholderLocalization() {
        let sample = "Read failed at \(TextSanitizer.pathRedactedPlaceholder) with \(TextSanitizer.redactedPlaceholder)"
        let enText = QuotaL10n.localizeSanitized(sample, locale: Locale(identifier: "en"))
        let zhText = QuotaL10n.localizeSanitized(sample, locale: Locale(identifier: "zh-Hans"))
        #expect(enText == "Read failed at Local Path with [Hidden]")
        #expect(zhText == sample)
    }

    @Test("Every key used in Quota sources exists with translated en and zh-Hans values")
    func catalogContainsAllReferencedKeys() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let resourcesDir = repoRoot.appendingPathComponent("Sources/Quota/Resources")
        let localizableCatalog = try decodeCatalog(at: resourcesDir.appendingPathComponent("Localizable.xcstrings"))
        let detailCatalog = try decodeCatalog(at: resourcesDir.appendingPathComponent("Detail.xcstrings"))

        try validateCatalog(localizableCatalog, name: "Localizable.xcstrings")
        try validateCatalog(detailCatalog, name: "Detail.xcstrings")

        let keyPrefixes = [
            "accessibility.", "cli.", "common.", "detail.", "menu.", "menubar.",
            "panel.", "quota.", "settings.", "sidebar.", "source.", "status_bar.",
            "update.", "usage.", "window."
        ]
        let ignoredIdentifiers: Set<String> = ["sidebar.left"]
        let quotaSourcesDir = repoRoot.appendingPathComponent("Sources/Quota")
        let enumerator = FileManager.default.enumerator(
            at: quotaSourcesDir,
            includingPropertiesForKeys: nil
        )
        let keyPattern = try NSRegularExpression(pattern: #""([a-z][a-z0-9_]*(?:\.[a-z0-9_]+)+)""#)
        var referencedKeys: Set<String> = []

        while let item = enumerator?.nextObject() as? URL {
            guard item.pathExtension == "swift" else { continue }
            let source = try String(contentsOf: item, encoding: .utf8)
            let range = NSRange(source.startIndex..<source.endIndex, in: source)
            for match in keyPattern.matches(in: source, range: range) {
                guard let keyRange = Range(match.range(at: 1), in: source) else { continue }
                let candidate = String(source[keyRange])
                guard !ignoredIdentifiers.contains(candidate),
                      keyPrefixes.contains(where: { candidate.hasPrefix($0) }) else {
                    continue
                }
                referencedKeys.insert(candidate)
            }
        }

        #expect(!referencedKeys.isEmpty)
        for key in referencedKeys.sorted() {
            let isDetail = key.hasPrefix("detail.")
            let catalog = isDetail ? detailCatalog : localizableCatalog
            let table: String? = isDetail ? "Detail" : nil
            let entry = catalog.strings[key]
            #expect(entry != nil, "Missing key \(key)")
            let enValue = QuotaL10n.string(key, table: table, languageCode: "en")
            let zhValue = QuotaL10n.string(key, table: table, languageCode: "zh-Hans")
            #expect(enValue != key && !enValue.isEmpty, "Unresolved en value for \(key)")
            #expect(zhValue != key && !zhValue.isEmpty, "Unresolved zh-Hans value for \(key)")
        }
    }

    private func decodeCatalog(at url: URL) throws -> CatalogDocument {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(CatalogDocument.self, from: data)
    }

    private func validateCatalog(_ catalog: CatalogDocument, name: String) throws {
        #expect(catalog.sourceLanguage == "en", "\(name) sourceLanguage must be en")
        #expect(!catalog.strings.isEmpty, "\(name) must not be empty")
        for (key, entry) in catalog.strings {
            let enLoc = entry.localizations?["en"]?.stringUnit
            let zhLoc = entry.localizations?["zh-Hans"]?.stringUnit
            #expect(enLoc?.state == "translated", "\(name) \(key) missing translated en")
            #expect(enLoc?.value.isEmpty == false, "\(name) \(key) empty en value")
            #expect(zhLoc?.state == "translated", "\(name) \(key) missing translated zh-Hans")
            #expect(zhLoc?.value.isEmpty == false, "\(name) \(key) empty zh-Hans value")
        }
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

    @Test("Round 3 fixes align terminology, Title Case tooltips and Week compact formatting")
    func round3TerminologyAndTooltipLocalization() {
        let en = Locale(identifier: "en")
        let zh = Locale(identifier: "zh-Hans")

        #expect(QuotaL10n.string("usage.cost_tooltip.unpriced_tokens", languageCode: "en") == "Unpriced Tokens: %@")
        #expect(QuotaL10n.string("quota.window.upstream_updated", languageCode: "en") == "Upstream Updated: %@")
        #expect(QuotaL10n.string("detail.overview.tooltip.unpriced_excluded", table: "Detail", languageCode: "en") == "Unpriced Tokens (excluded from estimate): %@")
        #expect(QuotaL10n.format("menubar.card.dual_line", locale: en, "Claude", "62%", "41%") == "Claude: 5h 62% · Week 41%")
        #expect(QuotaL10n.format("menubar.card.dual_line", locale: zh, "Claude", "62%", "41%") == "Claude：5h 62% · 周 41%")
        #expect(DataSourceKind.codex.displayName(locale: en) == "Native Codex")
        #expect(MenuBarMode.logoAndTokens.displayTitle(locale: en) == "Logo & Tokens")
        #expect(MenuBarMode.logoAndTokens.displayTitle(locale: zh) == "图标与今日 token")
    }
}

private struct CatalogDocument: Decodable {
    let sourceLanguage: String?
    let strings: [String: CatalogEntry]
}

private struct CatalogEntry: Decodable {
    let localizations: [String: CatalogLocalization]?
}

private struct CatalogLocalization: Decodable {
    let stringUnit: CatalogStringUnit?
}

private struct CatalogStringUnit: Decodable {
    let state: String?
    let value: String
}
