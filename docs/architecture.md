# Architecture

Quota is a Swift Package with no third-party dependencies. The UI uses SwiftUI on top of AppKit menu bar items, panels and windows. The deployment target is macOS 26.0. The iPhone and Apple Watch companions use the same shared targets on iOS 26.0 and watchOS 26.0.

## Modules

| Target | Responsibility |
| --- | --- |
| `QuotaShared` | The companion contract, snapshots and codec, CloudKit schema constants, demo data, formatters and shared usage calculations including `FamilyUsageDistribution` |
| `QuotaDesign` | Shared SwiftUI views and localised resources for Mac, iPhone and Watch. Depends on `QuotaShared` |
| `QuotaCore` | Data collection, normalisation, cost calculation, merged reports, caching, refresh scheduling and the companion projection and sync policy. It depends on `QuotaShared` and re-exports it, does not depend on the UI, and holds the app's unit-tested logic |
| `Quota` | App entry point, menu bar item, panel, detail window, settings and the iPhone sync adapter. It only reads the state that `QuotaCore` provides |
| `QuotaCoreTests` | Unit tests for `QuotaCore`, using synthetic fixtures |
| `QuotaSharedTests` | Unit tests for the companion contract |

The directories in `QuotaCore` follow the direction of the data.

| Directory | Contents |
| --- | --- |
| `Process` | `ToolLocator` finds ocx, agy and zstd. `CommandRunner` runs subprocesses with arguments from the allow-list |
| `Providers` | Readers for each data source. These include the ocx and agy command-line clients, the local readers for Codex, Claude Code, Antigravity and Cursor, the read-only SQLite wrapper and the protobuf decoder |
| `Normalization` | Maps upstream data into unified models. This covers quota mapping, usage mapping, canonical model names, starred account rules, and time and text cleanup |
| `Pricing` | The generated list price table, USD conversion, and a bounded read-only ECB rate client. See [ADR 0046](adr/0046-usd-reference-rates.md) |
| `Models` | Quota, usage, history, overview reports, chart data and the report cache |
| `Refresh` | `RefreshCoordinator` schedules all collection. `DetailDiagnosticsCoordinator` provides the data for the diagnostics page |
| `Storage` | Preferences and the snapshot cache |
| `Updater` | Release feed parsing, ephemeral GitHub Releases client, SHA-256 verification, signature checks and DMG staging |
| `Companion` | `CompanionSnapshotProjector` (app state to `CompanionSnapshot`), `CompanionSyncPolicy` (debounce, heartbeat, alert escalation, retry and skip decisions), `CompanionPayload` and `CompanionStateFingerprint`, sync status texts and `CompanionSyncEligibility` |

The directories of the `Quota` app are `App` (entry point, launch at login and `AppUpdateController`), `MenuBar` (status bar item and right-click menu), `Panel` (drop-down panel), `State` (`AppStore`), `Sync` (`CompanionSyncController` and `CompanionCloudSync`, the only file that imports CloudKit), `Views` (views for the panel and the detail window) and `Windows` (detail window controller).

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
        CLIENTS[Session and proxy metering]
        SPLASH[Splash completions]
    end
    OCX --> RC[RefreshCoordinator]
    AGY --> RC
    CODEX --> RC
    CLAUDE --> RC
    AGYDB --> RC
    CURSOR --> RC
    RC --> SNAP[CoordinatorSnapshot]
    SNAP --> CACHE[(snapshot.json)]
    CACHE --> HIST[(History generation)]
    SNAP --> STORE[AppStore]
    CLIENTS --> CH[ClientHistoryController] --> STORE
    SPLASH --> LM[LocalModelController] --> STORE
    STORE --> OVR[OverviewReportCache]
    OVR --> REPORT[OverviewReport]
    REPORT --> UI[Panel and detail window]
    STORE --> UI
    STORE --> SYNC[CompanionSyncController]
    SYNC --> PROJ[CompanionSnapshotProjector]
    PROJ --> CK[(CloudKit private database)]
