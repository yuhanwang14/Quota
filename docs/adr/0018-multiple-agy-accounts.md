# ADR-0018: Multiple agy accounts

## Status

Accepted (2026-12-09)

## Context

A separate personal launcher (agy-accounts) keeps extra Google accounts signed in to agy at the same time as the primary account. The primary account uses the real home and keeps its login in the macOS keychain. Each extra account has its own home at `~/.agy-accounts/accounts/<name>/home`, with the same `.gemini/antigravity-cli` layout as the primary. agy reads an extra account's login only when it runs with that home as `HOME` and with `AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1`. Quota used to read only the primary account, so the quota and history of the other accounts were missing.

## Decision

1. Discovery (`AgyAccountDiscovery`)
   - Discovery lists `~/.agy-accounts/accounts`. It keeps names that match `[a-z0-9][a-z0-9_-]{0,31}`, other than the reserved `main`, whose home contains `.gemini/antigravity-cli`. An account is skipped silently when `lstat` finds a symbolic link at `accounts`, `accounts/<name>`, `<name>/home`, `home/.gemini` or `home/.gemini/antigravity-cli`.
   - `AgyExtraAccount` can only be created inside QuotaCore, so the `HOME` passed to agy always comes from discovery.
   - Discovery runs at the start of every agy quota refresh and every history read. Added and removed accounts appear without a restart.
2. Quota subprocess (`WhitelistedInvocation.agyAccountUsage`)
   - The arguments are the same `usage --json` as the primary. `environmentOverrides` adds exactly `HOME` and `AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1` to the usual subprocess environment.
   - Quota calls the located agy directly. The launcher's wrapper passes straight through to the real agy when `HOME` differs from the real home.
   - `scripts/audit-readonly.sh` pins the invocation cases, the argument lists and the environment overrides in `CommandRunner.swift`. Any other subprocess form fails the audit.
3. Account identity (`AgyQuotaMapper`)
   - Extra pools get the ids `agy-<name>:<group>` and the disambiguator `agy · <name>`. The primary keeps `agy:<group>` with no disambiguator, so saved stars, plan multiplier overrides and other preferences keep working.
   - Extra Gemini pools join the default focus like the primary Gemini pool. Starred pools in the Antigravity group are pooled by the existing capacity-weighted rule.
4. Refresh and failure isolation (`RefreshCoordinator`)
   - The agy quota task queries the primary and every extra account with at most 4 agy processes at a time. It applies each result as soon as it arrives.
   - Each extra account has its own `SourceFetchState` in `CoordinatorSnapshot.agyExtraAccounts`, keyed by name and persisted in the snapshot cache. A failure keeps that account's error and cached values and touches no other account.
   - Backoff is recorded only when every account fails. The next refresh is due one interval after the most recent success of any agy account. Without extra accounts both rules match the previous behaviour.
   - The agy track of the menu bar counts as offline only when an account that contributes data has an error. A signed-out extra account without data does not mark the track offline.
5. History (`AgyHistoryReader`, `AgyTokenHistoryReader`)
   - Readers built from a home directory append each extra account's `conversation_summaries.db` and `conversations` directory after the primary paths, in name order. Readers built with explicit paths do not discover accounts.
   - Each summary database and `conversations/*.db` opens only through the `ReadOnlySQLite` containment guard, with its `.gemini` folder (`antigravity-cli` for extra accounts) as the containment directory, so a symlinked database or sidecar is rejected before SQLite opens it.
   - Summary rows are deduplicated by `conversation_id` and the first copy wins. Token databases count each file name once, with primary directories first. Nonempty response IDs are unique only inside one conversation for counting purposes. Distinct database names stay separate, even when their bytes match. This avoids dropping unrelated usage across accounts. A renamed copy can count twice. AgyTokenHistoryTests exercises both boundaries.
   - A missing summary database is skipped. Any other summary read failure fails the whole read, so the previous summary stays on screen with the error.
   - The history stamp of the summary databases lists the extra account names. Adding or removing an account reloads the summary even when no database changed.

## Consequences

- Each extra account adds one agy process per refresh interval. The cap keeps a long account list from starting many processes at once.
- Token cache keys use the position of the directory in the scan list. Adding or removing an account rereads the databases of the accounts after it once.
- A corrupt summary database in one account stops summary updates until it reads again. Per-step token history keeps results per database and is not affected.
- The panel shows an extra account's read failure inside the Antigravity group with the account label, and an error banner when cached values exist, in the same way as for the primary.
