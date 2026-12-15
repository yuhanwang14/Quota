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

        let coreResourcesDir = repoRoot.appendingPathComponent("Sources/QuotaCore/Resources")
        let sharedResourcesDir = repoRoot.appendingPathComponent("Sources/QuotaShared/Resources")
        let designResourcesDir = repoRoot.appendingPathComponent("Sources/QuotaDesign/Resources")

        try validateCatalog(localizableCatalog, name: "Quota/Localizable.xcstrings")
        try validateCatalog(detailCatalog, name: "Quota/Detail.xcstrings")
        try validateCatalog(try decodeCatalog(at: coreResourcesDir.appendingPathComponent("Localizable.xcstrings")), name: "QuotaCore/Localizable.xcstrings")
        try validateCatalog(try decodeCatalog(at: sharedResourcesDir.appendingPathComponent("Localizable.xcstrings")), name: "QuotaShared/Localizable.xcstrings")
        try validateCatalog(try decodeCatalog(at: designResourcesDir.appendingPathComponent("Localizable.xcstrings")), name: "QuotaDesign/Localizable.xcstrings")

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
            if entry?.localizations?["en"]?.stringUnit != nil {
                let enValue = QuotaL10n.string(key, table: table, languageCode: "en")
                #expect(enValue != key && !enValue.isEmpty, "Unresolved en value for \(key)")
            }
            if entry?.localizations?["zh-Hans"]?.stringUnit != nil {
                let zhValue = QuotaL10n.string(key, table: table, languageCode: "zh-Hans")
                #expect(zhValue != key && !zhValue.isEmpty, "Unresolved zh-Hans value for \(key)")
            }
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
            guard let localizations = entry.localizations else {
                Issue.record("\(name) \(key) missing localizations")
                continue
            }
            if let enLoc = localizations["en"] {
                validateLocalization(enLoc, label: "\(name) \(key) en")
            } else {
                Issue.record("\(name) \(key) missing en localization")
            }
            if let zhLoc = localizations["zh-Hans"] {
                validateLocalization(zhLoc, label: "\(name) \(key) zh-Hans")
            } else {
                Issue.record("\(name) \(key) missing zh-Hans localization")
            }
        }
    }

    private func validateLocalization(_ loc: CatalogLocalization, label: String) {
        if let unit = loc.stringUnit {
            #expect(unit.state == "translated", "\(label) missing translated state")
            #expect(!unit.value.isEmpty, "\(label) empty value")
        }
        if let plural = loc.variations?.plural {
            #expect(!plural.isEmpty, "\(label) empty plural variations")
            for (form, branch) in plural {
                validateLocalization(branch, label: "\(label).plural.\(form)")
            }
        }
        if let substitutions = loc.substitutions {
            #expect(!substitutions.isEmpty, "\(label) empty substitutions")
            for (subKey, substitution) in substitutions {
                if let plural = substitution.variations?.plural {
                    #expect(!plural.isEmpty, "\(label).substitutions.\(subKey) empty plural variations")
                    for (form, branch) in plural {
                        validateLocalization(branch, label: "\(label).substitutions.\(subKey).plural.\(form)")
                    }
                } else {
                    Issue.record("\(label).substitutions.\(subKey) missing plural variations")
                }
            }
        }
        if loc.stringUnit == nil && loc.variations?.plural == nil {
            Issue.record("\(label) has neither stringUnit nor variations.plural")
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
        #expect(QuotaL10n.string("detail.overview.tooltip.unpriced_excluded", table: "Detail", languageCode: "en") == "Unpriced Tokens: %@ (excluded from estimate)")
        #expect(QuotaL10n.string("detail.overview.tooltip.unpriced_excluded", table: "Detail", languageCode: "zh-Hans") == "未定价模型 %@（未计入）")
        #expect(QuotaL10n.format("menubar.card.dual_line", locale: en, "Claude", "62%", "41%") == "Claude: 5h 62% · Week 41%")
        #expect(QuotaL10n.format("menubar.card.dual_line", locale: zh, "Claude", "62%", "41%") == "Claude：5h 62% · 周 41%")
        #expect(DataSourceKind.codex.displayName(locale: en) == "Native Codex")
        #expect(MenuBarMode.logoAndTokens.displayTitle(locale: en) == "Logo & Tokens")
        #expect(MenuBarMode.logoAndTokens.displayTitle(locale: zh) == "图标与今日 token")
    }

    @Test("Round 4 M4/M5/L1/L2: Restored Chinese copy, plural rules, English phrasing and hover refresh")
    @MainActor
    func round4M4M5L1L2() {
        let en = Locale(identifier: "en")
        let zh = Locale(identifier: "zh-Hans")

        HoverCardPresenter.shared.refreshIfVisible()
        #expect(HoverCardPresenter.contentChangeKey("model:claude", locale: en) != HoverCardPresenter.contentChangeKey("model:claude", locale: zh))

        #expect(QuotaL10n.string("detail.report.tooltip.claude_cache_note", table: "Detail", locale: zh) == "缓存写入按 5m 价 · 上下文未分段")
        #expect(QuotaL10n.string("detail.report.tooltip.claude_cache_note", table: "Detail", locale: en) == "Cache writes use the 5-minute rate · No context tiers")
        #expect(QuotaL10n.format("detail.report.stats.cov.codex_measured", table: "Detail", locale: zh, "12") == "Codex 原生：12")
        #expect(QuotaL10n.format("detail.report.stats.cov.codex_measured", table: "Detail", locale: en, "12") == "Native Codex: 12")
        #expect(QuotaL10n.format("usage.cost_tooltip.ocx_included", locale: zh, "$1.00") == "ocx 自带：$1.00")
        #expect(QuotaL10n.format("menubar.card.updated", locale: zh, "刚刚") == "更新：刚刚")

        let agyOne = QuotaL10n.resource("detail.report.stats.cov.agy_measured", defaultValue: "agy Measured: \(Int64(1)) steps", table: "Detail")
        let agyMany = QuotaL10n.resource("detail.report.stats.cov.agy_measured", defaultValue: "agy Measured: \(Int64(1_234)) steps", table: "Detail")
        #expect(AppLocalization.string(agyOne, locale: en) == "agy Measured: 1 step")
        #expect(AppLocalization.string(agyMany, locale: en) == "agy Measured: 1,234 steps")
        #expect(AppLocalization.string(agyOne, locale: zh) == "agy 计量：1")
        #expect(AppLocalization.string(agyMany, locale: zh) == "agy 计量：1,234")

        let showOne = QuotaL10n.resource("detail.report.breakdown.show_all_items", defaultValue: "Show All \(Int64(1)) Items", table: "Detail")
        let showMany = QuotaL10n.resource("detail.report.breakdown.show_all_items", defaultValue: "Show All \(Int64(12)) Items", table: "Detail")
        #expect(AppLocalization.string(showOne, locale: en) == "Show All 1 Item")
        #expect(AppLocalization.string(showMany, locale: en) == "Show All 12 Items")
        #expect(AppLocalization.string(showMany, locale: zh) == "显示全部 12 项")

        let srcOne = QuotaL10n.resource("usage.models.source_count", defaultValue: "\(Int64(1)) sources")
        let srcMany = QuotaL10n.resource("usage.models.source_count", defaultValue: "\(Int64(3)) sources")
        #expect(AppLocalization.string(srcOne, locale: en) == "1 source")
        #expect(AppLocalization.string(srcMany, locale: en) == "3 sources")
        #expect(AppLocalization.string(srcMany, locale: zh) == "3 源")

        #expect(QuotaL10n.format("quota.today.tokens.one", locale: en, "1") == "1 Token")
        #expect(QuotaL10n.format("quota.today.tokens.other", locale: en, "2.5K") == "2.5K Tokens")
        #expect(QuotaL10n.string("usage.summary.tokens_unit.one", locale: en) == "Token")
        #expect(QuotaL10n.string("usage.summary.tokens_unit", locale: en) == "Tokens")

        #expect(QuotaL10n.format("usage.agy_banner.cached_age", locale: en, "5m ago") == "Using cached data from 5m ago")
        #expect(QuotaL10n.format("detail.common.refresh_failed_cached", table: "Detail", locale: en, "Timeout") == "Refresh failed (Timeout), showing cached data")
        #expect(QuotaL10n.format("detail.overview.notice.loading_ocx_range", table: "Detail", locale: en, "Last 7 Days") == "Loading ocx data (Last 7 Days)…")
        #expect(QuotaL10n.format("quota.today.tooltip.ocx_cached_other_day", locale: en, "Dec 14") == "Using ocx cache from Dec 14, not counted today")
    }

    @Test("Round 5 M3: Widget and iOS views localize CompanionAccount names instead of reading raw account.name")
    func widgetAndCompanionViewsLocalizeAccountNames() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let widgetViews = try String(
            contentsOf: repoRoot.appendingPathComponent("iOS/QuotaWidgets/QuotaWidgetViews.swift"),
            encoding: .utf8
        )
        #expect(widgetViews.contains("rankedWindow.account.localizedName(locale: locale)"))
        #expect(!widgetViews.contains("rankedWindow.account.name"))

        let phoneQuotaScreen = try String(
            contentsOf: repoRoot.appendingPathComponent("iOS/QuotaPhone/QuotaScreen.swift"),
            encoding: .utf8
        )
        #expect(phoneQuotaScreen.contains("account.localizedName(locale: locale)"))
        #expect(phoneQuotaScreen.contains("account.localizedPoolLabel(locale: locale)"))
        #expect(!phoneQuotaScreen.contains("Text(account.name)"))

        let en = Locale(identifier: "en")
        let zh = Locale(identifier: "zh-Hans")
        let now = Date(timeIntervalSince1970: 1_797_076_800)
        let plannedUnknown = QuotaAccount(
            id: "ocx:unknown:widget-planned",
            source: .ocx,
            provider: .unknown,
            accountKind: .oauth,
            displayName: "Unclassified",
            displayNameKind: .vendor,
            plan: "pro",
            isActive: true,
            health: .healthy,
            primaryWindows: [
                QuotaWindow(
                    id: "weekly",
                    label: "week",
                    kind: .weekly,
                    metric: .utilization(usedFraction: 0.85),
                    resetAt: now.addingTimeInterval(3_600)
                )
            ]
        )
        let projected = CompanionSnapshotProjector.project(
            snapshot: CoordinatorSnapshot(ocxAccounts: SourceFetchState(value: [plannedUnknown], fetchedAt: now)),
            preferences: UserPreferences(),
            usageReports: [:],
            now: now,
            timeZone: TimeZone(identifier: "UTC")!
        )
        let widgetAccount = try #require(projected.groups.first { $0.group == .other }?.accounts.first)
        let widgetWindow = try #require(widgetAccount.windows.first)

        #expect(widgetAccount.localizedName(locale: en) == "Unclassified")
        #expect(widgetAccount.localizedName(locale: zh) == "未归类")
        #expect(widgetWindow.localizedLabel(locale: en) == "Week")
        #expect(widgetWindow.localizedLabel(locale: zh) == "周")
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
    let variations: CatalogVariations?
    let substitutions: [String: CatalogSubstitution]?
}

private struct CatalogVariations: Decodable {
    let plural: [String: CatalogLocalization]?
}

private struct CatalogSubstitution: Decodable {
    let variations: CatalogVariations?
}

private struct CatalogStringUnit: Decodable {
    let state: String?
    let value: String
}
