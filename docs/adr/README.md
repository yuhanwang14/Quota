# Architecture Decision Records

Each record explains one non-obvious design decision, with its context, decision, and consequences. The code contains no comments. To find out why a piece of code is written the way it is, look here first. New records take the next number and follow the format of the existing files.

| ADR | Decision |
| --- | --- |
| [0001](0001-read-only-data-access.md) | Read-only access to all data sources |
| [0002](0002-merge-models-across-pools.md) | Merge the same model across account pools and providers |
| [0003](0003-ocx-native-cost-with-daily-supplements.md) | Keep ocx native costs and supplement them per day per model |
| [0004](0004-codex-cutoff-at-display-time.md) | Split Codex native and ocx usage at display time with the same cutoff |
| [0005](0005-claude-code-daily-allocation.md) | Allocate Claude Code daily data by non-cached share |
| [0006](0006-no-code-comments.md) | No comments in code |
| [0007](0007-no-hint-text-in-ui.md) | No hint text in the UI |
| [0010](0010-price-catalog-overrides-and-cost-formula.md) | Price catalog override rules and the cache-write pricing formula |
| [0011](0011-usage-normalization-and-cost-reconciliation.md) | Usage normalization, cache accounting, and cost reconciliation rules |
| [0012](0012-redaction-and-data-source-safety.md) | Text redaction boundaries, tool discovery, and subprocess descriptor isolation |
| [0013](0013-history-scanning-caching-and-refresh-policy.md) | Local history scanning, cache migration, and refresh scheduling policy |
| [0014](0014-menubar-panel-and-detail-ui-decisions.md) | Menu bar icon, panel rendering, and UI statistics display rules |
| [0015](0015-detail-scroll-performance.md) | Detail page scroll performance |
| [0016](0016-menubar-styles-model-card-and-app-icon.md) | Menu bar styles, hover cards, and the app icon |
| [0017](0017-release-dmg-layout.md) | Release DMG layout and pinned packaging tools |
| [0018](0018-multiple-agy-accounts.md) | Quota and history for multiple agy accounts |
| [0019](0019-plan-tier-badges-and-agy-plan-files.md) | Plan tier badges, masked email names and agy plan files |
| [0020](0020-in-app-updates.md) | In-app automatic updates and release automation |
| [0021](0021-optional-data-sources.md) | Optional data sources, missing tool handling, and per-source toggles |
| [0022](0022-iphone-companion-cloudkit.md) | iPhone companion through the CloudKit private database |
| [0023](0023-iphone-cache-and-history.md) | iPhone account isolation, snapshot selection and chart dates |
| [0024](0024-apple-watch-summary.md) | Paired Apple Watch summary and invalidation |
| [0025](0025-widget-and-live-activity.md) | Desktop widgets, controls and Live Activities |
| [0026](0026-localization.md) | Bilingual localization and in-app language switching |
| [0027](0027-companion-model-ranking.md) | Compatible model lists and a bounded Apple Watch summary |
| [0028](0028-iphone-provider-art-and-previews.md) | Offline iPhone provider icons and isolated previews |
| [0029](0029-local-splash.md) | Native Splash accounting and local Qwen controls |
| [0030](0030-unified-splash-usage.md) | Read-only Splash discovery and unified model usage |
| [0031](0031-model-family-usage.md) | Model family totals, offline marks and quota sections |
| [0032](0032-extensible-family-totals.md) | Stable family ordering and compatible daily and Watch totals |
| [0033](0033-service-quotas.md) | Service and plan quotas independent of model usage |
| [0034](0034-sync-and-update-cancellation.md) | Cancel pending sync and update work and invalidate the phone relay on account changes |
| [0035](0035-usage-evidence.md) | Reconcile ranges, route identity, local usage and quota freshness |
| [0036](0036-cache-generations.md) | Commit quota readings without rewriting unchanged history |
| [0037](0037-verified-releases.md) | Verify protected releases and preserve installed apps during local builds |
| [0038](0038-family-usage-views.md) | Rank model families and show their share of the selected period |
| [0039](0039-request-completeness.md) | Carry request count completeness across devices |
| [0040](0040-usage-inspection.md) | Separate date inspection from period totals and layout selection |
| [0041](0041-local-client-usage.md) | Reconcile local client usage with proxy history |
| [0042](0042-local-calendar-reports.md) | Align usage with local calendar days across travel and daylight saving time |
| [0043](0043-usage-table-scrolling.md) | Keep long Mac usage tables responsive during expansion and scrolling |
| [0044](0044-claude-activity-days.md) | Count Claude Code activity separately from metered days |
| [0045](0045-mac-bar-labels.md) | Fit activity labels to the Mac chart plot |
| [0046](0046-usd-reference-rates.md) | Convert published model prices to USD using ECB reference rates |
