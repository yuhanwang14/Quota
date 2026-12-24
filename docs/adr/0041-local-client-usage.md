# ADR-0041 · Reconcile local client usage with proxy history

## Status

Accepted. Extends [ADR 0030](0030-unified-splash-usage.md) and [ADR 0039](0039-request-completeness.md).

## Context

An archive can stop updating while newer sessions still carry metering. A client, a proxy and a local inference server can each observe the same request. Splash also writes records with a clock and no date. Adding every total can double count usage. Assigning undated requests to the last file modification can put a whole history on the wrong day.

## Decision

Keep quota grouped by service and usage grouped by model. A source page shows its own evidence. Build the combined report once, before deriving charts, rankings and companion summaries.

- Use the historical Claude archive up to its recorded boundary. Add subsequent project and subagent assistant measurements once by response identity. Route the desktop entry point separately. Missing request evidence stays unknown.
- Count successful CC Switch proxy rows only. Give observed client usage priority for the same client, model and day. Compare named OpenCodex routing and measurements before suppressing a client copy. Keep other models and days.
- Give Splash completions exclusive authority for the managed local model. Clock rollovers constrain possible dates. Accept a unique matching OpenCodex input and output volume within those bounds. A launch within ten seconds of the initial file boundary and completions within five minutes can also use a matching first-day proxy count greater than one. Reject conflicting, out-of-order or occupied days. Never replace local token counts with the proxy’s figures.
- Keep a remaining ambiguous interval in a period total only if both inclusive bounds fit. Do not draw a daily point for it.
- Read the minimum fields described in [Data sources](../data-sources.md). Use bounded file traversal and read-only SQL projections. Keep response identities and manifests local and transient. Remove disabled sources before publishing.

## Consequences

New local clients can populate existing iPhone and Watch summaries with no schema change. Empty sources stay out of navigation. A period can contain more tokens than the dated chart if the local log is ambiguous. Aggregate proxy totals cannot always disambiguate partial overlaps, especially when several clients use one model. Raw source reports remain useful for checking these differences. Cursor creation counts stay separate from token usage.
