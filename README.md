<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/quota-lockup-dark.png">
    <img src="docs/assets/quota-lockup.png" alt="Quota" width="300">
  </picture>
</p>

<p align="center">
  Track AI quotas, token usage and estimated API costs across coding tools and local models on Mac, iPhone and Apple Watch.
</p>

<p align="center">
  <a href="https://github.com/yuhanwang14/Quota/releases/latest"><b>Download for Mac (.dmg)</b></a> ·
  <a href="#iphone"><b>iPhone</b></a> ·
  <a href="#apple-watch"><b>Apple Watch</b></a> ·
  <a href="LICENSE">MITNC-1.1</a> ·
  <a href="docs/README.md"><b>Documentation</b></a> ·
  <a href="README.zh-CN.md"><b>简体中文</b></a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/en/mac-overview-dark.png">
    <img src="docs/assets/en/mac-overview-light.png" width="100%" alt="Mac overview with a 30-day activity chart and a sortable model table comparing tokens, cost, requests, throughput and cache hits">
  </picture>
</p>

<p align="center"><sub>Quota on macOS · All screenshots use sample data.</sub></p>

**[New in 1.13.0](CHANGELOG.md)** · Track Gemini Helium, Kimi K3.2 Flash and Ant Ling alongside your other models. Quota converts Ling's list prices to USD when estimating costs.

## Install

