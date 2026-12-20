<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/quota-lockup-dark.png">
    <img src="docs/assets/quota-lockup.png" alt="Quota" width="300">
  </picture>
</p>

<p align="center">
  Track AI quotas, tokens and API-equivalent costs from the macOS menu bar. Manage a local Qwen service from your Mac, iPhone or Apple Watch.
</p>

<p align="center">
  <img alt="macOS 26" src="https://img.shields.io/badge/macOS-26-17191C?style=flat-square">
  <img alt="Swift 6.2" src="https://img.shields.io/badge/Swift-6.2-F05138?style=flat-square">
  <a href="LICENSE"><img alt="MIT licence" src="https://img.shields.io/badge/licence-MIT-1768E5?style=flat-square"></a>
  <img alt="Read-only usage logs" src="https://img.shields.io/badge/usage%20logs-read--only-2F7D4C?style=flat-square">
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

Quota collects data from every account behind the opencodex (ocx) proxy, Antigravity (agy), native Codex history, Claude Code history and Grok Build (Cursor). It is a personal project, provided as is.

## Features

- **Menu bar.** Remaining quota for Claude, GPT and Gemini across your starred accounts, weighted by plan capacity (a Claude Max account counts as five Pro accounts, and an Antigravity Google AI Ultra account counts as 20 Pro accounts for Gemini while Pro counts as one). Four styles: provider rings with the average, rings with each provider's percentage inside, dual rings showing five-hour and weekly windows with the bottleneck percentage inside, or the segmented logo gauge with today's token total. A coloured dot appears when an account is close to its limit.
- **Panel.** Drops down from the menu bar in Liquid Glass. The quota tab lists every account's 5-hour, weekly and monthly windows with reset times, grouped by Codex, Claude, Antigravity and others, under a one-line summary of today's requests, tokens and cost. Signed-in accounts show masked email names and plan tier badges, and extra `agy` accounts under `~/.agy-accounts` appear alongside the primary account. The usage tab covers today, 7 days, 30 days and all time, with a 7-day average on the 30-day chart and a GitHub-style activity calendar for all time that switches to weekly bars with a 4-week average. Each bar is labelled with its total, and the `…` menu includes `Check for Updates…`.
- **Detail window.** An overview across all sources with metric cards (requests, tokens, API estimate, cache hit rate), a stats strip, daily activity and sortable, searchable breakdowns by model, provider, account pool and app. Each source has its own page on the same template, plus source diagnostics and settings.
- **Merged models.** The same model is merged across account pools and providers, for example Claude Opus 5.5 used through two Anthropic pools. Tokens use K, M and B.
- **Hover cards.** Every tooltip is a Liquid Glass card that follows the cursor. Model rows open a card with a per-source breakdown of requests, tokens and cost.
- **Languages.** English and Simplified Chinese. Switch in Settings on Mac, or use the system per-app language setting on iPhone.
- **Automatic updates.** Official notarized releases check GitHub Releases automatically, verify SHA-256 checksums and Developer ID signatures, and install updates in the background once the panel and detail window are closed.
- **iPhone companion.** The Mac publishes an encrypted summary to your own iCloud so the Quota iPhone app and its widgets can show the same rings, accounts and usage. See [iPhone](#iphone).
- **Local Qwen.** See [Splash usage and controls](#local-qwen-with-splash) when a supported installation is present. All three devices show the service state and local usage.

## Install

Requirements: macOS 26 on Apple silicon (the build is arm64 only), and Homebrew `zstd` for compressed Codex logs. Quota finds `ocx` and `agy` automatically once they are installed.

Download `Quota-<version>.dmg` from the [latest release](https://github.com/yuhanwang14/Quota/releases/latest). Open the DMG, drag Quota into Applications, then open Quota. Later versions download, verify and install themselves automatically when enabled in settings.

Launch at login requires the app to be in /Applications and is turned on in settings. ⌘, opens the settings page of the detail window.

## Local Qwen with Splash

Quota detects the managed **Qwen4 35B** installation described in [Data sources](docs/data-sources.md#splash). A Mac without this setup has no local card, filter or remote control setting. Quota does not install models or start them during discovery.

- **Mac** — Open Quota in the menu bar and use the switch beside Qwen4 35B. **Idle** means Splash can accept requests and has released its model weights. **Off** disables the service, including at login. Switching it on restores launch at login. If a request is running, wait for it to finish before stopping the service.
- **iPhone and Apple Watch** — Use the switch in Quota on iPhone or on the Local Model watch page. Keep the Mac awake with Quota running and iPhone sync on. The watch needs a reachable paired phone. Wait for the Mac to confirm. Commands expire after one minute. To keep the readings and disable remote changes, turn off **Allow iPhone and Apple Watch to Control Qwen** under **Settings → Sync to iPhone** on the Mac.
- **Usage** — Filter Overview by **Splash** on Mac or open Usage on iPhone. Counts come from completed requests in the local Splash log, including direct clients such as Pi Agent. Local API fees are **$0**. The model endpoint stays on the Mac.

## Widgets and controls

On a Mac with the signed widget build or an iPhone, edit widgets and search for **Quota**. Choose **Remaining Quota** for the three gauges or **Usage Trend** for tokens, requests, cache hit rate and the seven-day chart. The large quota widget links to both screens. iPhone also supports circular, rectangular and inline Lock Screen widgets.

Add **Usage Period** and **Hide Widget Data** in Control Center on either device. They switch the usage widget between today and seven days and hide widget readings on this device. On iPhone, **View Usage** opens today's report directly.

For a Live Activity, open **Settings → Live Activities → Start** on iPhone after the first sync. Touch and hold the Dynamic Island to expand it, or view it on the Lock Screen. Tap the stop button to end the session. Readings update when the phone syncs. A clock indicates stale data. The widget privacy switch is separate from the Live Activity. See [ADR 0025](docs/adr/0025-widget-and-live-activity.md).

## iPhone

Open **Settings** to check the last Mac update or tap **Sync Now**. **Devices → Connection Guide** walks you through setup on Mac, iPhone and Apple Watch. After syncing, tap the Codex, Claude or Antigravity icon and name in **Quota** to expand or collapse its accounts.

The Quota iPhone app and its widgets read a summary that the Mac publishes. It covers the menu bar's Claude, GPT and Gemini rings and alert level, each account's windows with reset times, plan badges and stars, and usage for today, 7 days, 30 days and all time with daily totals by model family and the top models.

On the iPhone, open Usage → All for the daily heatmap. Tap a day to see its token total or switch to weekly bars with a four-week average. The 30-day chart includes a seven-day average. Charts show up to 400 days of detail. The all-time total covers the entire history.

Each range shows the five models with the most tokens. The next row adds up requests, tokens and available cost estimates for the remaining models. Tap it to expand or collapse the list. Unclassified usage stays separate. To see more than 30 rows, update Quota for Mac to 1.4.0 or later and let it sync once.

Official releases with the iCloud profile sync to iPhone by default. Each Mac writes one small record to the private CloudKit database of your own iCloud account, and the iPhone reads it from there. Quota has no server of its own. CloudKit encrypts the summary on the Mac with keys from your iCloud Keychain before upload.

Accounts appear under the masked email names the panel shows, such as o***e. Where the panel tells accounts apart by part of an account id or a local account folder name, the iPhone shows the plan or provider with a short code derived from a hash instead. Emails, API keys, local paths and conversation content never leave the Mac, and sources you turned off in settings are left out.

To stop syncing, open Settings (⌘,) and turn off Automatic Sync under Sync to iPhone. Delete iCloud Data turns sync off and deletes this Mac's record from iCloud. Builds from source show Local build, sync unavailable and never sync. [ADR 0022](docs/adr/0022-iphone-companion-cloudkit.md) describes the usage summary. [ADR 0029](docs/adr/0029-local-splash.md) lists the optional local readings and control message.

## Apple Watch

Install Quota on a paired Apple Watch running watchOS 26 or later, then open Quota on the iPhone. Swipe vertically or turn the Digital Crown to switch pages.

- **Quota** shows remaining Claude, GPT and Gemini quotas. Tap a row with a chevron to compare its five-hour and weekly windows.
- **Usage** shows today's tokens, requests, cache hit rate and estimated cost. Tap the token total for input and output counts.
- **Models** previews today's three busiest models. Tap the list for the top five, their request counts and the remaining token total.
- **Local Model** appears when the Mac has the supported service. Check its state, today's token and request totals, API fee and output speed.

The phone sends a compact summary without account names or history. Watch updates can arrive later than phone updates. See [watch sync](docs/adr/0024-apple-watch-summary.md).

## Data sources

| Source | Quota | Usage |
| --- | --- | --- |
| ocx proxy | `ocx account list --quota --json` | `ocx usage --range … --json` |
| Antigravity | `agy usage --json` | Per-step token records in the local conversation database |
| Native Codex | Shown through ocx | Thread database and rollout logs in `~/.codex`, counted only before ocx history begins |
| Claude Code | Shown through ocx | `~/.claude/stats-cache.json` |
| Grok Build (Cursor) | Shown through ocx | Composer record counts in Cursor's local database, no token data |
| Splash | Local service state | Completed requests in the managed service log, including Pi Agent |

Extra agy accounts that a separate launcher keeps signed in under `~/.agy-accounts` appear as their own Antigravity accounts, and their history merges into Antigravity.

Signed-in accounts are named by the masked local part of their email, and each plan shows as a badge. For agy, the same launcher records each account's plan and masked email under `~/.agy-accounts/state/plans`, and Gemini quota is weighted by plan (Ultra counts as 20 Pro accounts, Pro counts as 1).

[docs/data-sources.md](docs/data-sources.md) describes which fields each source reads, how records are deduplicated and how double counting across sources is avoided.

Missing sources stay hidden. You can disable individual coding tools in Settings. The Qwen switch controls the local service.

## Cost estimates

Amounts are API-equivalent costs that show the scale of usage. Subscriptions are billed separately. Prices come from each provider's official pricing pages and apply the price in force on the day of use, cache reads and writes, and long-context tiers. DeepSeek shows the actual spend reported by ocx. Models without a public price count as unpriced tokens. See [docs/cost-estimates.md](docs/cost-estimates.md).

## Boundaries

- **Local access.** Logs and SQLite databases open read-only. Only an explicit Qwen switch action can start or stop the validated service. Subprocess arguments come from a fixed allow-list.
- **Privacy and network.** Quota never reads credential files. Two components use the network. The built-in updater performs read-only HTTPS GET checks against GitHub Releases (`yuhanwang14/Quota`) with no cookies, no URL cache and no user data, and makes no automatic requests when automatic update checks are turned off. Sync uses your private iCloud database for the encrypted summary and optional Qwen control requests. Turning sync off stops both.
- **Redacted.** Account emails, API keys, masked key fragments and local paths never reach the UI, caches, snapshot output or the iPhone summary.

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

Issues and feature requests go to [Issues](../../issues). Report security problems privately as described in [SECURITY.md](SECURITY.md).

## Build from source

Developers who want to change Quota can build it from source. On top of the requirements in [Install](#install), you need the Swift 6.2 toolchain. Local ad-hoc builds can still check for updates but never install over themselves, and they never sync to iPhone.

```sh
git clone https://github.com/yuhanwang14/Quota.git
cd Quota
./scripts/build-app.sh --release --install
open /Applications/Quota.app
```

`build-app.sh` assembles and signs the app bundle in a temporary directory, then copies it to `build/Quota.app` and /Applications. iCloud-synced folders add Finder extended attributes to bundles inside the repository, and `codesign` refuses to sign those.

## License

Licensed under the [MIT License](LICENSE). Independent project, not affiliated with or endorsed by OpenAI, Anthropic, Google, Cursor, xAI, DeepSeek or the opencodex project. Product names and logos belong to their owners.
