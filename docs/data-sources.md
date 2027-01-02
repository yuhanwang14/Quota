# Data sources

Quota gathers account limits and usage from the tools on the Mac. All data collection is read-only and makes no network requests unless the user explicitly runs a deep refresh via `ocx`. Subprocess arguments and readable files follow an allow-list. Network code in Quota is limited to the built-in updater (`UpdateNetworkClient`), which performs HTTPS GET checks against GitHub Releases (`yuhanwang14/Quota`) with no user data, and the iPhone companion publisher (`CompanionCloudSync`), which writes a summary projected from the data below to the user's CloudKit private database. See the read-only red lines in [AGENTS.md](../AGENTS.md), [ADR 0020](adr/0020-in-app-updates.md) and [ADR 0022](adr/0022-iphone-companion-cloudkit.md).

The quota timestamp reflects the oldest successful reading still on display. Hidden sources and empty results do not affect it. A new reading for one account cannot renew a different account's cached quota.

## OpenCodex

OpenCodex (`ocx`) is a local proxy for multiple accounts. Quota can read the other sources on this page when OpenCodex is absent.

| Purpose | Command |
| --- | --- |
| Quota | `ocx account list --quota --json`. A deep refresh adds `--refresh`, which makes ocx probe upstream again |
| Calendar usage | `ocx usage --range <today\|7d\|30d\|all> --surface <all\|codex\|claude\|grok> --since <ms> --until <ms> --json` |
| Compatibility | `ocx usage --range <today\|7d\|30d\|all> --surface <all\|codex\|claude\|grok> --json` |

Quota uses inclusive epoch milliseconds for the selected range and each local day. A custom response must confirm the bounds, range and surface. The all-time query starts at epoch zero and uses the observed history boundary to limit daily reads. Quota skips the named-range cache, which can still reflect a previous update or a different time zone. On older clients that explicitly reject these flags, Quota checks the returned local dates and midnight before using a named range. Update OpenCodex for full calendar support.

The first history scan can take longer than a current-day refresh. Subsequent refreshes reuse completed days and check their totals against a fresh range. See [ADR 0042](adr/0042-local-calendar-reports.md).

- Quota results map to `QuotaAccount`. This includes the used fraction and reset time of each quota window, the account pool and whether the account is in use. The labels and masked strings of API key accounts are neither displayed nor cached.
- Accounts other than API keys are named by the masked local part of their email. Custom labels set in ocx are not shown. See [ADR 0019](adr/0019-plan-tier-badges-and-agy-plan-files.md).
- Usage results have summary, days (with a per-day per-model breakdown), models, providers, apps and accounts layers, and Quota keeps all of them. At every layer, the amount ocx reports is stored unchanged as the native amount. Quota computes supplements and actual spend separately. See [cost-estimates.md](cost-estimates.md).
- [Quota by service](quota-services.md) groups each account under the service that reports it. A Cursor account can have several limits and fund requests for several model families. Additional services without readings or account problems stay hidden. Balances, credits and unlimited plans keep their units. Quota never subtracts usage estimates from a wallet.
- Usage groups requests by model. An unrecognised route can inherit a known resolved model. A known requested model keeps its family, even if a different gateway handled it. See [ADR 0031](adr/0031-model-family-usage.md).
- Coverage equals the requests ocx has metered divided by total requests. Requests for which upstream reported no tokens count as Unreported. Requests that ocx estimated count as Estimated.
- Output speed uses `throughputOutputTokens` and `throughputDurationMs` from the summary. When a model row has only a speed, Quota divides the output tokens by the speed to derive the timed seconds, which then enter the weighting.
- 7-day and 30-day reports record the date and time zone they were generated in. After midnight passes or the time zone changes, they count as expired and are queried again.

## Antigravity

