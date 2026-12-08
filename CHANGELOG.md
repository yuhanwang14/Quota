# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-08

### Added

- **Menu bar styles.** Three selectable styles in settings with live previews from current data: provider rings with the average, rings with each provider's percentage inside, and the segmented logo gauge with today's token total. A coloured dot highlights accounts close to their limit, and Liquid Glass hover cards follow the cursor.
- **Plan-weighted quota.** Menu bar percentages for Claude, GPT and Gemini are weighted by plan capacity per quota window across starred accounts, with per-account multiplier overrides in settings.
- **Quota panel.** Liquid Glass drop-down panel listing every account's 5-hour, weekly and monthly quota windows and reset times, grouped by Codex, Claude, Antigravity and others under a one-line summary of today's requests, tokens and cost.
- **Usage panel.** Usage tab covering today, 7 days, 30 days (with a 7-day average) and all time (a GitHub-style activity calendar that switches to weekly bars with a 4-week average), with totals labelled on bars and per-source model hover cards.
- **Detail window.** Overview page with metric cards, a stats strip, daily activity and sortable, searchable breakdowns by model, provider, account pool and app, merging the same model across pools and providers. Includes per-source pages on the same template, data source diagnostics and settings with launch at login.
- **opencodex (`ocx`) data source.** Quota from `ocx account list --quota --json` (and `--refresh` on explicit deep refresh) and usage across all, codex, claude and grok surfaces from `ocx usage`.
- **Antigravity (`agy`) data source.** Quota from `agy usage --json`, conversation summaries, and per-step token counts and output speed from local protobuf conversation databases.
- **Native Codex data source.** Thread metadata from `~/.codex/state_*.sqlite` and token events from `.jsonl` and zstd-compressed `.jsonl.zst` rollout logs, split at the `ocx` history cutoff to prevent double counting.
- **Claude Code data source.** Model totals, activity counts and hour distribution from `~/.claude/stats-cache.json`, with daily cache tokens and costs allocated proportionally by non-cached daily tokens.
- **Grok Build (Cursor) data source.** Composer record counts from Cursor's `state.vscdb` and AI code tracking row counts from `ai-code-tracking.db`.
- **Cost estimates at API list prices.** API-equivalent pricing with effective dates, cache read and write rates, long-context tiers, `ocx` daily per-model cost supplements, DeepSeek actual spend from `ocx`, and unpriced and free model handling.
- **Read-only guarantees.** Zero network calls from the app, allow-listed subprocesses only, read-only SQLite access without copying databases, no credential file reads, and redaction of emails, keys and local paths through `TextSanitizer`.

[1.0.0]: https://github.com/yuhanwang14/Quota/releases/tag/v1.0.0
