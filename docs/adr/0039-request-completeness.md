# ADR-0039 · Carry request count completeness across devices

## Status

Accepted. Extends [ADR 0035](0035-usage-evidence.md). [ADR 0041](0041-local-client-usage.md) updates the transcript policy.

## Context

Claude Code’s statistics cache aggregates model tokens. Its message, tool and search counters measure different events. A request may span multiple records in a project transcript. Transcript retention and proxy coverage vary, so counting those records alongside a cache or proxy total can count a request twice or assign it to the wrong period.

The existing summary format encodes an integer for requests. Zero has represented both a measured zero and an absent count. Family rankings, model details, widgets and Live Activities all consume summaries at different levels of detail.

## Decision

Determine completeness for the selected sources and period before reducing a report to rows. For a Claude Code cache contribution, keep tokens, estimated cost and active days. Keep the request and coverage calculations scoped to sources that measure them. Display a known subtotal when some requests are counted, a dash when no count is available and zero only when measured. Apply the same rule to merged models and provider rows.

Keep the integer field for compatibility. Include an optional `requestCountIncomplete` flag on synchronized summaries and model rows. A value of `false` confirms completeness. A missing flag means an older sender, so a positive count can be shown as a known subtotal. Compact surfaces omit ambiguous counts. Changes to this field travel inside the existing payload.

## Consequences

New clients can read old snapshots and old clients can ignore the new field. No CloudKit schema change is required. Quota does not open project transcripts or ship prompt content. A future transcript reader would need to verify request identities, intersect dates with source coverage and reconcile duplicate proxy observations before combining counts.
