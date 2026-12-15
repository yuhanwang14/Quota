# ADR-0026: Bilingual localization and in-app language switching

## Status

Accepted (2026-12-15)

## Context

Quota previously shipped all user-facing strings in Simplified Chinese across the Mac app, the iPhone companion, widgets, Control Center controls and the Apple Watch app. English-speaking users could not switch the UI language, and repository documentation mixed English prose with Chinese UI names and bilingual parentheticals.

The Mac app sits in the menu bar and opens via AppKit status items, panels and SwiftUI views. Changing the macOS system `AppleLanguages` default requires an app restart and leaves AppKit menus out of sync unless rebuilt. On iPhone, iOS provides native per-app language settings, while widgets, Control Center controls, Live Activities and Apple Watch run in separate processes or on paired devices that do not read the host app's preferences directly. Meanwhile, CloudKit snapshots (`CompanionSnapshot`) travel between a Mac and an iPhone that may use different UI languages, and older iPhone versions expect the existing Chinese label strings.

## Decision

1. String Catalogs and module resources (`Package.swift`, `scripts/build-app.sh`)
   - All user-facing copy lives in String Catalogs (`Localizable.xcstrings`) with `en` as the development language and both `en` and `zh-Hans` set to `translated`.
   - `Package.swift` sets `defaultLocalization: "en"`. Each Swift package target (`Quota`, `QuotaCore`, `QuotaDesign`, `QuotaShared`) keeps `Resources/Localizable.xcstrings` processed via `.process("Resources")`. The Xcode targets (`QuotaPhone`, `QuotaWidgets`, `QuotaWatch`) each maintain their own `Localizable.xcstrings` with `developmentRegion = en`, `knownRegions = (en, "zh-Hans", Base)`, `CFBundleDevelopmentRegion = en` and `CFBundleLocalizations` containing `en` and `zh-Hans`.
   - Keys are semantic and grouped by UI area (such as `panel.tab.quota`, `settings.language.title`, `metric.relative.just_now`). Numbers use format arguments and English plurals use String Catalog plural variations. Data identifiers such as model names, masked account names and plan names (`Pro`, `Max 20x`, `Ultra`) are not translated. Tokens remain in K, M and B, currency remains USD and no permanent hint text is added ([ADR-0007](0007-no-hint-text-in-ui.md)).
   - `scripts/build-app.sh` writes `CFBundleDevelopmentRegion = en` and `CFBundleLocalizations` (`en`, `zh-Hans`) to `Quota.app/Contents/Info.plist`, copies all non-test SwiftPM resource bundles (`*_*.bundle`) into `Contents/Resources/` and verifies before signing that all four module bundles and both `en.lproj` and `zh-Hans.lproj` resolve at runtime.
2. Deferred presentation in `QuotaCore` and `QuotaShared`
   - Display text produced in `QuotaCore` (such as `SourceError.localizedShortDescription`, `DiagnosticsModels`, `PanelUsageCharts`, `UpdateFeed` and `CompanionSyncStatus`) returns `LocalizedStringResource` or typed codes instead of pre-formatted strings in one language, so switching languages updates visible content immediately without waiting for the next refresh.
   - `MetricFormatters` accepts an explicit `Locale` (defaulting to `.current`) for dates, relative ages and countdowns. English uses compact labels (`Just now`, `5m ago`, `2h ago`, `3d ago`, `in 3d`, `Resets soon`, `Awaiting refresh`), and chart axis dates use locale-aware `Date.FormatStyle`.
