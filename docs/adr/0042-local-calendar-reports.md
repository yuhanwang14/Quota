# ADR-0042 · Align usage with the Mac’s local calendar

## Status

Accepted. Extends [ADR 0035](0035-usage-evidence.md), [ADR 0036](0036-cache-generations.md) and [ADR 0041](0041-local-client-usage.md).

## Context

After travel a long-running proxy can still calculate its named ranges in the previous time zone. A cached reply can also carry a fresh generation timestamp. Matching the start of a week alone misses a clock change inside that week. Two locations on opposite sides of the date line can even have the same midnight instant but different date labels. Filtering mismatched dates can hide valid usage.

## Decision

- Use the Mac’s current time zone for all timestamped evidence. Resolve local midnights with calendar arithmetic. The last millisecond before the next midnight belongs to the earlier day. A source that records only a date retains that date.
- Request explicit inclusive bounds through the allow-listed OpenCodex usage command. Verify the response’s range, surface, bounds and custom-window acknowledgement. A one-day total gets its date from the requested interval. Keep the complete range response for provider, application and account details.
- Share closed days by surface, time zone and exact bounds. Refresh the open day. Compare requests, token totals, per-model input and output, cache reads and writes and native cost with the fresh range. Discard affected days and retry once on disagreement. Surface an error if reconciliation still fails.
- The initial all-time read uses epoch zero. Derive the daily scan start from the snapshot window. When this metadata is unavailable, allow two days before the first observed date for a possible date-line crossing. Exclude that empty padding from Codex coverage. Without evidence of OpenCodex coverage, keep the existing fallback rules for local Codex.
- Preserve a stable UTC archive boundary for Claude Code. Group new timestamped responses only after applying that boundary. Rebuild incompatible local caches on travel and ignore late completions from the previous zone.

## Consequences

Initial history reconstruction costs more than reading a named range. It runs alongside visible usage. Overlapping ranges share work and later launches can reuse reconciled days. A scan has a safety limit of 3,660 civil days. Calendar corrections require OpenCodex support for custom time windows. Older clients can return named data only after calendar checks. A retry or an incomplete result is preferable to publishing a mismatched total.

The Mac remains the source of day labels in the companion snapshot. Changing the phone’s time zone alone cannot reconstruct timestamps absent from the summary. Archive-only daily counts and Splash sessions with uncertain dates retain their documented limits. See [data sources](../data-sources.md).
