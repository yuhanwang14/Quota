# AGENTS.md

Quota is a read-only macOS menu bar app. It aggregates quota, usage and estimated cost at API list prices for opencodex (ocx), Antigravity (agy), Codex, Claude Code, Claude Desktop, Cursor, VS Code, CC Switch, OpenCode, Pi and local Splash inference. This file is for every agent that works in this repository, including Codex, agy and Claude Code. When the task instructions conflict with this file, the task instructions take precedence.

Before you make changes, read README.md, docs/architecture.md, docs/data-sources.md, docs/cost-estimates.md, and the decision records in docs/adr/ that relate to the change.

## Build and checks

Run builds and tests one at a time. On a shared machine, you can serialise these commands with a local task lock.

| Check | Command |
| --- | --- |
| Compile with zero warnings | `swift build --build-system swiftbuild -Xswiftc -warnings-as-errors` |
| Unit tests, all passing | `swift test --build-system swiftbuild --no-parallel` |
| Read-only red line audit | `./scripts/audit-readonly.sh` |
| Comment ratchet check | `python3 scripts/lint-comments.py` |
| String localization check | `python3 scripts/lint-strings.py` |
| README release, source and image consistency | `python3 scripts/check-readmes.py` |
| Companion field inventory | `python3 scripts/check-companion-fields.py` |
| Marketing version and IPA checks | `python3 scripts/check-ios-sdk.py --self-test` |
| Snapshot of real data on this machine (optional, local only) | `.build/debug/Quota --dump-snapshot` |
| Packaging | `./scripts/build-app.sh --debug` or `--release`, add `--install` for a first install. Replacing an existing copy requires explicit `--install --replace`. Test the installer only with `python3 scripts/install-app.py --self-test build/Quota.app`. Set `QUOTA_PROVISIONING_PROFILE` to a Developer ID provisioning profile and pass `--sign` with a Developer ID identity to sign with the CloudKit entitlements |

Pass the checks through the IPA self-test before committing. For cross-platform changes, follow the simulator and synthetic data steps in [CONTRIBUTING.md](CONTRIBUTING.md). The snapshot output must not contain `@`, `sk-`, `****` or `/Users/`. Tests run serially because several of them check process-wide state such as open file descriptors and child processes. Changes to the protected main branch use pull requests. A new `VERSION` triggers a Mac release on merge. TestFlight requires a separate dispatch. Follow [the release guide](docs/releasing.md).

When a change affects counts or costs, verify the results with synthetic fixtures. Maintainers can also compare snapshots from before and after the change on their own machine with the same data. Snapshots contain personal usage. Do not commit them to the repository.

## Read-only red lines

Violating any of these rules is a severe defect. `scripts/audit-readonly.sh` checks most of them.

- Subprocesses are limited to the calls below. Their arguments are hard-coded as an allow-list.
  - `ocx account list --quota --json`, with `--refresh` appended when the user explicitly requests a deep refresh
  - `ocx usage --range <today|7d|30d|all> [--surface <all|codex|claude|grok>] --json`
  - `ocx usage --range <today|7d|30d|all> --surface <all|codex|claude|grok> --since <Int64> --until <Int64> --json` for a fresh range or a single local day. Quota computes both inclusive bounds in epoch milliseconds, using zero as the lower bound for all history, and requires the reply to acknowledge them. No user-supplied arguments.
  - `agy usage --json`
  - `agy usage --json` for each extra agy account found by `AgyAccountDiscovery`, with `HOME=<account home>` and `AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1` added to the usual subprocess environment. The account home is `~/.agy-accounts/accounts/<name>/home`.
  - `/bin/zsh -lic 'command -v ocx; command -v agy'` during path discovery
  - `zstd -dc`, called only from the fixed launch function in `CodexRolloutReader`. Its standard input is a rollout file descriptor that is already open and validated. zstd is probed statically, and only in /opt/homebrew/bin, /usr/local/bin and /usr/bin.
  - `/usr/bin/hdiutil attach -nobrowse -readonly -noautoopen -mountpoint <fresh temp dir> <dmg path>`, called only from `UpdateInstaller` through `WhitelistedInvocation.hdiutilAttach`
  - `/usr/bin/hdiutil detach <mount dir>` (retried once with `-force`), called only from `UpdateInstaller` through `WhitelistedInvocation.hdiutilDetach`
