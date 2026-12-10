<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/quota-lockup-dark.png">
    <img src="docs/assets/quota-lockup.png" alt="Quota" width="300">
  </picture>
</p>

<p align="center">
  Read-only macOS menu bar app that shows the quota, token usage and API-equivalent cost of every AI coding tool you use in one place (UI in Chinese).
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

Quota collects data from every account behind the opencodex (ocx) proxy, Antigravity (agy), native Codex history, Claude Code history and Grok Build (Cursor). It is a personal project, provided as is.

## Features

- **Menu bar.** Remaining quota for Claude, GPT and Gemini across your starred accounts, weighted by plan capacity (a Claude Max account counts as five Pro accounts, and an Antigravity Google AI Ultra account counts as 20 Pro accounts for Gemini while Pro counts as one). Three styles: provider rings with the average, rings with each provider's percentage inside, or the segmented logo gauge with today's token total. A coloured dot appears when an account is close to its limit.
- **Panel.** Drops down from the menu bar in Liquid Glass. The quota tab lists every account's 5-hour, weekly and monthly windows with reset times, grouped by Codex, Claude, Antigravity and others, under a one-line summary of today's requests, tokens and cost. Signed-in accounts show masked email names and plan tier badges, and extra `agy` accounts under `~/.agy-accounts` appear alongside the primary account. The usage tab covers today, 7 days, 30 days and all time, with a 7-day average on the 30-day chart and a GitHub-style activity calendar for all time that switches to weekly bars with a 4-week average. Each bar is labelled with its total, and the `…` menu includes `检查更新…`.
- **Detail window.** An overview across all sources with metric cards (requests, tokens, API estimate, cache hit rate), a stats strip, daily activity and sortable, searchable breakdowns by model, provider, account pool and app. Each source has its own page on the same template, plus data source diagnostics and settings.
- **Merged models.** The same model is merged across account pools and providers, for example Claude Opus 5.5 used through two Anthropic pools. Tokens use K, M and B.
- **Hover cards.** Every tooltip is a Liquid Glass card that follows the cursor. Model rows open a card with a per-source breakdown of requests, tokens and cost.
- **Automatic updates.** Official notarized releases check GitHub Releases automatically, verify SHA-256 checksums and Developer ID signatures, and install updates in the background once the panel and detail window are closed.

## Install

Requirements: macOS 26 on Apple silicon (the build is arm64 only), and Homebrew `zstd` for compressed Codex logs. Quota finds `ocx` and `agy` automatically once they are installed.

Download `Quota-<version>.dmg` from the [latest release](https://github.com/yuhanwang14/Quota/releases/latest). Open the DMG, drag Quota into Applications, then open Quota. Later versions download, verify and install themselves automatically when enabled in settings.

Launch at login requires the app to be in /Applications and is turned on in settings. ⌘, opens the settings page of the detail window.

## Data sources

| Source | Quota | Usage |
| --- | --- | --- |
| ocx proxy | `ocx account list --quota --json` | `ocx usage --range … --json` |
| Antigravity | `agy usage --json` | Per-step token records in the local conversation database |
| Native Codex | Shown through ocx | Thread database and rollout logs in `~/.codex`, counted only before ocx history begins |
| Claude Code | Shown through ocx | `~/.claude/stats-cache.json` |
| Grok Build (Cursor) | Shown through ocx | Composer record counts in Cursor's local database, no token data |

Extra agy accounts that a separate launcher keeps signed in under `~/.agy-accounts` appear as their own Antigravity accounts, and their history merges into Antigravity.

Signed-in accounts are named by the masked local part of their email, and each plan shows as a badge. For agy, the same launcher records each account's plan and masked email under `~/.agy-accounts/state/plans`, and Gemini quota is weighted by plan (Ultra counts as 20 Pro accounts, Pro counts as 1).

[docs/data-sources.md](docs/data-sources.md) describes which fields each source reads, how records are deduplicated and how double counting across sources is avoided.

Missing sources cause no errors, appear once installed, and any source can be turned off in settings.

## Cost estimates

Amounts are API-equivalent costs that show the scale of usage. Subscriptions are billed separately. Prices come from each provider's official pricing pages and apply the price in force on the day of use, cache reads and writes, and long-context tiers. DeepSeek shows the actual spend reported by ocx. Models without a public price count as unpriced tokens. See [docs/cost-estimates.md](docs/cost-estimates.md).

## Boundaries

- **Read-only.** Quota never writes to a data source. Subprocesses are limited to a fixed allow-list of commands, and SQLite databases open read-only.
- **Privacy and network.** Quota never reads credential files and makes no network requests for your usage data. The built-in updater is the sole network component: it performs read-only HTTPS GET checks against GitHub Releases (`yuhanwang14/Quota`) with no cookies, no URL cache and no user data, and makes no automatic requests when automatic update checks are turned off.
- **Redacted.** Account emails, API keys, masked key fragments and local paths never reach the UI, caches or snapshot output.

## Documentation

| Topic | Link |
|---|---|
| Architecture, data flow, caching and concurrency | [docs/architecture.md](docs/architecture.md) |
| How each data source is read | [docs/data-sources.md](docs/data-sources.md) |
| Cost rules and price table upkeep | [docs/cost-estimates.md](docs/cost-estimates.md) |
| Architecture decision records | [docs/adr/](docs/adr/README.md) |
| Release notes | [CHANGELOG.md](CHANGELOG.md) |
| Contributing, agents and security | [CONTRIBUTING.md](CONTRIBUTING.md) · [AGENTS.md](AGENTS.md) · [SECURITY.md](SECURITY.md) |

Issues and feature requests go to [Issues](../../issues). Report security problems privately as described in [SECURITY.md](SECURITY.md).

## Build from source

Developers who want to change Quota can build it from source. On top of the requirements in [Install](#install), you need the Swift 6.2 toolchain. Local ad-hoc builds can still check for updates but never install over themselves.

```sh
git clone https://github.com/yuhanwang14/Quota.git
cd Quota
./scripts/build-app.sh --release --install
open /Applications/Quota.app
```

`build-app.sh` assembles and signs the app bundle in a temporary directory, then copies it to `build/Quota.app` and /Applications. iCloud-synced folders add Finder extended attributes to bundles inside the repository, and `codesign` refuses to sign those.

## License

Licensed under the [MIT License](LICENSE). Independent project, not affiliated with or endorsed by OpenAI, Anthropic, Google, Cursor, xAI, DeepSeek or the opencodex project. Product names and logos belong to their owners.
