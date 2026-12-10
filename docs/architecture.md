# Architecture

Quota is a Swift Package with no third-party dependencies. The UI uses SwiftUI on top of AppKit menu bar items, panels and windows. The deployment target is macOS 26.0.

## Modules

| Target | Responsibility |
| --- | --- |
| `QuotaCore` | Data collection, normalisation, cost calculation, merged reports, caching and refresh scheduling. It does not depend on the UI, and all unit tests live in this layer |
| `Quota` | App entry point, menu bar item, panel, detail window and settings. It only reads the state that `QuotaCore` provides |
| `QuotaCoreTests` | Unit tests, using synthetic fixtures |

The directories in `QuotaCore` follow the direction of the data.

| Directory | Contents |
| --- | --- |
| `Process` | `ToolLocator` finds ocx, agy and zstd. `CommandRunner` runs subprocesses with arguments from the allow-list |
| `Providers` | Readers for each data source. These include the ocx and agy command-line clients, the local readers for Codex, Claude Code, Antigravity and Cursor, the read-only SQLite wrapper and the protobuf decoder |
| `Normalization` | Maps upstream data into unified models. This covers quota mapping, usage mapping, canonical model names, starred account rules, and time and text cleanup |
| `Pricing` | The price table and pricing functions. A script generates the price table |
| `Models` | Quota, usage, history, overview reports, chart data and the report cache |
| `Refresh` | `RefreshCoordinator` schedules all collection. `DetailDiagnosticsCoordinator` provides the data for the diagnostics page |
| `Storage` | Preferences and the snapshot cache |
| `Formatting` | Display formats for numbers, tokens, amounts and times |
| `Updater` | Release feed parsing, ephemeral GitHub Releases client, SHA-256 verification, signature checks and DMG staging |

The directories of the `Quota` app are `App` (entry point, launch at login and `AppUpdateController`), `MenuBar` (status bar item and right-click menu), `Panel` (drop-down panel), `State` (`AppStore`), `Views` (views for the panel and the detail window) and `Windows` (detail window controller).

## Data flow

```mermaid
flowchart LR
    subgraph Upstream
        OCX[ocx CLI]
        AGY[agy CLI]
        CODEX[~/.codex]
        CLAUDE[~/.claude/stats-cache.json]
        AGYDB[Antigravity conversation databases]
        CURSOR[Cursor local databases]
    end
    OCX --> RC[RefreshCoordinator]
    AGY --> RC
    CODEX --> RC
    CLAUDE --> RC
    AGYDB --> RC
    CURSOR --> RC
    RC --> SNAP[CoordinatorSnapshot]
    SNAP --> CACHE[(snapshot.json)]
    SNAP --> STORE[AppStore]
    STORE --> OVR[OverviewReportCache]
    OVR --> REPORT[OverviewReport]
    REPORT --> UI[Panel and detail window]
    STORE --> UI
```

1. `RefreshCoordinator` is an actor that runs all collection. By default ocx quota refreshes every 10 seconds and agy quota every 30 seconds. Settings offer 5, 10 or 30 seconds. A background loop checks once a second which source is due. ocx and agy refresh independently, and each source has at most one request in flight. In low power mode or while the screen sleeps, the intervals double. Usage refreshes on demand when the panel opens or when the tab or range changes. Local history for Codex, Claude Code and Antigravity loads lazily when the detail window opens or the all-time range is selected, and it is skipped when the file modification time has not changed. A failed source retries after a backoff interval without affecting other sources.
2. Reader output goes through `Normalization` and becomes unified models. When ocx usage is mapped, Quota also computes cost supplements and DeepSeek actual spend. All external text goes through `TextSanitizer`, which removes emails, keys and local paths.
3. Each collection result is written into `CoordinatorSnapshot` and persisted to `~/Library/Caches/com.yuhanwang.quota/snapshot.json`. The cache carries a schema version number. When an older version is read, migration rules keep the parts that are still usable. Preferences are stored in UserDefaults under `com.yuhanwang.quota.preferences`.
4. `AppStore` holds the snapshot on the main thread. Each data source value carries a version number. When the snapshot changes, only the version numbers are compared.
5. `OverviewReport.build` combines ocx, native Codex, Claude Code and agy into one report. The report contains totals, daily series, four breakdown tables and a coverage breakdown. Usage of the same model across account pools and providers is merged by the canonical name from `ModelCanonicalizer`.

## Report cache and concurrency

The overview, the five source pages and the usage tab of the panel all get their reports from `OverviewReportCache`. The cache key includes each source's data version, the range, the source filter, the ocx surface, the local date, the time zone and the Codex cutoff.

- Reports are built in background tasks. The UI only reads results that are already computed.
- When the selection changes, in-flight tasks with a different key are cancelled first, and then the cache is checked.
- Before a result is published, the task generation and the target key are verified. Results from outdated tasks never get into the cache.
- The UI gets reports by the current key. When data has refreshed and the new report is still being computed, the UI keeps showing the previous report for the same view (same range, source, ocx surface, date and time zone) and does not flash back to the loading state. Reports for other views are never used as a substitute.
- The panel and the detail window use the same `KeyedOverviewSlot` logic.

`CommandRunner` (an actor) launches subprocesses. Each subprocess gets its own process group, and the whole group is terminated on timeout or cancellation. Only `CodexRolloutReader` launches zstd. See [data-sources.md](data-sources.md) for details.

## UI

- `StatusBarController` draws the status bar item. A left click opens the panel. The right-click menu has 立即刷新 (Refresh Now), 深度探测上游 (Deep Probe Upstream), 打开详情 (Open Details) and 退出 (Quit).
- The panel is a borderless `NSPanel`. Its content sits in an `NSGlassEffectView` clipped to rounded corners. The panel height follows the content up to 640pt, and longer content scrolls inside the panel.
- The detail window uses `NavigationSplitView`. The sidebar holds 总览 (Overview), the five data sources, 数据源诊断 (Data Source Diagnostics) and 设置 (Settings). The overview and the source pages share `UsageReportTemplateView`, and source-specific content is injected below the template.
- Launch at login uses `SMAppService.mainApp`.
- In-app updates run through `AppUpdateController`, `UpdateNetworkClient` and `UpdateInstaller`. Checks run 60 seconds after launch and every 6 hours when `automaticallyChecksForUpdates` is on, respecting a 30-minute floor. Eligible signed releases download and verify in the background and install through `CommandRunner` (`hdiutil attach` and `detach`), `SecStaticCodeCheckValidity` and `FileManager.replaceItemAt` once the panel and detail window are closed. See [ADR 0020](adr/0020-in-app-updates.md).

## Debugging

`.build/debug/Quota --dump-snapshot` runs one full collection without starting the UI and prints JSON. The output includes the summary for each source, the cost summaries, the overview reports for the four sources and the merged overview report, and the model display names. The summaries still contain personal usage. Keep them on your machine while you check them.