- Do not read `~/.opencodex/admin-api-token`, `runtime-port.json`, `auth.json`, `local-credentials.json` or any auth, credential or token file.
- In an extra agy account's `.gemini/antigravity-cli`, read only `conversation_summaries.db` and `conversations/*.db`. Discovery of `~/.agy-accounts` only checks that directories exist.
- Under `~/.agy-accounts/state/plans`, read only `main.json` and `<name>.json` for discovered extra accounts, and only through `AgyPlanFile`. Check every path component below `~/.agy-accounts` without following symbolic links, open read-only with `O_NOFOLLOW`, reject files over 4 KB and accept only the fields `account`, `plan`, `maskedEmail` and `capturedAt`. Never write to this directory.
- For [Splash](docs/adr/0030-unified-splash-usage.md), read only the fixed Qwen installation metadata and completion log. Never probe a model endpoint, run a local service command or send a control request. Fold completed requests into normal usage and exclude the exact proxy copy.
- Always open SQLite with `SQLITE_OPEN_READONLY`. The code contains no write statements and never copies database files. `FileManager.copyItem` is used only in `UpdateInstaller` to copy `Quota.app` from a mounted release DMG. `immutable=1` is used only when a normal read-only open fails on a WAL database that was closed cleanly. In that case the inode, size and modification time are checked before and after the read. The implementation is in `ReadOnlySQLite`.
- In Cursor's state.vscdb, query only rows in `cursorDiskKV` with keys starting with `composerData:`. Project only the creation timestamp and aggregate counts. Never select the raw value or any text content.
- Read only summary tables and per-step usage metadata in the five fixed Antigravity history directories. The extra-account rules above still apply.
- Under `.claude/projects`, parse only assistant metering fields, entrypoint, timestamp, message ID and request ID from project and subagent JSONL files. Never retain identifiers outside the in-memory deduplication pass. Treat a shared Claude Code and Desktop history as one reader.
- For Claude Code activity days, decode only `timestamp` from `.claude/history.jsonl` and query only `user_prompts.created_at_epoch` from `.claude-mem/claude-mem.db`. Keep distinct local dates in memory. Never infer token counts, requests or costs from them. Exclude these dates from caches on disk and companion data.
- For VS Code, limit reads to chat session metadata in the User workspace and empty-window chat session directories. For Pi, read assistant token counters in `.pi/agent/sessions`. Never decode chat content, tool arguments or environment fields. Open each path component without following symbolic links and bound file, line and aggregate sizes.
- For OpenCode, only query the designated model, provider, timing and token JSON fields in the `message` table of `.local/share/opencode/opencode.db`. For CC Switch, only query numeric metering data, model, application and timestamp from the local `.cc-switch/cc-switch.db` proxy log. Ignore imported session copies. Never query settings, providers, accounts or credential tables.
- Only `CodexRolloutReader` reads `~/.codex/sessions` and `~/.codex/archived_sessions`. It locates files through the threads table in `state_*.sqlite` and opens them level by level with `openat` from a root directory descriptor. It parses only the token metadata in `session_meta`, `turn_context` and `event_msg/token_count` lines. Conversation content, cwd and instruction text are never read, cached or displayed.
- Network access is limited to the GitHub updater, the ECB reference rate reader and the iPhone companion publisher. The publisher is the only network write.
- Only `Sources/QuotaCore/Pricing/ExchangeRateClient.swift` may fetch the ECB daily reference table. Use one fixed HTTPS GET only when a missing USD amount needs conversion. Send no account, model, usage, currency selection, cookies or credentials. Refuse redirects, bound time and bytes, and validate rates before caching. Never fetch during builds or automated tests. See [ADR 0046](docs/adr/0046-usd-reference-rates.md).
- Updater network calls are allowed only in `Sources/QuotaCore/Updater/UpdateNetworkClient.swift`, supported by `Sources/QuotaCore/Updater/UpdateFeed.swift`, `Sources/QuotaCore/Updater/UpdateInstaller.swift` and `Sources/Quota/App/AppUpdateController.swift`. It uses an ephemeral `URLSession` (no cookies, no URL cache) with HTTPS GET only, sends no user data (only `Accept: application/vnd.github+json` and `User-Agent: Quota/<current version>`), fetches only `https://api.github.com/repos/yuhanwang14/Quota/releases/latest` and assets matching `https://github.com/yuhanwang14/Quota/releases/download/...`, and allows redirects only over HTTPS to `github.com`, `objects.githubusercontent.com` and `release-assets.githubusercontent.com`. Nothing happens over the network when `automaticallyChecksForUpdates` is off unless the user presses `Check for Updates` or `Check for Updates…`.
- In `Sources/`, only `Sources/Quota/Sync/CompanionCloudSync.swift` imports CloudKit or names CloudKit types. It writes one record per Mac to the private database of `iCloud.com.yuhanwang.quota`, keeps the payload in `encryptedValues`, and creates `CKContainer` only after `CompanionSyncEligibility` confirms that the running binary carries the iCloud container entitlement. Local ad-hoc builds never sync. Publishing stops when `companionSyncEnabled` is off. See [ADR 0022](docs/adr/0022-iphone-companion-cloudkit.md).
- The companion payload is a `CompanionSnapshot` built by `CompanionSnapshotProjector` and encoded by `CompanionSnapshotCodec`. Never sync `CoordinatorSnapshot`, the `--dump-snapshot` output, caches, preferences, diagnostics, local paths, emails, API keys, masked key fragments, account id prefixes or local agy account folder names. Account names are masked email names, vendor names or companion labels built from the plan or provider and a hash of the account id. Disabled and not-installed sources stay out of the payload. Text that fails codec validation is masked, truncated or dropped.
- All other source files make no network calls (`URLSession`, `NWConnection`, CloudKit and similar). The app has no entry point that opens the ocx console.
- Account emails, API keys and their masked strings, and local paths never reach the UI, the cache, the snapshot output or the companion payload. All external text goes through `TextSanitizer`.

