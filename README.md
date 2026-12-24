<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/quota-lockup-dark.png">
    <img src="docs/assets/quota-lockup.png" alt="Quota" width="300">
  </picture>
</p>

<p align="center">
  Read-only macOS menu bar app that shows the quota, token usage and API-equivalent cost of every AI coding tool you use in one place.
</p>

<p align="center">
  <img alt="macOS 26" src="https://img.shields.io/badge/macOS-26-17191C?style=flat-square">
  <img alt="Swift 6.2" src="https://img.shields.io/badge/Swift-6.2-F05138?style=flat-square">
  <a href="LICENSE"><img alt="MIT licence" src="https://img.shields.io/badge/licence-MIT-1768E5?style=flat-square"></a>
  <img alt="Read-only data access" src="https://img.shields.io/badge/data%20access-read--only-2F7D4C?style=flat-square">
</p>

<p align="center">
  <a href="#install"><b>Install</b></a> ·
  <a href="docs/README.md"><b>Docs</b></a> ·
  <a href="CONTRIBUTING.md"><b>Contributing</b></a> ·
  <a href="README.zh-CN.md"><b>简体中文</b></a>
</p>

<p align="center">
  <img src="docs/assets/overview.png" alt="The three menu bar styles beside the hover card for Claude Opus 5.5, with total tokens, API-equivalent cost, requests and a per-source breakdown" width="100%">
</p>

<p align="center"><sub>Screenshots show example data.</sub></p>

Quota combines account limits with usage from local tools, including OpenCodex, Codex, Claude Code, Antigravity and Splash. It is a personal project, provided as is.

## Features

