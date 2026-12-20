# ADR-0001: Read-only access to all data sources

## Status

Accepted (2026-12-06)

## Context

All the data Quota reads belongs to other tools. This includes ocx accounts and usage, the local records of Codex and Claude Code, and the Antigravity and Cursor databases. These tools read and write the same files while Quota runs. If Quota writes one wrong byte, refreshes the wrong account, or reads a credentials file, the user bears the consequences.

## Decision

- Subprocesses may run only a few allowlisted commands, with hard-coded arguments. The list is in AGENTS.md.
- SQLite databases are opened only with `SQLITE_OPEN_READONLY`, through the `ReadOnlySQLite` wrapper. Database files are never copied.
- Quota does not read credentials, tokens, or auth files. Source readers contact no remote endpoints directly. Later decisions allow the [updater](0020-in-app-updates.md) to read GitHub Releases and the [companion publisher](0022-iphone-companion-cloudkit.md) to access private CloudKit records. External tools may use the network during quota checks.
- Only `CodexRolloutReader` reads Codex rollout logs, and it parses only token metadata.
- `scripts/audit-readonly.sh` enforces these rules with static checks. It must pass before every commit.

## Consequences

- Some data is unavailable. For example, Grok Build per-day tokens exist only on the server.
- Deep probes of upstreams append `--refresh` only when the user explicitly triggers them.
- Adding a new data source requires updating the red lines in AGENTS.md and the audit script first.