```

1. `RefreshCoordinator` collects account readings, OpenCodex usage and the original local histories. By default ocx quota refreshes every 10 seconds and agy quota every 30 seconds. Settings offer 5, 10 or 30 seconds. A background loop checks once a second which source is due. ocx and agy refresh independently, and each source has at most one request in flight. In low power mode or while the screen sleeps, the intervals double. Usage refreshes on demand when the panel opens or when the tab or range changes, and every 5 minutes for all four ranges while iPhone sync is on. Merged usage loads local histories on demand for every range. For short ranges the Codex reader can skip a scan when the whole range is after the cutoff. An application filter reads only OpenCodex. Failed ocx and agy quota polls back off independently from their poll intervals while other sources start at 60 seconds, doubling on each retry up to 15 minutes. The panel does not show a warning for a single failure until the cached data passes its stale threshold.
2. Reader output goes through `Normalization` and becomes unified models. When ocx usage is mapped, Quota also computes cost supplements and DeepSeek actual spend. All external text goes through `TextSanitizer`, which removes emails, keys and local paths.
3. Each collection result is written into `CoordinatorSnapshot` and persisted to `~/Library/Caches/com.yuhanwang.quota/snapshot.json`. This small manifest records account readings and references one matching history file. A new generation is committed only when history changes. Legacy snapshots migrate on save. See [ADR 0036](adr/0036-cache-generations.md). Preferences are stored in UserDefaults under `com.yuhanwang.quota.preferences`.
4. `AppStore` holds the snapshot on the main thread. Each data source value carries a version number. When the snapshot changes, only the version numbers are compared.
5. `OverviewReport.build` combines OpenCodex, Codex, Claude Code, Antigravity, Splash and client histories into one report. The report contains totals, daily series, four breakdown tables and a coverage breakdown. Usage of the same model across account pools and providers is merged by the canonical name from `ModelCanonicalizer`.

## Client histories

`ClientHistoryController` refreshes local client histories every 90 seconds while awake. The panel can request a newer reading. `ClientUsageReader` compares bounded manifests of file stamps and the current time zone on its own actor. It keeps aggregate results in memory. The read task drops cancelled results. Disabling a source removes its contribution before the next read.

The Claude Code report also receives local activity dates from `ClaudeActivityReader`. The reader caches separate sets of dates for the history file and the optional claude-mem database. A time zone change invalidates both sets. Only the Claude Code report includes them in its cache key. The combined report and companion projection use the metering records alone. See [ADR 0044](adr/0044-claude-activity-days.md).

`CoordinatorSnapshot.attachLocalUsage` joins the two controllers to the data used by the panel, detail window and companion. The Claude archive boundary applies to both entry points. `ClientContribution` applies the report range and source precedence before aggregation. See [ADR 0041](adr/0041-local-client-usage.md).

## Native Splash usage

`LocalModelController` schedules a read on a utility queue every 15 seconds while the log is present and every two minutes otherwise. Opening the panel can request a fresh read. Sleep cancels the task. The controller publishes only changes and never executes Splash. `AppStore` attaches the resulting history to the coordinator snapshot, report cache key and companion fingerprint.

`SplashDateEvidence` checks ambiguous clock ranges against dated OpenCodex measurements when available. `SplashUsage` removes the exact loopback proxy copy and feeds native counts to the shared report. Model rows carry their provider through family classification. The iPhone and Apple Watch receive the same ranked usage with no separate local state. See [ADR 0030](adr/0030-unified-splash-usage.md).

`CompanionModelFamily` defines chart order, the three quota instruments and the additional provider sections. The Mac assigns usage by model ID. Separate provider keys group quota accounts. `FamilyUsage` totals the full model ranking before companion limits apply. The Mac caches these totals alongside the report. `FamilyUsageDistribution` supplies the order, shares and arc boundaries for `QuotaDesign` on each device. The shared asset catalog supplies offline marks and appearance-aware chart colours. See [ADR 0031](adr/0031-model-family-usage.md) and [ADR 0038](adr/0038-family-usage-views.md).

## Calendar boundaries

The Mac supplies the reporting time zone. A refresh captures that zone and the range end, then derives local calendar boundaries using the Gregorian calendar. A time-zone change invalidates incompatible reports and prevents in-flight work from publishing stale dates. Codex can regroup retained timestamped events. Other local readers invalidate zone-sensitive summaries or re-read the source. A day that the source supplies without a time stays a calendar label. Phone and Watch display the Mac summary.

`OcxCLIClient` reads a range from OpenCodex and builds local dates from bounded usage queries. Overlapping selections share completed days. An in-flight history scan does not have to finish before the selected period starts loading. See [ADR 0042](adr/0042-local-calendar-reports.md) for cache validity, mismatch handling and limits.

## Report cache and concurrency

The overview, the source pages and the usage tab of the panel all get their reports from `OverviewReportCache`. The cache key includes each source's data version, the range, the source filter, the ocx surface, the local date, the time zone and the Codex cutoff.

- Reports are built in background tasks. The UI only reads results that are already computed.
- When the selection changes, in-flight tasks with a different key are cancelled first, and then the cache is checked.
- Before a result is published, the task generation and the target key are verified. Results from outdated tasks never get into the cache.
- The UI gets reports by the current key. When data has refreshed and the new report is still being computed, the UI keeps showing the previous report for the same view (same range, source, ocx surface, date and time zone) and does not flash back to the loading state. Reports for other views are never used as a substitute.
- The panel and the detail window use the same `KeyedOverviewSlot` logic.

`CommandRunner` (an actor) launches subprocesses. Each subprocess gets its own process group, and the whole group is terminated on timeout or cancellation. Only `CodexRolloutReader` launches zstd. See [data-sources.md](data-sources.md) for details.

## UI

- `StatusBarController` draws the status bar item. A left click opens the panel. The right-click menu has Refresh Now, Deep Probe Upstream, Open Details and Quit Quota.
- The panel is a borderless `NSPanel`. Its content sits in an `NSGlassEffectView` clipped to rounded corners. The panel height follows the content up to 640pt, and longer content scrolls inside the panel.
- The detail window uses `NavigationSplitView`. The sidebar holds Overview, available data sources, Source Diagnostics and Settings. Opening a panel report transfers its range and family and clears the old source filter. [ADR 0039](adr/0039-request-completeness.md) describes how reports distinguish known request counts. The overview and the source pages share `UsageReportTemplateView`, and source-specific content is injected below the template.
- Launch at login uses `SMAppService.mainApp`.
- In-app updates run through `AppUpdateController`, `UpdateNetworkClient` and `UpdateInstaller`. Checks run 60 seconds after launch and every 6 hours when `automaticallyChecksForUpdates` is on, respecting a 30-minute floor. Eligible signed releases download and verify in the background and install through `CommandRunner` (`hdiutil attach` and `detach`), `SecStaticCodeCheckValidity` and `FileManager.replaceItemAt` once the panel and detail window are closed. See [ADR 0020](adr/0020-in-app-updates.md).

## iPhone sync

`CompanionSyncController` (app target, `@MainActor`) publishes the companion snapshot for the iPhone app. See [ADR 0022](adr/0022-iphone-companion-cloudkit.md).

- At launch `CompanionSyncEligibility` reads the iCloud container entitlement of the running binary with `SecTask`. Without it the controller reports `Local build, sync unavailable` and does nothing else. `CompanionCloudSync` has a failable initializer, so no `CKContainer` exists in such builds.
- `AppStore.applySnapshot` calls `stateDidChange()` on every coordinator broadcast. The controller compares a `CompanionStateFingerprint` and records a change in `CompanionSyncPolicy` only when quota, stars, alerts, usage versions, local usage history, availability, multipliers or the local day differ.
- Nothing is built until a broadcast reports `hasProbedSourceAvailability`, which the coordinator sets after its first source availability probe. The cached snapshot at launch does not have it.
- When the policy's next build date arrives, a utility-priority task runs `CompanionSnapshotProjector` and `CompanionPayload`. The policy then decides to publish or to skip an unchanged payload, and `CompanionCloudSync` (an actor) saves the record with `savePolicy .allKeys`, creating the `QuotaCompanion` zone when needed.
- A 5-minute loop calls `RefreshCoordinator.onUsageRangeSelected` for today, 7 days, 30 days and all time while the iCloud account is available. It pauses during system sleep and Low Power Mode.
- `CKAccountChanged` restarts the session. The settings section `Sync to iPhone` shows the status and offers `Delete This Mac’s iCloud Snapshot…`. Confirmation disables automatic sync before the delete request.

## Debugging

`.build/debug/Quota --dump-snapshot` runs one full collection without starting the UI and prints JSON. The output includes the summary for each source, the cost summaries, the overview reports for the four sources and the merged overview report, and the model display names. The summaries still contain personal usage. Keep them on your machine while you check them.
