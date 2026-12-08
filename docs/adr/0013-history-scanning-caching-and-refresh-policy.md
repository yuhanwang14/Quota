# ADR-0013: Local history scanning, cache migration, and refresh scheduling policy

## Status

Accepted (2026-12-07)

## Context

Quota must keep the UI responsive and the data consistent at launch, on wake, on time zone changes, when permissions on some files are restricted, and as the cache format evolves. Rescanning whole databases or clearing the cache outright makes data briefly disappear or loses existing statistics. Coupling the cache to view-layer context also increases the cost of invalidation.

## Decision

1. Antigravity local database scanning and fault tolerance (`AgyTokenHistoryReader`)
   - By default it scans the five directories `antigravity-cli`, `antigravity`, `antigravity-ide`, `antigravity-backup`, and `antigravity-acp` in that order. A `.db` file with the same name counts as the same conversation, and only the first copy found takes effect.
   - When it decodes `gen_metadata` protobuf, it accumulates enum mappings in a temporary list first, and writes them to the dictionary only after the whole block decodes successfully.
   - When reading a single database fails, its old results and old file fingerprint stay in the cache. A partial error therefore never clears existing data, and the next scan retries that file.
2. Codex rollout scan range and per-file cache isolation (`CodexRolloutReader`)
   - Once an unbounded scan has completed, `CodexRolloutReader.needsRescan` relies only on filtering events in memory by the new cutoff and does not reread the disk. Switching from a bounded scan back to an unbounded scan does trigger a rescan, to fill in threads beyond `scanUpperBound`.
   - After opening a read-only file descriptor, it rechecks whether the per-file cache hits, using the device number, inode, and modification time from `fstat`.
   - After 5-tuple deduplication, the streaming parser drops context-compaction snapshot events whose input and output are both 0. The per-file cache records only the models declared in the file and exact Unix timestamps. This decouples it from `threads.model`, the cutoff, the time zone, and the price table version.
3. Snapshot cache version migration (`SnapshotCacheStore.load()`)
   - For unversioned old caches with `ocxDerivedCostVersion == 0`, the recomputed results are kept and `fetchedAt` is cleared, so the next refresh fetches complete rows again.
   - The schema 7 migration resets the `ocxUsage*` state outright to trigger a clean refetch, and keeps account quotas and local history. Migrations from schema 2 through 6 keep the redacted quotas and non-agy token history, and restore missing native cost fields.
4. Coordinator lifecycle and time zone consistency (`RefreshCoordinator`, `DetailDiagnosticsCoordinator`)
   - `RefreshCoordinator` staggers the cold start (ocx quotas fire at 0 seconds, agy quotas after a 0.5 second delay). After the system time zone changes, it marks the rolling ocx caches from the old time zone as expired before broadcasting, so old buckets do not mix in. After a fetch completes, it always stamps `generatedLocalDay` from the report's own `generatedAt` and the time zone at the moment the query started.
   - When the `ocxAll` cutoff from a concurrent fetch goes beyond this round's `scanUpperBound`, it adds one incremental Codex scan. When `zstd` is missing or a partial read error occurs, it keeps the existing cache results and does not advance `fetchedAt`.
   - When the detail window is already open, `DetailDiagnosticsCoordinator.onDetailWindowOpened()` reuses the current session and generation number, so in-flight source queries and diagnostic tasks are not cancelled.

## Consequences

Across midnight, across time zones, with partial permission errors, and through version upgrades, history statistics and cache state transition smoothly without losing existing valid data. Unnecessary disk decompression and repeated network/process calls are also avoided.
