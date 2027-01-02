# ADR-0044 · Count Claude Code activity separately from metered days

## Status

Accepted. Extends [ADR 0041](0041-local-client-usage.md) and [ADR 0042](0042-local-calendar-reports.md).

## Context

The Claude Code statistics archive and project files can cover different time periods. Local history and the optional claude-mem database can retain timestamps after a project transcript disappears. A timestamp can support an active day even when the request count and token usage are unknown.

## Decision

- Read timestamps only when Claude Code is enabled. Keep distinct local dates in memory. Refresh each input independently when its file stamps or the reporting time zone change.
- In the Claude Code report, take the union of metered days, positive archive activity and the two sets of local dates. Apply the selected period and exclude future activity dates. Keep the archive’s original day labels.
- Count the additional days only in the existing active-day metric. Preserve the metered day count for daily cost averages and single-day chart behavior. Older summaries with no separate activity count treat every active day as metered.
- Exclude the local activity dates from combined reports, Claude Desktop, disk caches and companion payloads.

## Consequences

A day with only a timestamp can increase the active-day count while leaving its calendar cell unchanged. The absence of a timestamp cannot establish inactivity. If a measurement later appears for that date, it contributes to usage without counting the day twice. No model, request, token amount or charge is inferred from a timestamp.