## Code style

- Swift 6 language mode with strict concurrency and zero warnings. The deployment target is macOS 26.0. Avoid APIs that are only available in later versions.
- Zero third-party dependencies. Do not install Homebrew packages. Builds and tests run without network access. Release packaging alone uses a temporary Python environment with hash-checked wheels. See [ADR 0037](docs/adr/0037-verified-releases.md).
- Decode JSON leniently. Fields are optional. Unknown providers and unknown fields do not cause errors. A parse failure in a single account or a single row does not affect other data.
- Accumulate tokens and amounts with `SaturatingMath`. Before converting a Double to an integer, check that it is finite and in range.
- Tests use synthetic data only. Fixtures go in `Tests/QuotaCoreTests/SyntheticFixtures/`. Do not change existing synthetic fixtures. Create a new fixture when you need one.
- `scripts/gen-price-catalog.py` generates `Sources/QuotaCore/Pricing/ModelPriceCatalog+Entries.swift` from the price data under `pricing/`. To change prices, edit the data or the generator and then regenerate. docs/cost-estimates.md describes the process.

### No comments

Do not write comments in code. Express intent through naming, types and structure.

- Write non-obvious design decisions as ADRs in docs/adr/. Use the next number in sequence and follow the format of the existing files.
- Track compromise implementations made to keep to a schedule in a GitHub issue. Leave no explanation in the code.
- `scripts/lint-comments.py` runs a ratchet check against `scripts/comment-baseline.json`. The comment count of each file can only go down, and new files must have zero comments. After deleting comments, run `python3 scripts/lint-comments.py --update` to tighten the baseline.
- The only exceptions are `swift-tools-version` on the first line of `Package.swift` and the shebang on the first line of scripts.
- To clean up existing comments, use the delete-comment skill in this repository. See .agents/skills/delete-comment/SKILL.md.

### Documentation

- When a shared model, codec or projection changes, review the destination and redaction rules in [the companion data inventory](docs/companion-data.md). Check backward compatibility before changing the table.
- Documentation is written in English. This covers README.md, docs/, ADRs, CONTRIBUTING.md, SECURITY.md, AGENTS.md, skill files and GitHub templates.
- Use English UI names in English documentation and Simplified Chinese UI names in README.zh-CN.md and docs/privacy.zh-CN.md. Follow the terminology in [docs/glossary.md](docs/glossary.md), which is the only bilingual document. Do not add bilingual parentheticals.
- README.zh-CN.md is the Simplified Chinese README. Whenever README.md changes, update README.zh-CN.md in the same change.
- Keep sentences short. Do not use semicolons.

### UI copy

- Put every new or changed user-facing string in the target's String Catalog (`Localizable.xcstrings`) with `en` as the development language, and translate both `en` and `zh-Hans` with state `translated`. Follow the terminology in [docs/glossary.md](docs/glossary.md).
- Do not put Chinese string literals in non-test Swift files under `Sources/` or `iOS/`. Only the centralized exact-match allowlist in `scripts/lint-strings.py` is permitted for legacy snapshot label compatibility.
- Keep UI copy short in both languages and do not use semicolons.
- Show tokens in K, M and B units.
- Do not show small hint, reminder or metric-definition text. Build the information into the design instead, for example with colour, segmented bars, status icons, the ~ before estimated amounts, or a hover tooltip. Only errors, data source read failures, quota alerts and empty states appear directly as text.
- Use orange only for quota alerts and errors. Claude's brand orange is a data colour. The star on starred accounts keeps its current colour.

## Working with agy

When you dispatch a task, set the working directory to this repository and ask agy to read AGENTS.md first. agy only edits the working tree. The orchestrator reviews, checks and commits the changes.

## Commits

- Write commit messages in English, as one line that summarises the batch of changes.
- The main branch is main.