| Purpose | Source |
| --- | --- |
| Quota | `agy usage --json` |
| Conversations and workspaces | `conversation_summaries.db` in the same five roots as step history. Prefer the CLI copy for duplicate conversation IDs. |
| Per-step tokens | `conversations/*.db` in the five directories antigravity-cli, antigravity, antigravity-ide, antigravity-backup and antigravity-acp under `~/.gemini/` |

Per-step tokens come from the `metadata` column of the `steps` table in each conversation database. This column holds protobuf data. `ProtobufWireDecoder` decodes only the fields below.

| Field | Meaning |
| --- | --- |
| 1 | Creation time of the step |
| 7 | Generation end time |
| 9.2 | Non-cached input tokens |
| 9.3 | Output tokens, thinking included |
| 9.4 | Cache write tokens |
| 9.5 | Cache read tokens |
| 9.9 | Thinking tokens |
| 9.11 | Response ID, used for deduplication |

The model comes from the model enum and model ID in the `gen_metadata` table. When a conversation database with the same name appears in more than one directory, only one copy is read. Each nonempty response ID counts once within that conversation. An ID reused in another conversation is independent. A renamed database copy has a different conversation name and can therefore contribute twice. Keep renamed backups outside the scanned directories. Each step is priced at that day's price.

Speed equals the step's output tokens divided by the time from creation to generation end, which includes the wait for the first token. Only steps with a duration between 0.05 seconds and 30 minutes, valid nanosecond fields and output greater than 0 enter the calculation.

When a conversation database in WAL mode has been closed cleanly, a normal read-only open fails. Only then is it opened with `immutable=1`. The file identity is checked before and after the read, and the result is discarded if anything changed.

### Extra agy accounts

A separate personal launcher keeps extra Google accounts signed in to agy next to the primary account. The primary account uses the real home and its login in the macOS keychain. Each extra account `<name>` has its own home at `~/.agy-accounts/accounts/<name>/home`. See [ADR 0018](adr/0018-multiple-agy-accounts.md).

| Purpose | Source |
| --- | --- |
| Discovery | Directories `~/.agy-accounts/accounts/*/home` whose home contains `.gemini/antigravity-cli` |
| Quota | `agy usage --json` with `HOME=<account home>` and `AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1` added to the usual subprocess environment |
| Conversations and workspaces | `<account home>/.gemini/antigravity-cli/conversation_summaries.db` |
| Per-step tokens | `<account home>/.gemini/antigravity-cli/conversations/*.db` |

- Names must match `[a-z0-9][a-z0-9_-]{0,31}`. The name `main` is reserved for the primary. Discovery only checks with `lstat` that directories exist, and silently skips an account when `accounts`, `accounts/<name>`, `<name>/home`, `home/.gemini` or `home/.gemini/antigravity-cli` is a symbolic link.
- In an extra account's `antigravity-cli` directory, Quota reads only the two history sources above, with the same read-only SQLite rules. Each open goes through the `ReadOnlySQLite` containment guard with that `antigravity-cli` directory as the containment directory, like the primary's `.gemini` folders, so a symlinked database or sidecar is rejected before SQLite opens it. The credential files next to them are never opened.
- The pools of an extra account get the ids `agy-<name>:<group>`. The primary keeps `agy:<group>`, so stars and plan multipliers saved before still apply. Error messages name an extra account `agy · <name>`.
- History from all accounts merges into Antigravity. The primary is read first and extra accounts follow in name order. A conversation id that appears in more than one account counts once.
- Extra accounts refresh together with the primary agy quota, with at most 4 agy processes at a time. A failing account shows its own read failure and keeps its cached values. Backoff starts only when every account fails.

### agy plan files

The same launcher records the plan and masked email of each agy account. Quota uses them to name the account, show its plan badge and weight its Gemini quota. See [ADR 0019](adr/0019-plan-tier-badges-and-agy-plan-files.md).

| Purpose | Source |
| --- | --- |
| Plan and masked email of the primary | `~/.agy-accounts/state/plans/main.json` |
| Plan and masked email of an extra account | `~/.agy-accounts/state/plans/<name>.json` for each discovered account |

