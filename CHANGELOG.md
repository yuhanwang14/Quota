# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.13.0] - 2027-01-02

### Added

- Quota recognises Ant Ling as a model family on Mac, iPhone and Apple Watch. Its icon and totals appear alongside other families when there is usage.
- API estimates now include recent Gemini, DeepSeek, Qwen, Kimi, GLM, MiniMax, MiMo, Step, Grok and Tencent Cloud models. The dated catalog covers 72 model IDs including serving aliases.
- The Mac converts Ling API list prices to USD using the [European Central Bank's reference rates](https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html). A conversion can trigger a read-only request for the public daily table. No usage data goes to the bank. Diagnostics shows the reference date. Without a recent rate, new tokens still count and their cost stays unpriced.

### Fixed

- Antigravity's `gemini-4-helium` and effort variants now count as Gemini Helium. Quota applies Gemini's dated cache-write prices only when the source reports writes.
- Local Qwen and named local runtimes no longer pick up a hosted price when an API model shares the name. OpenCodex estimates keep the amounts that the source already reported.

## [1.12.1] - 2027-01-02

### Fixed

- Daily and weekly bar charts in the Mac menu bar and detail window keep the peak visible and hide labels that would overlap other values, bars or the moving average. Hover over a bar to see its total.

## [1.12.0] - 2027-01-02

### Added

- The Claude Code report on Mac counts active days from the statistics archive, local history and optional claude-mem timestamps. Each day counts once. Days without usage measurements leave the token calendar, request counts and cost averages unchanged.

## [1.11.2] - 2027-01-02

### Fixed

- In Simplified Chinese, the Mac usage table now uses the same K, M and B units as the charts for token totals, input, output, cache reads and writes, and unpriced tokens. Hover over a total to see the exact count.

## [1.11.1] - 2026-12-31

### Fixed

- Long usage tables on the Mac open faster and scroll more smoothly after you choose Show All. Moving the pointer across rows updates only the highlights. The report keeps a single scrollbar and a stable height as rows appear.

## [1.11.0] - 2026-12-29

### Added

- The Mac usage table compares model IDs, token shares, API list prices, requests, input and output, output speed and cache hits. Expand a model to see its sources. Narrow windows keep additional metrics in a row menu.
- The English and Simplified Chinese guides show the current Mac, iPhone and Apple Watch interfaces with sample data.

### Fixed

- Today and longer reports follow the Mac’s calendar when an OpenCodex process still uses the previous time zone. Closed days are checked against a fresh range total. Cached usage is invalidated after travel.
- A large Codex session spanning the OpenCodex boundary can contribute its earlier events. The overview distinguishes incomplete session files from unreadable databases and only warns for affected periods.
- The current period loads independently of the initial history scan. Calendar charts handle daylight saving changes, and crossing time zones keeps Claude archive coverage stable.

### Changed

- Quota now uses the MIT + No Capture License (MITNC-1.1). Earlier releases retain their original licenses.

## [1.10.0] - 2026-12-25

### Added

- Quota reads recent Claude Code and Claude Desktop usage even when the statistics archive stops updating. It also discovers usage from OpenCode, Pi, VS Code and CC Switch on the Mac.
- Splash has a source page and an accounting switch. Local Qwen requests remain in the regular model totals. Quota checks OpenCodex history to recover dates for clock-only logs.
- Cursor shows conversation starts by month. Antigravity includes older conversation summaries and removes duplicates across installations.

### Changed

- The Mac calendar uses the same cell size as iPhone. Scroll or drag horizontally to see earlier weeks.
- Source pages use the names OpenCodex and Codex. Unused new clients stay hidden.

## [1.9.2] - 2026-12-24

### Changed

- The Mac and iPhone usage views keep period totals together. Use the menu beside Model families to switch between ranking, token share and cards.
- The iPhone chart shows daily and weekly readings inline. The selected bar stands out without a full-height outline. Larger text uses a single column.
- In the Mac panel, hover to preview a bar, click to pin it or use the arrow keys to inspect adjacent readings.

## [1.9.1] - 2026-12-24

### Added

- Quota can fill in missing costs for Claude Opus 5.6 and Sonnet 5.6 at Anthropic's standard API rates, including prompt caching. It keeps costs already reported by the provider.

### Fixed

- Local Qwen usage now shows $0.00 in both the model hover card and its Splash breakdown. Daily averages, charts and Apple Watch also omit the approximation mark for a known zero.

## [1.9.0] - 2026-12-23

### Added

- Compare model families on Mac, iPhone and Apple Watch. Ranking shows token counts and percentages by default. The title menu switches to a donut or cards and remembers the choice on each device.
- Open Usage Details from the Mac panel with the same period and family. Inspect activity by date with the keyboard or VoiceOver on Mac and select a day or week on iPhone.

### Changed

- Mac starts on the tab with available readings, keeps settings close at hand and shows the sources that need attention first. Reports adapt to narrow windows.
- iPhone puts the next sync action in the status card. Apple Watch adds clearer window labels and direct links to today's families.
- Widgets and Live Activities adapt to space, text size and the age of each reading. The Dynamic Island prioritises the tightest available quota when space is limited.

### Fixed

- A missing API request count no longer appears as zero. Reports distinguish known requests from complete totals, including when Claude Code's statistics cache contributes tokens.
- A single day of history shows its date and totals. Switching periods no longer carries an unrelated chart selection into the new report.

## [1.8.0] - 2026-12-20

### Changed

- A local source build stays in `build/Quota.app`. Installing over a current app requires explicit confirmation via `--install --replace`. The installer verifies the copy and rolls back a failed replacement.
- Mac verification now runs separately from signing. Releases check the main commit before a new build and before publication, and use pinned Actions and hash-checked DMG tooling.
- TestFlight exports check that the iPhone, Watch and widget bundles use the same release version and build number.
- Both READMEs now explain how to obtain the iPhone and Watch apps. A checked [data inventory](https://github.com/yuhanwang14/Quota/blob/v1.8.0/docs/companion-data.md) documents what sync, widgets and Live Activities can display.

### Companion update

- Includes the usage, quota freshness, account selection and sync fixes from the 1.7 series. Install the current Mac version to publish the updated summary.

## [1.7.3] - 2026-12-20

### Fixed

- **Frequent quota refresh.** Quota saves changing account readings separately from large histories. Existing single-file caches migrate automatically.
- **Stars and alerts.** Editing stars keeps hidden account choices. A reference window cannot raise an active quota warning. Only native Gemini pools feed the Gemini ring.
- **Date controls.** Cursor's lifetime activity no longer has an ineffective date picker. Empty rolling charts no longer show expired bars.

## [1.7.2] - 2026-12-20

### Fixed

- **Usage on first open.** Short ranges include Claude Code and eligible native Codex history. Re-enabling OpenCodex refreshes the selected detail filter.
- **Quota age.** The oldest visible source determines freshness across devices. Partial credit responses keep both valid balances and percentages.
- **Model attribution.** Preserve verified route resolutions when the date changes. Keep ambiguous routes separate and count local Splash requests once, even when daily proxy rows are missing.
- **Cost estimates.** Equivalent model spellings share daily coverage. Cached estimates are recalculated and ambiguous pool totals no longer receive duplicate charges.

## [1.7.1] - 2026-12-20

### Fixed

- **Sync controls.** Turning off iPhone sync now cancels a pending Mac upload before its next write. Deleting iCloud data waits for outstanding work to finish.
- **Account changes.** iPhone clears the pending Apple Watch summary, widgets and Live Activity as soon as it detects an account change, including while offline.
- **Update preferences.** Turning off automatic checks or automatic installation cancels pending automatic downloads. Manual checks remain available.

## [1.7.0] - 2026-12-20

### Added

- **Quota by service on Mac and iPhone.** Cursor, OpenCode Go, DeepSeek and other services get their own sections when OpenCodex reports allowances, money or credits. The service mark, account and plan stay together. See [supported readings](https://github.com/yuhanwang14/Quota/blob/v1.7.0/docs/quota-services.md).
- **More precise allowances.** Read multiple time windows, first-party and API sublimits, currency balances, credits and expiration dates in their original units.

### Changed

- **Usage stays with the model.** A Claude request through Cursor counts once toward Claude. A DeepSeek request through OpenCode Go counts toward DeepSeek. The Mac provider breakdown still shows traffic by service.

### Fixed

- Accounts without readings no longer crowd actual limits out of iPhone sync. Reference-only rows and failed reads stay out of active quota calculations. Starring Antigravity's shared Claude and GPT pool no longer changes the Gemini ring.
- Recognise additional provider-qualified model IDs, Kimi short names and Umans aliases while retaining the original route for pricing.

## [1.6.1] - 2026-12-20

### Added

- **DeepSeek and 15 more model families.** Quota recognises DeepSeek, Doubao, MiMo, StepFun, Hunyuan, ERNIE, LongCat, Mistral, Llama, Gemma, Sonar, Cohere, Nova, Phi, Nemotron and Granite from existing usage records. Each has an offline logo, chart colour and breakdown. No extra setup is needed.

### Changed

- Usage now starts with Claude, GPT and Gemini, followed by Grok, DeepSeek and Qwen. Only families with tokens in the selected period take up space. The three quota rings and cost calculations stay the same.
- Family tiles and legends adapt to small screens and larger text. On Apple Watch, tap the row of logos to see every active family, including those beyond the first row.
- Older companions can still read the new totals. They group unfamiliar families under Other.

## [1.6.0] - 2026-12-20

### Added

- **Usage by model family.** Qwen, Zhipu GLM, Kimi, MiniMax and Grok now have offline logos, colours and token totals alongside Claude, GPT and Gemini. Select a family to filter models on Mac or open its breakdown on iPhone. Tap the icons on the Apple Watch Models page for today's totals across all families.
- **Provider sections.** Supported accounts appear under their own headings on Mac and iPhone. The three main quota rings still show Claude, GPT and Gemini.

### Changed

- Local and hosted Qwen share one usage category and retain separate cost estimates. The local model remains free. Family totals include models below the ranking cutoff, even on Apple Watch.

## [1.5.1] - 2026-12-20

### Changed

- **One usage view.** Qwen4 35B joins the standard chart legend and model ranking across Mac, iPhone and Apple Watch. Quota screens focus on account limits. The watch returns to three pages.
- **Read-only local discovery.** Splash handles idle weight release and reload. Quota no longer starts, stops or probes the service, or sends remote commands. Existing launch settings stay unchanged.

### Fixed

- Native Qwen requests now keep their family colour in daily and weekly charts. The preview includes those tokens in its totals and ranks them with other models.

## [1.5.0] - 2026-12-20

### Added

- **Local Qwen controls.** Quota detects the supported Qwen4 35B service on Mac. Switch it on or off in the menu bar, on iPhone or on the paired Apple Watch. Control uses private iCloud sync, expires after one minute and respects a busy service. The Mac can disable remote control independently.
- **Native Splash usage.** Track completed requests, input, output, cache reads and output speed across clients including Pi Agent. Filter the Mac overview by Splash. Local inference adds $0 in API fees. Devices without the service keep their existing layout.

### Changed

- **iPhone quota and settings.** Codex, Claude and Antigravity have recognizable icons beside their account lists. The iCloud card stays at the top of Settings. Devices groups the connection guide and paired watch status. General holds Live Activities and Language.
- **iPhone sync.** Removed Sample Data from Settings and empty states. Widgets wait for an account check when upgrading from sample mode. Apple Watch ignores earlier sample readings.

## [1.4.0] - 2026-12-17

### Added

- **iPhone model breakdown.** Usage shows the five busiest models by tokens for each time range. Tap the combined row to see the rest. It shows their request count, tokens and estimated cost even when collapsed.
- **Apple Watch pages.** Swipe or turn the Digital Crown to move between Quota, Usage and Models. Open a reading to compare five-hour and weekly quotas, split input and output tokens, or see today's top five models and the remaining total.

### Changed

- **Mac sync.** The Mac now sends up to 512 model rows per time range to your private iCloud database. Earlier iPhone builds continue to read the first 30 rows. Update the Mac and let it sync once to see the extended list on iPhone.

## [1.3.3] - 2026-12-17

### Fixed

- **Heatmap month labels.** When the one-year window starts late in a month, that partial month no longer hides the label of the next full month. The detail window and the panel's All Time heatmap now show January instead of skipping from December to February.
- **Codex time zone after travel.** After Quota launches in a new time zone and regroups Codex history by day, the cache records the new time zone, so the next launch does not regroup it again.

### Changed

- **Quota widget freshness.** Quota widgets on Mac and iPhone hide the update time while the data is fresh. When the data is stale they show a clock with the age and dim, like the usage widgets. On a stale small widget the quota alert moves below the rings so the age fits.

## [1.3.2] - 2026-12-16

### Fixed

- **Antigravity quota timeouts.** agy 1.5.32 waits for a profile picture download before it prints usage, which takes about 12 seconds when that download stalls and hit Quota's 12-second limit on every poll. agy quota polls now allow 30 seconds, and forced ocx account refreshes allow 30 seconds instead of 20.

## [1.3.1] - 2026-12-15

### Fixed

- **Unclassified accounts on iPhone.** Accounts from an unknown provider show Unclassified in English on iPhone and in widgets even when they carry a plan badge or share a name with another account. The medium quota widget shows account names in the widget language.

## [1.3.0] - 2026-12-15

### Added

- **English interface.** Quota for Mac, the iPhone app, widgets, Control Center controls, the Live Activity and Apple Watch are available in English and Simplified Chinese. On Mac, choose System, English or 简体中文 under Settings → System → Language. The change applies at once to the menu bar, panel, hover cards, detail window, menus and desktop widgets. Existing Mac installs keep Simplified Chinese. New installs follow the system language and fall back to English.
- **iPhone language.** The iPhone app uses its per-app language in the Settings app, and its own settings page has a Language row that opens it. Widgets and the Live Activity follow the app language, and Apple Watch follows the iPhone.
- **Glossary.** [docs/glossary.md](docs/glossary.md) lists every interface term in both languages.

### Changed

- **iPhone summary.** Window, slot and pool names and generated labels sync as language-neutral kinds, so a Mac and an iPhone set to different languages each show their own. Older iPhone builds keep reading the existing labels.
- **Dates and numbers.** Months, dates, relative times and counts follow the app language instead of the system language. Tokens still use K, M and B, and amounts stay in US dollars.
- **Docs.** English docs use the English interface names, and README.zh-CN.md mirrors README.md.
- **Builds.** SwiftPM builds and tests use the Swift Build backend everywhere, and CI packages the app on every push.

## [1.2.2] - 2026-12-15

### Fixed

- **Freshness of the iPhone summary and widgets.** Quota and usage each carry their own update time, and the usage time is the oldest of the sources it combines, so one source that keeps failing is no longer hidden by other sources or the 15-minute heartbeat. The iPhone, widgets and Apple Watch judge staleness by the time of the metric they show, and decide whether usage belongs to today by the day the summary was generated. The medium usage widget now dims and shows its age when stale, like the small and large sizes.
- **History marked stale while unchanged.** When Codex, Claude Code, Antigravity or Cursor history files have not changed, the check counts as a successful refresh, so these sources are no longer shown as stale after 30 minutes.
- **Tool detection.** A detection that keeps being superseded no longer reports ocx or agy as not installed, and joining a probe that was just cancelled starts a new one.
- **ocx cost supplements.** Daily usage without an input and output breakdown now supplements the full missing amount. Derived cost caches are recalculated once after the update.

### Changed

- **Less idle work.** Readings whose only change is the collection time no longer rebuild the iPhone summary, the widget data or the panel.
- **Faster launch.** The cache is decoded off the main thread and Codex history is aggregated once at launch.
- **Updater.** The app signature is verified at launch, after a download and before installing, instead of on every scheduled check.
- **Antigravity accounts.** Plan lookups reuse the account list from the same refresh.
- **Release workflow.** Releases run the same checks as CI. A release counts as published only when both the DMG and its checksum are fully uploaded. An interrupted release resumes on the same commit without replacing existing files, a draft from another commit or an invalid checksum stops the run, and an older version never becomes the latest release.

## [1.2.1] - 2026-12-15

### Fixed

- **Codex usage after turning off ocx.** Turning off ocx clears the Codex and ocx cutoff and rescans Codex threads without it, so Codex usage after the old cutoff is no longer missing. Until ocx returns its full history and a new cutoff, days that both sources report count once.
- **Overlap without a cutoff.** When no cutoff can be resolved, Codex and ocx are compared day by day. Only days that both sources report count once, and days that only one source reports are kept.
- **Late results from disabled sources.** Results that arrive after a source was turned off, or after it was turned off and on again, are discarded instead of being written back into the snapshot. Turning a source off clears its snapshot and cutoff before any other work.
- **Codex history after partial reads.** When some rollout files time out or exceed the size limit, totals are rebuilt file by file. Files read successfully use the new result, failed files keep their previous result only if path digest, size and modification time all match, and files that no longer exist are dropped, so totals no longer shrink after a partial read.
- **Codex cutoff date.** The cutoff uses the earliest valid date in the thread table instead of the first row.
- **Tool detection.** Concurrent detections of the same tool share one probe, and a probe that was superseded by a newer one can no longer mark ocx or agy as not installed.
- **ocx cost supplements.** Duplicate rows for the same provider and model share one daily supplement instead of each claiming it, the same daily usage is supplemented once, and DeepSeek actual spend prefers the range amount over daily amounts so it is not counted twice. Derived cost caches are recalculated once after the update.
- **Overflow.** Splitting very large token counts across duplicate rows no longer crashes.
- **iPhone today after midnight.** The iPhone usage page shows today from the current day in the Mac's time zone and refreshes at midnight, so it no longer shows yesterday's usage as today.

## [1.2.0] - 2026-12-15

### Added

- **Dual-layer rings.** Each family's ring shows the 5-hour window as an outer ring of ticks and the weekly window as an inner arc in the same colour. The centre number and the alert follow the tighter of the two. A family falls back to a single ring when it has only one window, when its 5-hour window is locked, or when another window such as a monthly one is tighter. Dual rings appear on the Mac panel, the iPhone quota page, the medium and large quota widgets, and the expanded Dynamic Island and Lock Screen Live Activity. Small widgets, widgets with account lists, Lock Screen accessory widgets, the compact Dynamic Island and Apple Watch keep a single ring.
- **`双层圆环` menu bar style.** A new menu bar style draws the three families as 20 pt dual-layer rings with the tighter value in the centre. The existing styles are unchanged.

### Changed

- **Hover card and VoiceOver.** The menu bar hover card and the menu bar VoiceOver label list the 5-hour and weekly values for each family, or name the window that limits a single ring, such as `周 41%` or `月 5%`.
- **iPhone summary.** `CompanionRing` gains optional 5-hour and weekly fractions. Older iPhone builds ignore them.

## [1.1.6] - 2026-12-15

### Security

- **No local paths in caches.** History file stamps now store a SHA-256 digest of the path instead of the path itself, so `snapshot.json` no longer contains the macOS user name. Older caches are cleaned on load and re-read once. Modification times keep sub-second precision across restarts, so unchanged files are not read again.
- **Disabled sources leave nothing behind.** Turning off Codex or Antigravity clears their per-file history caches, and those caches are neither saved nor loaded while the source is off.
- **History files are read in place.** Claude Code, Codex and Cursor history is read only from regular files inside each app's own directory. Symbolic links and other file types below that directory are refused, and the directory itself may still be a symbolic link. SQLite files are checked without opening a separate descriptor, and their `-wal`, `-shm` and `-journal` files must be absent or regular files. `scripts/audit-readonly.sh` checks the new file guard.

### Fixed

- **Plan multipliers.** Out-of-range or non-finite capacity multipliers fall back to the default instead of crashing.

## [1.1.5] - 2026-12-15

### Fixed

- **Hover cards.** Hover cards in the menu bar, panel and detail window use the native popover material with the system window shadow. The custom shadow no longer shows through the card as a grey haze, and the blurred frame around the card is gone. A hairline border adapts to light and dark appearance and thickens with Increase Contrast. The menu bar card title is now `AI 额度剩余` or `AI 额度已用`.

## [1.1.4] - 2026-12-15

### Fixed

- **Update checks after a failure.** A failed update check, for example right after the Mac wakes before the network is back, now retries after the 30-minute floor. Only a successful check starts the 6-hour interval, so a new release no longer waits half a day after one failed attempt. A failed download or verification also retries after 30 minutes.

## [1.1.3] - 2026-12-14

### Added

- **iPhone sync.** Official builds signed with the iCloud entitlement publish an allow-listed summary (rings, alert level, masked accounts with plan badges and windows, and usage for today, 7 days, 30 days and all time) to the user's own CloudKit private database for the Quota iPhone app and widgets. The payload is stored in an encrypted field, one record per Mac. Publishing waits 60 seconds after a change, goes out at once when the alert level rises, sends a heartbeat every 15 minutes, skips unchanged payloads and honours CloudKit retry-after. While sync is on, usage for the four ranges refreshes every 5 minutes, pausing during sleep and Low Power Mode. Settings adds `同步到 iPhone` with the `自动同步` switch (on by default), a status line and `删除云端数据`. Local ad-hoc builds show `本地构建，无法同步` and never touch CloudKit.
- **Optional CloudKit signing.** `scripts/build-app.sh`, `scripts/release.sh` and the release workflow embed a Developer ID provisioning profile and sign with `Assets/QuotaCloudKit.entitlements` when `QUOTA_PROVISIONING_PROFILE` or the `MAC_PROVISIONING_PROFILE_BASE64` secret is set, and sign as before otherwise. `build-app.sh` refuses a profile together with the ad-hoc identity.
- **Desktop widgets.** Profile-signed builds embed a WidgetKit extension with `剩余额度` and `用量趋势` widgets in small, medium and large sizes. The usage widget shows the token total, a seven-day stacked chart by model family with today marked, requests and cache hit rate. The app writes the widget summary to a team app group at most once a minute. The summary holds the three family gauges, today and 7-day totals and seven days of family totals, and leaves out account names, model rows and costs. Control Center adds `用量周期` to switch the usage widget between today and 7 days and `隐藏小组件数据` to hide widget readings. Tapping a widget opens the matching panel tab.
- **Companion apps.** The iPhone app, its Home Screen and Lock Screen widgets, a Live Activity and a paired Apple Watch app read the summary that the Mac publishes. They are available through internal TestFlight only.

### Changed

- **Panel instruments.** The quota tab opens with Claude, GPT and Gemini dials that follow the display direction, and today's summary leads with the token count. Account bars use the family colours. The usage tab shows the token total first, followed by requests, cost and cache hit rate.
- **Network boundary.** `Sources/Quota/Sync/CompanionCloudSync.swift` is the only file that may import CloudKit, enforced by `scripts/audit-readonly.sh`. The updater keeps its read-only HTTPS GET boundary.
- **Shared alert thresholds.** The 5 % and 20 % remaining thresholds behind the menu bar alert dot now live in `MenuBarAlertLevel(remainingFraction:)`, which the iPhone summary also uses.

### Fixed

- **Transient quota failures.** A failed ocx or agy quota poll no longer shows a warning while the cached reading is still within its stale limit. Failed quota polls retry after the poll interval and double up to 15 minutes, instead of starting at 60 seconds. Intervals double in Low Power Mode or while the screen sleeps. Network outages show `网络不可用` instead of `命令异常`.

## [1.1.2] - 2026-12-12

### Added

- **GPT-6.3 Astra pricing.** API-equivalent cost for `gpt-6.3-astra`, released 2026-12-11, at OpenAI's list prices (the same as GPT-6.2 Astra, with long-context rates above 272K input tokens).

## [1.1.1] - 2026-12-10

### Changed

- **Release retries.** The release workflow runs on every push to `main` and publishes whenever the tag for the current `VERSION` is missing, so a failed release is retried by the next push.
- **Swift 6.3 builds.** The app entry point lives in `QuotaEntrypoint.swift`, so `@main` compiles with the Swift 6.3 toolchain on GitHub's `macos-26` runners.
- **Signing in CI.** The temporary CI keychain grants the Developer ID key to `codesign` only.

## [1.1.0] - 2026-12-10

### Added

- **In-app automatic updates.** Checks GitHub Releases (`yuhanwang14/Quota`) 60 seconds after launch and every 6 hours, downloads and verifies DMG SHA-256 checksums, validates Developer ID signatures (`H757XFW8A9`), atomically replaces eligible app bundles, and relaunches when the panel and detail window are closed. Settings adds an `更新` section and the panel more menu adds `检查更新…`.
- **Extra `agy` accounts.** Discovers extra Google accounts kept under `~/.agy-accounts/accounts/<name>/home` without following symbolic links, queries up to 4 `agy` processes concurrently with per-account failure isolation, and merges their conversation summaries and per-step token history into Antigravity.
- **Plan tier badges and Antigravity plan detection.** Displays plan capsules beside account names and reads `~/.agy-accounts/state/plans/<account>.json` via `AgyPlanFile` (`O_NOFOLLOW`, 4 KB limit) so Gemini pools on Google AI Ultra accounts count with a 20x multiplier.
- **Automatic releases in CI.** Adds `.github/workflows/ci.yml` for builds, tests, read-only audits, and comment checks, plus `.github/workflows/release.yml` and notary API key environment variables in `scripts/release.sh` for automated signing, notarization, tagging, and release publishing.
- **Optional data sources and source toggles.** Hides not-installed sources without error banners, re-detects tools on later refreshes, adds `数据来源` toggles in settings (`UserPreferences.disabledSources`) that stop all subprocesses and file reads and drop cached data immediately, and shows calm empty states when no quota source is active.

### Changed

- **DMG installer window.** Packages releases with pinned `dmgbuild` (`2.0.0`) via `uvx`, adding a custom light gradient background with a drag arrow, fixed icon positions, an Applications shortcut, and the Quota volume icon.
- **Masked email account names.** Names non-API-key `ocx` accounts and `agy` pools by the masked local part of their email instead of custom `ocx` labels, moves `agy` pool labels to the disambiguator, and falls back to `agy` or the account name when no plan file exists.
- **Symlink-safe history reads.** Tightens `ReadOnlySQLite` containment checks and level-by-level `O_NOFOLLOW` traversal across extra `agy` conversation databases and plan files, rejecting symbolic links before SQLite opens them.
- **Read-only networking boundary and docs.** Permits `UpdateNetworkClient` as the sole exception to zero networking enforced by `scripts/audit-readonly.sh`, and removes the Gatekeeper "Open Anyway" note now that release DMGs are notarized and stapled.

## [1.0.0] - 2026-12-08

### Added

- **Menu bar styles.** Three selectable styles in settings with live previews from current data: provider rings with the average, rings with each provider's percentage inside, and the segmented logo gauge with today's token total. A coloured dot highlights accounts close to their limit, and Liquid Glass hover cards follow the cursor.
- **Plan-weighted quota.** Menu bar percentages for Claude, GPT and Gemini are weighted by plan capacity per quota window across starred accounts, with per-account multiplier overrides in settings.
- **Quota panel.** Liquid Glass drop-down panel listing every account's 5-hour, weekly and monthly quota windows and reset times, grouped by Codex, Claude, Antigravity and others under a one-line summary of today's requests, tokens and cost.
- **Usage panel.** Usage tab covering today, 7 days, 30 days (with a 7-day average) and all time (a GitHub-style activity calendar that switches to weekly bars with a 4-week average), with totals labelled on bars and per-source model hover cards.
- **Detail window.** Overview page with metric cards, a stats strip, daily activity and sortable, searchable breakdowns by model, provider, account pool and app, merging the same model across pools and providers. Includes per-source pages on the same template, data source diagnostics and settings with launch at login.
- **opencodex (`ocx`) data source.** Quota from `ocx account list --quota --json` (and `--refresh` on explicit deep refresh) and usage across all, codex, claude and grok surfaces from `ocx usage`.
- **Antigravity (`agy`) data source.** Quota from `agy usage --json`, conversation summaries, and per-step token counts and output speed from local protobuf conversation databases.
- **Native Codex data source.** Thread metadata from `~/.codex/state_*.sqlite` and token events from `.jsonl` and zstd-compressed `.jsonl.zst` rollout logs, split at the `ocx` history cutoff to prevent double counting.
- **Claude Code data source.** Model totals, activity counts and hour distribution from `~/.claude/stats-cache.json`, with daily cache tokens and costs allocated proportionally by non-cached daily tokens.
- **Grok Build (Cursor) data source.** Composer record counts from Cursor's `state.vscdb` and AI code tracking row counts from `ai-code-tracking.db`.
- **Cost estimates at API list prices.** API-equivalent pricing with effective dates, cache read and write rates, long-context tiers, `ocx` daily per-model cost supplements, DeepSeek actual spend from `ocx`, and unpriced and free model handling.
- **Read-only guarantees.** Zero network calls from the app, allow-listed subprocesses only, read-only SQLite access without copying databases, no credential file reads, and redaction of emails, keys and local paths through `TextSanitizer`.

[1.13.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.13.0
[1.12.1]: https://github.com/yuhanwang14/Quota/releases/tag/v1.12.1
[1.12.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.12.0
[1.11.2]: https://github.com/yuhanwang14/Quota/releases/tag/v1.11.2
[1.11.1]: https://github.com/yuhanwang14/Quota/releases/tag/v1.11.1
[1.11.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.11.0
[1.10.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.10.0
[1.9.2]: https://github.com/yuhanwang14/Quota/releases/tag/v1.9.2
[1.9.1]: https://github.com/yuhanwang14/Quota/releases/tag/v1.9.1
[1.9.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.9.0
[1.8.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.8.0
[1.7.3]: https://github.com/yuhanwang14/Quota/releases/tag/v1.7.3
[1.7.2]: https://github.com/yuhanwang14/Quota/releases/tag/v1.7.2
[1.7.1]: https://github.com/yuhanwang14/Quota/releases/tag/v1.7.1
[1.7.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.7.0
[1.6.1]: https://github.com/yuhanwang14/Quota/releases/tag/v1.6.1
[1.6.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.6.0
[1.5.1]: https://github.com/yuhanwang14/Quota/releases/tag/v1.5.1
[1.5.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.5.0
[1.4.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.4.0
[1.3.3]: https://github.com/yuhanwang14/Quota/releases/tag/v1.3.3
[1.3.2]: https://github.com/yuhanwang14/Quota/releases/tag/v1.3.2
[1.3.1]: https://github.com/yuhanwang14/Quota/releases/tag/v1.3.1
[1.3.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.3.0
[1.2.2]: https://github.com/yuhanwang14/Quota/releases/tag/v1.2.2
[1.2.1]: https://github.com/yuhanwang14/Quota/releases/tag/v1.2.1
[1.2.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.2.0
[1.1.6]: https://github.com/yuhanwang14/Quota/releases/tag/v1.1.6
[1.1.5]: https://github.com/yuhanwang14/Quota/releases/tag/v1.1.5
[1.1.4]: https://github.com/yuhanwang14/Quota/releases/tag/v1.1.4
[1.1.3]: https://github.com/yuhanwang14/Quota/releases/tag/v1.1.3
[1.1.2]: https://github.com/yuhanwang14/Quota/releases/tag/v1.1.2
[1.1.1]: https://github.com/yuhanwang14/Quota/releases/tag/v1.1.1
[1.1.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.1.0
[1.0.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.0.0
