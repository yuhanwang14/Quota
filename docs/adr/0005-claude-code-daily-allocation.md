# ADR-0005: Allocate Claude Code daily data by non-cached share

## Status

Accepted (2026-12-07)

## Context

Claude Code's `stats-cache.json` holds only non-cached tokens per day per model. Cache reads, cache writes, and cost exist only as per-model totals. When the cache share is high, charting only non-cached tokens underestimates daily usage.

## Decision

For each raw model, cache reads, cache writes, and cost are allocated to each day by that day's share of the model's total non-cached tokens. Integers use the largest remainder method, so the daily values sum exactly to the total. Allocation runs on raw model names first, and the results are then merged by canonical name. The file has no request counts. Claude Code request counts are recorded as 0 and excluded from request totals and coverage. The allocation algorithm has a version number. When the version changes, the file is read again.

The implementation is in `ClaudeHistoryReader`.

## Consequences

- Daily figures are estimates. Totals and total cost are exact.
- On the Claude Code page, the request count, 已计量 (Metered), and output speed show —.
