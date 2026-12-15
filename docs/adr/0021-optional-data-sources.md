# ADR-0021: Optional data sources

## Status

Accepted (2026-12-11)

## Context

Quota aggregates data from five sources: `ocx`, Antigravity (`agy`), native Codex, Claude Code, and Grok Build (Cursor). Users who only install one or two of these tools previously saw persistent read-failure rows, orange missing-file banners, or offline indicators for tools they do not have. They also had no way to turn off an installed source.

## Decision

1. Unified source kind and availability model (`DataSourceKind`, `DataSourceAvailability`, `SourceInstallationState`)
   - Extend `DataSourceKind` in `QuotaCore` to include all five sources (`ocx`, `agy`, `codex`, `claude`, `cursor`) with `CaseIterable`, `Hashable`, `Identifiable`, and UI labels.
   - Track runtime source availability (`installed`, `notInstalled`, `disabled`) in `CoordinatorSnapshot.sourceAvailability`.
   - Count `ocx` as not installed when the `ocx` CLI cannot be located.
   - Count Antigravity as not installed when the `agy` CLI is not found and none of `~/.gemini/antigravity-cli`, `~/.gemini/antigravity`, `~/.gemini/antigravity-ide`, `~/.gemini/antigravity-backup`, `~/.gemini/antigravity-acp`, or extra `~/.agy-accounts` homes exist. Treat `agy` quota as not installed when the CLI is missing while local history folders exist.
   - Count native Codex as not installed when `~/.codex` does not exist, Claude Code when `~/.claude` does not exist, and Grok Build (Cursor) when neither `~/Library/Application Support/Cursor` nor `~/.cursor` exists.

2. Missing sources without false errors and live re-detection
   - Not-installed sources clear stale errors and skip failure backoff so later refreshes keep checking availability without requiring a restart.
   - `CommandRunner.discoveryInfo` re-runs fast static tool probing (`ToolLocator.resolveStaticOnly`) when a CLI was previously `.notFound` so newly installed tools are discovered automatically.
   - Installed sources that fail continue to record and display errors as before.

3. User opt-out via `disabledSources`
   - Add `disabledSources: Set<DataSourceKind>` (default empty) to `UserPreferences`, decoded leniently via `LossyDecodableArray` so missing keys, invalid types, or unknown identifiers never fail decoding.
   - Disabled sources execute no subprocesses and read no files during refreshes, background polling, panel opens, snapshot dumps, or diagnostics collection.
   - Enabling `disabledSources` cancels matching in-flight tasks, clears cached snapshot data immediately in memory and on disk, and re-enabling triggers a fresh refresh.

4. UI and diagnostics visibility
   - Add a `Data Sources` section near the top of `SettingsView` with each source's logo, name, short status (`Connected`, `Not Installed`, `Off`, or short error text), and an immediate toggle.
   - Hide not-installed and disabled sources from `FocusAggregator`, the menu bar averages, panel views, detail sidebar navigation, overview totals, timelines, and source summary cards.
   - Show calm empty states when all quota sources are missing or disabled, and report `Not Installed` or `Off` without error styling on the diagnostics page.

## Consequences

- Clean machines with only a subset of tools show no errors for absent tools while automatically picking up tools installed later.
- Disabled sources are guaranteed silent at both process and file-I/O boundaries without discarding saved pins or custom multipliers.