3. Immediate in-app language switching on Mac (`AppLanguage`, `AppLocalization`, `AppStore`)
   - `UserPreferences` adds `appLanguage: AppLanguage` (`system`, `english`, `simplifiedChinese`). Settings shows a Language picker where `English` and Simplified Chinese always render in their own native scripts while `System` adapts to the active language.
   - Brand-new installs default `UserPreferences().appLanguage` to `.system`. Existing saved preferences that lack the `appLanguage` key migrate once to `.simplifiedChinese` during `UserPreferences.init(from:)` and `PreferencesStore.load()`, so upgrading users keep their previous Chinese UI.
   - `.system` resolves via `AppLocalization.resolveLanguageCode(preferredLanguages:)` using `Bundle.preferredLocalizations(from: ["en", "zh-Hans"], forPreferences:)`, falling back to `en`.
   - `AppStore` exposes the resolved `Locale` and `resolvedLanguageCode`. Every SwiftUI root (`LocalizedRootView`, `DetailWindowRootView`, `SettingsView`, `HoverCardPresenter`) receives `.environment(\.locale, store.locale)`. AppKit surfaces (main menu, status bar menu, panel more menu, status bar accessibility labels and tooltips) look up strings via `AppLocalization` from the matching `.lproj` sub-bundle and rebuild immediately on `onLanguageDidChange`, without writing `AppleLanguages` or requiring a restart.
   - On language change, the Mac app writes the resolved language code to `DesktopWidgetCache` (`appLanguage` in the desktop widget App Group `UserDefaults`) and reloads widget timelines. Mac desktop widgets read that language code via `WidgetOptions.appLanguage` and fall back to the system locale when absent.
4. iPhone, widgets, Control Center, Live Activities, Apple Watch and cross-device snapshots
   - iPhone follows the iOS per-app language setting (`UIPrefersShowingLanguageSettings = YES`). Settings links to `UIApplication.openSettingsURLString` instead of offering a separate in-app picker. On launch and when becoming active, the iPhone app writes `Bundle.main.preferredLocalizations.first` to the shared App Group `UserDefaults` (`appLanguage`) and reloads widget timelines when changed. iOS widgets and Live Activities apply `.environment(\.locale, ...)` from that key, falling back to the system locale. Control Center widgets and App Intents use `LocalizedStringResource` resolved by the system.
   - Apple Watch follows the paired iPhone via an optional `languageCode` field on `WatchSummary` populated by `WatchRelay` (falling back to the watch system language when `nil` in older payloads).
   - `CompanionSnapshot` stays backward compatible across mixed Mac and iPhone versions without changing the CloudKit record schema. `CompanionWindow` adds an optional `kind: CompanionWindowKind?` (`fiveHour`, `weekly`, `monthly`, `daily`, `other`), and `CompanionAccount` adds optional `slotKind: CompanionSlotKind?` (`native`, `pool`, `slot(Int)`) and `poolKind: CompanionPoolKind?` (`claudeAndGPT`, `gemini`) fields. `CompanionSnapshotProjector` populates both the structured codes and the legacy Chinese `label`, `slotTag` and `poolLabel` fields for older iPhone clients. iPhone, widgets and Watch resolve structured codes in the local language first, map the legacy Chinese labels for `5h`, week, month, day, native, pool, numbered slots and `Claude & GPT` (centralized in `scripts/lint-strings.py`) when structured codes are absent and display raw strings only when neither matches. `CompanionSnapshot.demo` uses structured codes.
5. Enforcement and documentation (`scripts/lint-strings.py`, `docs/glossary.md`)
   - `scripts/lint-strings.py` fails when non-test Swift files under `Sources/` or `iOS/` contain Han characters in string literals (except an explicit exact-match allowlist for legacy snapshot compatibility) or when any `.xcstrings` entry lacks a `translated` localization for both `en` and `zh-Hans`.
   - `docs/glossary.md` is the single bilingual terminology reference. All English documentation uses its English UI terms without parentheticals, while `README.zh-CN.md` uses the Simplified Chinese terms.

## Consequences

- Mac users can switch between System, English and Simplified Chinese immediately without restarting, and existing Chinese users do not experience a sudden language switch on upgrade.
- Mixed-version Mac and iPhone pairs stay compatible without schema migration in CloudKit, at the cost of keeping a small centralized exact-match allowlist of legacy Chinese snapshot labels in `scripts/lint-strings.py`.
- Every new or changed UI string must be added to the target's String Catalog with both `en` and `zh-Hans` translations before CI passes.
