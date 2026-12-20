# ADR-0011: Usage normalization, cache accounting, and cost reconciliation rules

## Status

Accepted (2026-12-07). [0035](0035-usage-evidence.md) updates the matching rules for route names, model aliases and range supplements.

## Context

Quota aggregates history from ocx, Antigravity, Codex native, and Claude Code. The data sources have historical differences in model naming, timestamp formats, the cache input convention before and after ocx 0.70, unattributed residuals, and partial native costs. Without uniform normalization and reconciliation rules, the same tokens can be split across the wrong models, deducted twice, or produce totals that disagree between layers.

## Decision

1. Canonical model names (`ModelCanonicalizer`)
   - `ModelCanonicalizer.effortSuffixes` contains only `low`, `medium`, `high`, and `xhigh`. It deliberately excludes `max`, so that standalone models whose own names end in `-max`, such as `qwen3.8-max`, are not truncated.
   - `ModelCanonicalizer.canonicalID(_:)` strips date suffixes and reasoning-effort suffixes from the end in a loop, because the two can appear in any order in real data.
2. Timestamp parsing and zero-value filtering (`TimestampNormalizer`, `AgyHistoryReader`)
   - `TimestampNormalizer.date(fromNumeric:)` uses `TimestampNormalizer.millisecondThreshold` (`1e11`) to tell Unix seconds from milliseconds.
   - `TimestampNormalizer.parseTimestamp(_:)` recognizes Go zero-value times with `year <= 1`. `AgyHistoryReader` counts them in `AntigravityArchiveSummary.undatedConversationCount` and keeps them out of the daily timeline.
3. Compatibility with the exclusive input convention before ocx 0.70 (`TokenCacheMath`, `UsageMerger`)
   - `TokenCacheMath.nonCachedInputTokens` and `UsageMerger.merge` detect old-style `inputTokens` that exclude cache when `totalTokens > inputTokens + outputTokens` and the difference covers the cache sum (or when `inputTokens < cacheSum` and `totalTokens >= inputTokens + outputTokens`). Before merging, they fill these values up to the cache-inclusive input convention that newer versions and agy use.
4. Merged cache hit rate and cost reconciliation (`UsageMerger`, `OcxUsageMapper`, `ClaudeHistoryReader`)
   - `UsageMerger.merge` computes a merged `cacheHitRate` only when both ocx and agy have an observable input denominator greater than zero (`cacheObservedInputTokens > 0`). Otherwise it returns `nil`.
   - `UsageMerger.reconcileDay` puts the tokens, requests, and positive day-level native cost difference that `day.models` does not explain into a single `unclassified` row. It uses separate boolean flags to preserve an explicit `$0.0` and a positive residual, and it keeps `day.ocxNativeCostUsd` unchanged.
   - `MergedModelUsage.estimatedCostUsd` is `nil` only when every contributing row lacks a price.
   - `OcxUsageMapper.applyingPricing(to:timeZone:)` supplements missing native costs per day per model. If it finds any daily model row in the uncertain state of a missing total with `input < cache`, it refuses to guess the range difference. It treats a row as unclassified only when the model name itself maps to `unclassified` (a row under the `unknown` provider can still carry a real model name). It deduplicates DeepSeek actual payments by the `(provider, model)` key and preserves an explicit `0.0`.
   - `ClaudeHistoryReader.decode(jsonData:)` first allocates daily cache and cost to each day by raw model key, then merges by canonical name. For old caches without `rawModelAllocations`, `ClaudeHistoryReader.applyingPricing(to:)` first computes a baseline total cost per model, then allocates it by daily weight.

## Consequences

Merged results across ocx versions, dates, and sources keep totals conserved across the four layers of summary, daily, model, and provider. Unknown prices and partial gaps are never disguised as exact zeros, and tokens are never assigned to the wrong model.
