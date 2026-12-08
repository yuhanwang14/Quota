# ADR-0004: Split Codex native and ocx usage at display time with the same cutoff

## Status

Accepted (2026-12-07)

## Context

After Codex was connected to ocx, the same requests appear both in ocx and in the local Codex logs. The two must be split at the same moment, or usage is counted twice. The start of the full ocx history moves later over time, and the cutoff moves with it. An earlier attempt published scan results and ocx reports in pairs. The state became complex, and a review found several paths where old and new data mixed or where the display got stuck on old data.

## Decision

- `CodexRolloutReader` scans only threads created before the cutoff, and caches the exact timestamp of every event. Threads that cross the cutoff are included, and their events after the cutoff are filtered out at display time.
- `OverviewReport` derives the cutoff from the full ocx report it is currently using, and counts only Codex events with timestamps earlier than the cutoff.
- Without a full ocx report, it uses the last known cutoff. If there has never been one, all Codex usage is counted.
- When the cutoff moves later, an incremental scan reads only the threads that newly fall into range.

The scan range was once widened to two days past the cutoff to reduce rescans. That made Quota decompress huge threads created after the cutoff as well. They exceeded the 512 MB limit, so every refresh reported an error and retried. The scan was changed back to cover only threads before the cutoff.

## Consequences

- Both sides always use the same cutoff, so nothing is counted twice.
- Until the incremental scan finishes, the Overview page may temporarily undercount some Codex usage. It never overcounts.
- Legacy thread cumulative totals, a missing zstd, and single-file failures are each isolated, and none of them affects publishing of ocx data.
