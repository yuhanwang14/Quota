# ADR-0030 — Read-only Splash discovery and unified model usage

## Status

Accepted (2026-12-20). Supersedes the service control and discovery decisions in [ADR 0029](0029-local-splash.md).

## Context

The supported deployment of Splash releases model weights after ten idle minutes and restores them for a new request. A separate Quota switch can interrupt other clients such as Pi Agent. Showing native counts beside an already merged total also makes the same requests look like two sets of usage.

## Decision

Detect the selected Qwen profile and weight files by checking the fixed paths in [Data sources](../data-sources.md#splash). Quota reads completed requests and does not run the service wrapper, probe an endpoint, change launch policy or submit a warm-up prompt. Splash manages its own memory.

Use the same usage report, date ranges, provider breakdowns, charts and ranked model rows for local and hosted requests. Count only the native copy of an identified local request. Carry provider identity through day aggregation so a similarly named hosted model keeps its own classification and price. Qwen has no quota window. Keep it out of quota readings, averages and Live Activity rings.

The Mac publishes counts through the existing private snapshot. An optional daily Qwen count and an optional model family preserve the new category. Older readers see the model under Other and retain the original totals. No independent local summary, remote command or service state crosses devices. Deleting iCloud data also removes a legacy command record for that Mac if it exists.

## Consequences

No model controls appear on any device. Users who previously disabled the service in 1.5.0 keep their launch settings and must start it separately. The Mac keeps collecting completed usage when the service is idle or stopped. Machines without a matching installation have no local usage entry.