- Each file is one JSON object with exactly `account`, `plan`, `maskedEmail` and `capturedAt`. `maskedEmail` holds only the first character of the email's local part, `***` and its last character. It never contains `@` or the domain.
- Only `AgyPlanFile` reads these files. It checks `state`, `plans` and the file one level at a time with `fstatat` and `AT_SYMLINK_NOFOLLOW`, then opens each read-only with `openat` and `O_NOFOLLOW`. A symbolic link at any level is rejected. Files over 4 KB, files that are not regular and files with any other key or an invalid field are ignored.
- `plan` has at most 64 characters. `maskedEmail` must match `^[^@\s*]{1}\*\*\*[^@\s*]?$`. Both pass through `TextSanitizer`.
- The files are read again on every agy quota refresh. A missing or invalid file means an unknown plan. The account is then named `agy` for the primary or by its account name, and its Gemini pool counts as 1.
- Gemini pools count as 20 for `Google AI Ultra` or `Ultra`, and 1 for `Google AI Pro`, `Pro`, `Free`, `Antigravity Starter Quota` and unknown plans. Letter case does not matter. Claude and GPT pools always count as 1. Multipliers set in settings still win.

## Codex

Codex usage from before Codex was connected to ocx exists only in local logs.

1. Take the thread list and the rollout file paths from the threads table in `~/.codex/state_*.sqlite` (the one with the highest version number). Only threads created before the cutoff are taken.
2. Rollout files are in `~/.codex/sessions` or `~/.codex/archived_sessions` and can be `.jsonl` or zstd-compressed `.jsonl.zst`. They are opened level by level with `openat` from the descriptors of the two root directories. The last level uses `O_NOFOLLOW` and `O_NONBLOCK`, and after the open, `fstat` confirms that the file is a regular file. For a compressed file, the descriptor goes to `zstd -dc` as standard input. The default decompression limit is 512 MiB per file. A thread created before the cutoff and updated at or after it can be read up to 1 GiB. Both limits retain the 10-second timeout and 4 MiB line cap.
3. Only three line types are parsed. `session_meta` provides the thread ID and `forked_from_id`. `turn_context` provides the model. `token_count` in `event_msg` provides the cumulative usage and the usage for that event.
4. Deduplication has three steps. Within one file, events with the same cumulative usage are kept only once. Events with both input and output at 0 are snapshots produced by context compaction and are dropped. A forked thread copies the events of its parent thread, so Quota walks up the `forked_from_id` chain and skips any event whose cumulative usage already appeared in an ancestor thread.
5. The parse result of each file is cached by path hash, size, modification time, device number and inode. When the file has not changed, it is not decompressed again. The cache holds only timestamps, models and token counts.

### Cutoff with ocx

Native Codex and ocx record different periods of the same Codex requests. They must be split at the same moment, or usage is counted twice.

- The cutoff is derived from the ocx all-time report currently on display. It uses the earlier of local midnight on the first covered day and the snapshot start in the report’s time zone. Empty padding before a known boundary cannot move the cutoff. Without that boundary, Quota strips empty padding introduced by its own fallback scan and keeps the first covered date supplied by a legacy source.
- The overview counts only Codex events with timestamps before the cutoff and leaves the ocx part unchanged. Both sides always use the same cutoff.
- Without an ocx all-time report, the last known cutoff from the cache is used. When there is none at all, all Codex usage is counted.
- When the start of ocx history moves later, the cutoff moves with it and an incremental scan runs automatically. The scan reads only the threads that newly fall into range and reuses the cache for files that were already parsed.

When zstd cannot be found, the Native Codex page shows the cumulative thread tokens from the threads table instead. This number includes repeated context and has no input and output split. It is not included in the overview totals.

## Claude Code

