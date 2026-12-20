# ADR-0003: Keep ocx native costs and supplement them per day per model

## Status

Accepted (2026-12-07). [0035](0035-usage-evidence.md) clarifies daily coverage and range supplements.

## Context

ocx computes a cost for the requests it can price, and gives null for models without a price. The early implementation applied "prefer native, fall back to the lower layer when missing, upper layer overrides lower layer" at every layer. A review found that recomputing a cached report lost costs, that the summary and the breakdown disagreed after filtering by date, and that supplements across a price-change date used the wrong price.

## Decision

- The cost ocx gives at each layer is stored unchanged as the native cost. No calculation ever rewrites it.
- Price each daily model row on its own day. A verified gap between the range and the daily breakdown uses the last available day's price.
- The estimate at any layer equals that layer's native cost plus all per-day, per-model supplements within that layer's scope.
- When filtering by range, the summary, models, and providers are all re-summed from the retained daily data.
- The algorithm has a version number. When the version changes, costs are recomputed from the native costs in the cache.

The implementation is in `OcxUsageMapper.applyingPricing` and `UsageMerger.rebuildOcxReport`.

## Consequences

- The calculation is idempotent and costs are conserved across layers. Ranges that span a price-change date automatically use each day's price.
- The cost at the ocx summary layer covers only the requests ocx can price. Quota supplements only the models without a price, so the two never overlap.
