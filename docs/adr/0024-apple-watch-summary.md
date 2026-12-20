# ADR-0024: Paired Apple Watch summary

## Status

Accepted (2026-12-13)

## Context

A watch needs a quick reading even when the paired iPhone is in a pocket. Syncing the full Mac record would copy account labels and history onto another device.

## Decision

The iPhone projects its displayed snapshot into a versioned WatchConnectivity application context. It contains family gauges with alert levels, today's token and request counts, cache hit rate, the Mac time zone, freshness dates and the example flag. A missing snapshot produces an explicit empty payload. Example readings always carry a separate label. The watch uses the last received context and keeps no separate local database.

[ADR 0027](0027-companion-model-ranking.md) adds optional input and output totals, an estimated cost, up to five model rows and a combined remainder. The watch also receives the phone's display language. [ADR 0031](0031-model-family-usage.md) adds today's token totals by model family, including models below the cutoff.

An active session publishes on refresh, account change, example toggle and watch installation. The watch rereads its context on activation, delivery and foregrounding. It uses the Mac's time zone to retire the Today label after midnight. An expired reading keeps its numeric contrast and shows a clock warning.

## Consequences

The watch depends on the paired iPhone. Delivery and removal are asynchronous. The paired watch can show its last reading until the system delivers a replacement. Sending a context does not confirm receipt. There are no new CloudKit permissions or additional service credentials on the watch.

See [ADR 0034](0034-sync-and-update-cancellation.md) for cancellation and account invalidation.
