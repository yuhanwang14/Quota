# ADR-0035 · Preserve the scope of usage evidence

## Status

Accepted for 1.7.2. Extends [0003](0003-ocx-native-cost-with-daily-supplements.md), [0011](0011-usage-normalization-and-cost-reconciliation.md), [0030](0030-unified-splash-usage.md) and [0031](0031-model-family-usage.md).

## Context

A range response can identify a model even when its daily rows only have a route. A single route can also select different models. A cached range loses days as the window moves. Estimating a missing price twice or reintroducing an undated local proxy copy changes the total without a new request.

## Decision

1. Load Claude Code and eligible Codex history for merged short ranges on first use. Check the Codex cutoff before scanning rollouts. An application filter queries only OpenCodex. Reactivation replays the current filter while its detail session is open.
2. Use the oldest successful fetch among displayed quota accounts as the shared reading time. Each Antigravity account contributes its own timestamp. Ignore disabled or empty sources. The most recent successful Antigravity poll still determines scheduling. Keep valid credit amounts and percentages independently.
3. Keep a daily resolution on the rebuilt model row. Infer a missing one only for one uniquely matching request with the same provider, route and token count. Compare against the full response before filtering. Split conflicting resolutions only if the daily totals reconcile. A match changes identity for display, never the pricing key.
4. Remove managed Splash proxy copies before shrinking a rolling range. A single gap can absorb the remaining copies if the whole report reconciles. For ambiguous gaps, keep verifiable hosted rows and mark the result incomplete. Suppress an account breakdown if assigning the copies would require guessing.
5. Price daily rows first. Match a paid daily row to its exact route or a unique equivalent spelling under the same provider and price entry. An unqualified name may match one pool prefix. Keep separate explicit routes, providers and free usage distinct. Ambiguous candidates receive no guessed supplements. Price only a provable uncovered difference on the last available day. Recompute cached estimates from native amounts under algorithm version 5.

## Consequences

A single old account can mark the whole quota summary stale. A healthy account retains its own reading and normal refresh interval. Incomplete data can produce fewer account rows or a partial estimate. A user's local requests still enter the unified usage total at zero API cost.

## Verification

Run the QuotaFreshnessTests, UsageRefreshSchedulingTests, OcxRouteResolutionTests, SplashReconciliationTests, OcxCreditNormalizationTests and OcxPricingCoverageTests suites. They use synthetic reports, local histories and controlled clocks.