Quota reads archived totals from `~/.claude/stats-cache.json` and recent usage from assistant records under `~/.claude/projects`. The project reader also works when there is no archive.

- `modelUsage` holds each model's totals for input, output, cache reads and cache writes. Cost is computed from these totals.
- `dailyModelTokens` has only non-cached tokens per model per day. To chart daily data, each model's cache tokens and cost are allocated to days in proportion to that model's daily non-cached tokens. Integers use the largest remainder method, so the daily values add up exactly to the totals. Allocation happens by raw model name first, and the results are then merged by canonical name.
- Session count, message count, tool calls and the 24-hour distribution come from `totalSessions`, `totalMessages`, `dailyActivity` and `hourCounts`.
- This cache has no count of all API requests. Messages, tool calls and web searches each count different events. Days with tokens still count as active days. Quota shows a dash for missing counts and labels a subtotal from other sources **Known requests**. Request coverage only includes sources with request counts.
- The newest valid cache watermark or last day of token coverage bounds the archive. For a nonempty archive, only newer project records enter the report. Quota compares the response’s UTC date with this archive watermark before grouping accepted timestamps by the Mac’s local date. Changing time zones cannot move an already archived response back into the live stream. In its absence, all available dated responses are eligible.
- The reader scans project JSONL files and the `subagents/agent-*.jsonl` files under each session. It uses the entry point, timestamp, request ID, message ID, model and token counters. It merges repeated observations by ID and keeps the largest complete measurement. See [Anthropic’s usage guidance](https://code.claude.com/docs/en/agent-sdk/cost-tracking).
- The `claude-desktop` entry point gets a separate **Claude Desktop** page. Both switches control the same reader. Turning either one off excludes its records. Turning both off skips the project directory. The historical archive has no separate desktop totals.

### Active days on Mac

When Claude Code is enabled, its report counts each local day with metered usage or activity once. The archive provides dated message, session and tool counts. Quota also decodes only the top-level `timestamp` from `~/.claude/history.jsonl` and selects only `user_prompts.created_at_epoch` from the optional `~/.claude-mem/claude-mem.db`. Both timestamps are in milliseconds. Quota groups them in the Mac’s current time zone. Dates already grouped in the archive keep their original labels.

A claude-mem timestamp is indirect evidence of activity. It cannot establish which model ran or how many requests succeeded. These extra dates affect only the Claude Code active-day count. They never create calendar values, requests, tokens or costs. Quota skips a history file over 32 MiB, lines over 4 MiB and a database result over 300,000 rows. Losing one input leaves the other sources available.

## Cursor

- Quota counts keys with the `composerData:` prefix in `cursorDiskKV` in `~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`. Only creation timestamps enter the monthly conversation chart. Records without a date still contribute to the record count.
- The AI code tracking count comes from `~/.cursor/ai-tracking/ai-code-tracking.db`.
- These counts describe activity. They cannot establish token volume or API requests. Cursor requests routed through OpenCodex appear in its usage, and an account there can provide quota.

## Other local clients

| Client | Local records | What counts |
| --- | --- | --- |
| OpenCode | `~/.local/share/opencode/opencode.db` | Assistant rows in `message` with per-model token counters and creation times |
| Pi | `~/.pi/agent/sessions` | Assistant response IDs, times, model, provider, input, output and cache counts |
| VS Code | `~/Library/Application Support/Code/User/workspaceStorage/*/chatSessions` and `globalStorage/emptyWindowChatSessions` under the same User directory | Restored JSON or JSONL requests with per-model `modelTotals` and timestamps. The number of chat turns cannot establish the number of API calls. |
| CC Switch | `~/.cc-switch/cc-switch.db` | Successful `proxy_request_logs` rows with `data_source = 'proxy'`. Imported session copies are excluded. |

The readers use bounded file and row counts. Missing or unsupported records do not generate usage. In-memory file stamps avoid decoding unchanged files. Timestamps are grouped in the Mac’s current time zone. A time zone change invalidates those aggregates. No transcript text, credentials or conversation identifiers enter the report.

In **All Sources**, the direct reader has priority over a matching CC Switch client, model and day. OpenCodex takes priority for an explicitly routed request with the same model and day. For reports spanning multiple apps, a matching app name alone is insufficient. Quota also compares per-day input, output and available request counts. These are aggregate comparisons. Clients with partially overlapping histories can still disagree. The individual source pages let you inspect the original counts. See [ADR 0041](adr/0041-local-client-usage.md).

## Splash

Quota automatically discovers Qwen4 35B under `~/Library/Application Support/Qwen4-Local`. It checks the model ID in `bin/selected.json`, the `bin/splash` executable and both Q5_K_M weight shards in `models/unbound`. Only file metadata is needed for the weights. Discovery does not contact the inference endpoint, start a process or change launch settings.

The only usage source is `logs/api-service.log` under the installation directory. Each complete Splash request contributes its input and output once, regardless of client, including Pi Agent. Cached input is already included in input. The API price is $0. The exact proxy route `qwen-local` with model `local/Qwen4-35B-A3B-Unbound` is excluded even if the native log is missing. Other cloud routes keep their existing prices.

The reader tracks file identity, offset and numeric aggregates in `~/Library/Caches/com.yuhanwang.quota/local-model-history-v1.json`. It re-reads the available log after replacement or truncation. Incomplete lines wait for the next read.

Splash can write a time of day without a calendar date. Quota bounds each run with file timestamps and observed clock rollovers. It can match a run to a unique day using both input and output volumes from the same OpenCodex route. A short initial run can also match an observed launch and the corresponding count on the first day. The local log supplies the actual totals. A remaining ambiguous run contributes to a period only if its entire possible interval fits. It never creates a speculative daily point.

Local Qwen appears in the same charts and rankings as other models. Select **Splash** in the Mac sidebar or overview source filter to inspect it. The switch in Settings controls counting. See [ADR 0030](adr/0030-unified-splash-usage.md).

## Optional sources and toggles

All sources are optional. Quota checks CLI availability, the supported installation or a local data root, as appropriate. Claude Desktop, OpenCode, Pi, VS Code and CC Switch appear when there is metered usage. An empty VS Code session directory does not add a sidebar item. Discovery runs again on refresh.

Turn a source off in **Settings → Data Sources** to remove it from the report and iPhone summary. A disabled source stays available in Settings for re-enabling. Dedicated readers stop when disabled. The two Claude entry points share one directory scan while either remains enabled.

Disabled and not-installed sources are also left out of the iPhone summary. While iPhone sync is on, Quota asks the coordinator for the four usage ranges every 5 minutes through the same entry point the panel uses, so each source keeps its own refresh limits and file stamp checks.

## Merging rules

- Usage of the same model is merged across account pools and providers. `ModelCanonicalizer` strips routing prefixes (for example `main/` and `p000001/`), date suffixes and reasoning effort suffixes to get the canonical name, then derives the display name. Merged rows can be expanded to show each source.
- In the provider table, Codex is merged into OpenAI and the Claude Code archive into Anthropic. Antigravity has its own row.
- Total tokens equal input plus output. Input includes cache reads. For OpenCodex and clients reporting separate cache writes it also includes those writes. Antigravity lists cache writes separately. Thinking tokens are already part of output and are not added again.
- When rows are merged, output speed is weighted as Σ timed output ÷ Σ timed seconds.
- Cache hit rate equals cache reads divided by observable input. The ocx model and provider rows use the observable input that ocx reports. Account pool rows use input including cache. App rows have no cache data and show —. Antigravity, native Codex and Claude Code each use their own input including cache. When several rows are merged, only the parts with known observable input are added up, so the numerator and the denominator use the same basis. Every row of the breakdown tables in the detail window has a Hit Rate column. Hovering over it shows cache reads, cache writes and observable input.