- **Menu bar.** Remaining quota for Claude, GPT and Gemini across your starred accounts, weighted by plan capacity (a Claude Max account counts as five Pro accounts, and an Antigravity Google AI Ultra account counts as 20 Pro accounts for Gemini while Pro counts as one). Four styles: provider rings with the average, rings with each provider's percentage inside, dual rings showing five-hour and weekly windows with the bottleneck percentage inside, or the segmented logo gauge with today's token total. A coloured dot appears when an account is close to its limit.
- **Panel.** Open the menu bar icon to check quota by service or usage for today, 7 days, 30 days or all time. Account names are masked. Choose **Usage Details** to keep your period and model family in the larger report. Find **Settings** and **Check for Updates** in the `…` menu.
- **Detail window.** Search and sort models, providers, account pools and apps. Choose **Models → Families** to compare families. The 7-day and 30-day reports open with bars and all time opens with a calendar. The panel shows about six months at a time. Scroll horizontally or drag the calendar to see older weeks. Select a date for its totals. If a source has tokens but lacks an API request count, the report shows **Known requests** for a partial count or a dash for an unavailable count. [How Quota counts usage](docs/data-sources.md#claude-code)
- **Merged models.** The same model is merged across account pools and providers, for example Claude Opus 5.5 used through two Anthropic pools. Tokens use K, M and B.
- **Hover cards.** Every tooltip is a Liquid Glass card that follows the cursor. Model rows open a card with a per-source breakdown of requests, tokens and cost.
- **Languages.** English and Simplified Chinese. Switch in Settings on Mac, or use the system per-app language setting on iPhone.
- **Automatic updates.** Official notarized releases check GitHub Releases automatically, verify SHA-256 checksums and Developer ID signatures, and install updates in the background once the panel and detail window are closed.
- **iPhone companion.** The Mac publishes an encrypted summary to your own iCloud so the Quota iPhone app and its widgets can show the same rings, accounts and usage. See [iPhone](#iphone).
- **[Quota by service.](docs/quota-services.md)** Each subscription or API provider gets its own section on Mac and iPhone when it reports a limit, balance or credits. For example, a Claude request through Cursor adds tokens to Claude and leaves the monthly limit under Cursor. OpenCode Go can report five-hour, weekly and monthly limits. Quota keeps currency balances separate from API cost estimates.
- **Inspect a day.** Hover over a bar in the Mac panel to preview its total. Click to keep it selected. On iPhone, tap a bar or open **Daily Breakdown** below the chart. The summary and family ranking still cover the whole period.
- **Usage by family.** Quota recognises [24 model families](docs/design-system.md#model-families) by model ID. When there is more than one, the ranking shows token counts and percentages. Use the menu next to **Model families** to switch to **Token share** or **Family cards**. Each device remembers the choice. Select a family to filter Mac models or open its iPhone details. The three quota rings stay on Claude, GPT and Gemini.
- **Local Qwen.** On a Mac with the supported [Splash installation](docs/data-sources.md#splash), Qwen4 35B joins the same usage totals, charts and model rankings. Direct requests from Pi Agent count too.

## Install

Requirements: macOS 26 on Apple silicon (the build is arm64 only), and Homebrew `zstd` for compressed Codex logs. Quota finds `ocx` and `agy` automatically once they are installed.

Download `Quota-<version>.dmg` from the [latest release](https://github.com/yuhanwang14/Quota/releases/latest). Open the DMG, drag Quota into Applications, then open Quota. Later versions download, verify and install themselves automatically when enabled in settings.

Launch at login requires the app to be in /Applications and is turned on in settings. ⌘, opens the settings page of the detail window.

## Widgets and controls

On a Mac with the signed widget build or an iPhone, edit widgets and search for **Quota**. Choose **Remaining Quota** for the three gauges or **Usage Trend** for tokens, requests, cache hit rate and the seven-day chart. The large quota widget links to both screens. iPhone also supports circular, rectangular and inline Lock Screen widgets.

Add **Usage Period** and **Hide Widget Data** in Control Center on either device. They switch the usage widget between today and seven days and hide widget readings on this device. On iPhone, **View Usage** opens today's report directly.

For a Live Activity, open **Settings → Live Activities → Start** on iPhone after the first sync. Touch and hold the Dynamic Island to expand it, or view it on the Lock Screen. Tap the stop button to end the session. Readings update when the phone syncs. A clock indicates stale data. The widget privacy switch is separate from the Live Activity. See [ADR 0025](docs/adr/0025-widget-and-live-activity.md).

## iPhone

**Access is currently by TestFlight invitation.** On an iPhone running iOS 26 or later, install [TestFlight](https://apps.apple.com/app/testflight/id899247664), open your invitation and install Quota. There is no public beta link. Use the same iCloud account on the phone and Mac. The Mac runs independently without either companion.

Open **Settings** to check the last Mac update or tap **Sync Now**. **Devices → Connection Guide** walks you through setup on Mac, iPhone and Apple Watch. After syncing, tap a provider heading in **Quota** to expand or collapse its accounts.

The Quota iPhone app and its widgets read a summary that the Mac publishes. It covers the menu bar's Claude, GPT and Gemini rings and alert level, each account's windows with reset times, plan badges and stars, and usage for today, 7 days, 30 days and all time with daily totals by model family and the top models.

On the iPhone, open Usage → All for the daily heatmap. Tap a day to see its token total or switch to weekly bars with a four-week average. The 30-day chart includes a seven-day average. Charts show up to 400 days of detail. The all-time total covers the entire history.

Each range shows the five models with the most tokens. The next row adds up requests, tokens and available cost estimates for the remaining models. Tap it to expand or collapse the list. Unclassified usage stays separate. To see more than 30 rows, update Quota for Mac to 1.4.0 or later and let it sync once.

Official releases with the iCloud profile sync to iPhone by default. Each Mac writes one small record to the private CloudKit database of your own iCloud account, and the iPhone reads it from there. Quota has no server of its own. CloudKit encrypts the summary on the Mac with keys from your iCloud Keychain before upload.

Accounts appear under the masked email names the panel shows, such as o***e. Where the panel tells accounts apart by part of an account id or a local account folder name, the iPhone shows the plan or provider with a short code derived from a hash instead. Emails, API keys, local paths and conversation content never leave the Mac, and sources you turned off in settings are left out.

To stop publishing, turn off **Automatic Sync** in **Settings → Sync to iPhone** on Mac. To remove just this Mac’s cloud record, choose **Delete This Mac’s iCloud Snapshot…** and confirm **Turn Off Sync and Delete**. Automatic sync stays off even if deletion fails. An ad hoc build has no CloudKit access. See the [companion data inventory](docs/companion-data.md) for the fields sent to each device.

## Apple Watch

The Watch app comes with the iPhone TestFlight build. On a paired Apple Watch running watchOS 26 or later, check automatic app installation or open the Watch app on iPhone and install Quota under **Available Apps**. Open Quota on iPhone once to send the first summary. Swipe vertically or turn the Digital Crown to move between three pages.

- **Quota** shows remaining Claude, GPT and Gemini quotas. Tap a row with a chevron to compare its five-hour and weekly windows.
- **Usage** shows today's tokens, requests, cache hit rate and estimated cost. Tap the token total for input and output counts.
- **Models** previews today's three busiest models. Tap the list for the top five, available request counts and the remaining token total. **By family** includes every model used today.

The phone sends a compact summary without account names or history. Watch updates can arrive later than phone updates. See [watch sync](docs/adr/0024-apple-watch-summary.md).

## Data sources

| Source | Quota | Usage |
| --- | --- | --- |
| OpenCodex | `ocx account list --quota --json` | `ocx usage --range … --json` |
| Antigravity | `agy usage --json` | Local step records and conversation history across current and older installations |
| Codex | Via OpenCodex | Thread database and rollout logs before the start of OpenCodex history |
| Claude Code | Via OpenCodex | Statistics archive and newer project and subagent usage |
| Claude Desktop | — | Assistant messages marked with the desktop entry point |
| Cursor | Via OpenCodex | Composer creation dates and activity counts |
| [Splash](docs/data-sources.md#splash) | — | Qwen completion logs, including direct Pi requests |
| OpenCode | — | Assistant token counters in the local message database |
| Pi | — | Session usage records |
| VS Code | — | Chat sessions that include per-model token totals |
| CC Switch | — | Successful requests logged by the proxy |

Extra agy accounts that a separate launcher keeps signed in under `~/.agy-accounts` appear as their own Antigravity accounts, and their history merges into Antigravity.

Signed-in accounts are named by the masked local part of their email, and each plan shows as a badge. For agy, the same launcher records each account's plan and masked email under `~/.agy-accounts/state/plans`, and Gemini quota is weighted by plan (Ultra counts as 20 Pro accounts, Pro counts as 1).

[docs/data-sources.md](docs/data-sources.md) describes which fields each source reads, how records are deduplicated and how double counting across sources is avoided.

Quota hides missing sources. The new client pages appear when Quota finds usage. Turn a source off in **Settings → Data Sources**. The Splash switch controls accounting only. Splash manages the model’s lifetime.

## Cost estimates

Amounts are API-equivalent costs that show the scale of usage. Subscriptions are billed separately. Prices come from each provider's official pricing pages and apply the price in force on the day of use, cache reads and writes, and long-context tiers. The price table includes Claude Opus 5.6 and Sonnet 5.6. Local Qwen requests through Splash cost $0 in API fees. DeepSeek shows the actual spend reported by ocx. Models without a public price count as unpriced tokens. See [docs/cost-estimates.md](docs/cost-estimates.md).

## Boundaries

- **Read-only.** Quota never writes to a data source. Subprocesses are limited to a fixed allow-list of commands, and SQLite databases open read-only.
- **Privacy and network.** Quota never reads credential files. Two components use the network. The built-in updater performs read-only HTTPS GET checks against GitHub Releases (`yuhanwang14/Quota`) with no cookies, no URL cache and no user data, and makes no automatic requests when automatic update checks are turned off. The iPhone sync writes an allow-listed, encrypted summary to your own iCloud private database and stops when you turn it off.
- **Redacted.** Full email addresses, API keys, masked key fragments and local paths never reach the UI, caches, snapshot output or the iPhone summary.

## Documentation

| Topic | Link |
|---|---|
| Architecture, data flow, caching and concurrency | [docs/architecture.md](docs/architecture.md) |
| How each data source is read | [docs/data-sources.md](docs/data-sources.md) |
| Cost rules and price table upkeep | [docs/cost-estimates.md](docs/cost-estimates.md) |
| Architecture decision records | [docs/adr/](docs/adr/README.md) |
| UI glossary | [docs/glossary.md](docs/glossary.md) |
| Release notes | [CHANGELOG.md](CHANGELOG.md) |
| Contributing, agents and security | [CONTRIBUTING.md](CONTRIBUTING.md) · [AGENTS.md](AGENTS.md) · [SECURITY.md](SECURITY.md) |

Issues and feature requests go to [Issues](https://github.com/yuhanwang14/Quota/issues). Report security problems privately as described in [SECURITY.md](SECURITY.md).

## Build from source

Developers who want to change Quota can build it from source. On top of the requirements in [Install](#install), you need the Swift 6.2 toolchain. Local ad-hoc builds can still check for updates but never install over themselves, and they never sync to iPhone.

```sh
git clone https://github.com/yuhanwang14/Quota.git
cd Quota
./scripts/build-app.sh --release
open build/Quota.app
```

The build stays in `build/Quota.app`. Quit a running copy before testing. To install a new copy into Applications, add `--install`. To replace an existing installation, use `--install --replace` explicitly. The installer stages and verifies the bundle before switching. Keep the official build if you need automatic installation and iCloud sync.

## License

Licensed under the [MIT License](LICENSE). Independent project, not affiliated with or endorsed by OpenAI, Anthropic, Google, Cursor, xAI, DeepSeek or the opencodex project. Product names and logos belong to their owners.