1. [Download the latest DMG](https://github.com/yuhanwang14/Quota/releases/latest) for **Apple silicon and macOS 26 or later**. Open it, drag Quota into Applications and launch it.
2. Click Quota in the menu bar. Open **Usage → Usage Details** to explore a period, or press **⌘,** to choose your data sources, language and menu bar style.
3. For compressed Codex history, install `zstd` with Homebrew. Quota detects installed tools, including `ocx` and `agy`. You can use the Mac app on its own.

Official releases are signed and notarized. With automatic updates enabled, Quota checks GitHub Releases, verifies the download and installs it after you close the panel and detail window.

## Read your usage

- **Check limits by service.** Star the accounts that matter. The Claude, GPT and Gemini rings combine their remaining quotas by plan capacity. Pick one of four menu bar styles, including dual rings for five-hour and weekly limits. A Claude request through Cursor counts toward Claude usage while the allowance stays under [Cursor](docs/quota-services.md).
- **Find the busiest model.** Switch between today, 7 days, 30 days and all time. Hover over a bar, click to pin a day, or drag the calendar back through earlier weeks. Choose [Ranking, Token share or Family cards](docs/design-system.md#model-families) and select a family to filter the model list.
- **Compare sources.** In Usage Details, sort by tokens, API list price, requests, input and output, output speed or cache hit rate. Expand a model to see where its usage came from. A dash marks missing data. **Known requests** means only some sources supplied counts.
- **Include local models.** Splash adds local Qwen to the same charts and totals as hosted models, including direct requests from Pi. Its switch in **Settings → Data Sources** controls counting only.

## iPhone

[Install TestFlight](https://apps.apple.com/app/testflight/id899247664) on iOS 26 or later and open your invitation. Access is by invitation only. Use the same iCloud account as the Mac, then open **Settings → Sync Now**. **Devices → Connection Guide** walks you through setup.

<p align="center">
  <img src="docs/assets/en/phone-accounts.png" width="31%" alt="Remaining quota and masked accounts">
  <img src="docs/assets/en/phone-usage.png" width="31%" alt="Seven-day activity and family ranking">
  <img src="docs/assets/en/phone-share.png" width="31%" alt="Today’s token share by family">
</p>

Tap a service to see its accounts, plans and reset times. The Usage tab shows the five busiest models first. Expand the remaining models, tap a day for its totals or switch to the calendar under **All**. The chart keeps up to 400 days of detail while the total covers your full history.

## Apple Watch

The TestFlight build includes an app for a paired Watch running watchOS 26 or later. If needed, install Quota from **Watch → Available Apps** on iPhone. Open Quota on iPhone once to send the first summary.

<p align="center">
  <img src="docs/assets/en/watch-quota.png" width="25%" alt="Remaining quotas">
  <img src="docs/assets/en/watch-usage.png" width="25%" alt="Today’s usage">
  <img src="docs/assets/en/watch-models.png" width="25%" alt="Most used models">
</p>

Turn the Digital Crown to move between Quota, Usage and Models. Tap a row to compare reset windows, the token total to see input and output, or **By family** to explore today’s ranking. The [Watch summary](docs/adr/0024-apple-watch-summary.md) omits account names and may arrive after the iPhone updates.

## Widgets and controls

On a Mac with the signed widget build or an iPhone, edit widgets and search for **Quota**. Choose **Remaining Quota** for the three gauges or **Usage Trend** for tokens, requests, cache hit rate and the seven-day chart. The large quota widget links to both screens. iPhone also supports circular, rectangular and inline Lock Screen widgets.

Add **Usage Period** and **Hide Widget Data** in Control Center on either device. They switch the usage widget between today and seven days and hide widget readings on this device. On iPhone, **View Usage** opens today's report directly.

For a Live Activity, open **Settings → Live Activities → Start** on iPhone after the first sync. Touch and hold the Dynamic Island to expand it, or view it on the Lock Screen. Tap the stop button to end the session. Readings update when the phone syncs. A clock indicates stale data. The widget privacy switch is separate from the Live Activity. See [ADR 0025](docs/adr/0025-widget-and-live-activity.md).

## Data sources

| Source | Quota | Usage |
| --- | --- | --- |
| OpenCodex | `ocx account list --quota --json` | `ocx usage --range … --json` |
| Antigravity | `agy usage --json` | Local step records and conversation history across current and older installations |
| Codex | Via OpenCodex | Thread database and rollout logs before the start of OpenCodex history |
| Claude Code | Via OpenCodex | Statistics archive, project and subagent usage, plus activity dates from local history and claude-mem |
| Claude Desktop | — | Assistant messages marked with the desktop entry point |
| Cursor | Via OpenCodex | Composer creation dates and activity counts |
| [Splash](docs/data-sources.md#splash) | — | Qwen completion logs, including direct Pi requests |
| OpenCode | — | Assistant token counters in the local message database |
| Pi | — | Session usage records |
| VS Code | — | Chat sessions that include per-model token totals |
| CC Switch | — | Successful requests logged by the proxy |

Quota only shows available sources. Turn any of them off in **Settings → Data Sources**. Extra Antigravity accounts managed under `~/.agy-accounts` keep separate plan badges and share one usage history. See [source coverage and deduplication](docs/data-sources.md).

## Cost estimates

`~` marks a USD estimate at API list prices. For non-USD prices, Quota uses the latest available ECB reference rates. See the rate date in **Usage Details → Diagnostics**. Subscription billing is separate. Local Qwen via Splash costs **$0.00** in API fees. For DeepSeek, Quota uses actual spend when OpenCodex reports it. Models with no known price still count toward token totals. See [pricing and exclusions](docs/cost-estimates.md).

## Privacy and sync

Quota reads local usage records through a fixed command list and read-only databases. Full email addresses, API keys, local paths and conversations stay out of [device summaries](docs/companion-data.md). The updater contacts GitHub Releases. When a conversion is needed, the Mac can request the same public ECB rate table without sending usage data. See the [privacy policy](docs/privacy.md).

Official iCloud-enabled builds publish an encrypted summary to your private CloudKit database by default. Quota runs no sync server. To stop publishing, turn off **Automatic Sync** in **Settings → Sync to iPhone** on Mac. Choose **Delete This Mac’s iCloud Snapshot…** to remove this Mac’s record. The switch stays off even if deletion fails.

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

Developers who want to change Quota can build it from source. Use macOS 26 or later with Xcode 26 or later and Swift 6.2 or later. Local ad-hoc builds can still check for updates but never install over themselves, and they never sync to iPhone.

```sh
git clone https://github.com/yuhanwang14/Quota.git
cd Quota
./scripts/build-app.sh --release
open build/Quota.app
```

The build stays in `build/Quota.app`. Quit a running copy before testing. To install a new copy into Applications, add `--install`. To replace an existing installation, use `--install --replace` explicitly. The installer stages and verifies the bundle before switching. Keep the official build if you need automatic installation and iCloud sync.

## License

Quota is available under the [MIT + No Capture License (MITNC-1.1)](LICENSE). This [source-available license](https://github.com/the-shop/mitnc/tree/v1.1) permits commercial use subject to its terms, including restrictions on Excluded Parties. Releases through [1.10.0](https://github.com/yuhanwang14/Quota/blob/v1.10.0/LICENSE) retain their original MIT license.

Quota is an independent project. Product names and logos belong to their owners. See [Third-party notices](THIRD_PARTY_NOTICES.md) for separate licenses and attribution.
