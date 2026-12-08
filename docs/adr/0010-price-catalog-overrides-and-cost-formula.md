# ADR-0010: Price catalog override rules and the cache-write pricing formula

## Status

Accepted (2026-12-07)

## Context

`pricing/sol-pricing.json` holds the official list prices effective 2026-12-06. Local billing history spans early promotions, model retirements, product prices offered only for specific tools, and alias variants without public prices. The pricing pages of some models also do not list a separate cache-write price or long-context cache-write price. Explicit generation rules and conversion formulas are needed to keep estimates on one consistent basis across the whole history.

## Decision

1. In `from_sol` in `scripts/gen-price-catalog.py`, the cache-write price uses the shortest published tier first (it reads `cacheWrite5mPerMTok` first and falls back to `rateDetails.cacheWrite30mPerMTok` when that is missing). The long-context cache-write price likewise uses the shortest tier, 5 minutes or 30 minutes.
2. `scripts/gen-price-catalog.py` handles historical price-change periods through `dated_starts`, `dated_ends`, and supplementary entries.
   - The regular prices of `gemini-4-carbon`, `gemini-4-argon`, and `gpt-5.6-sol` take effect from `2026-12-01`. Before that (through `2026-11-30`), they are priced at their launch promotional prices (`$2/$0.1/$10` for Gemini 4 Carbon/Argon, `$4/$0.4/$20` for GPT-5.6 Sol).
   - The current promotional price of `gemini-3.8-flash` ends on `2026-12-31`. From `2027-01-01` it doubles to `$1.5/$0.15/$7.5` (assuming the cache-read price doubles in proportion), and it is marked `official-ambiguous`.
   - `claude-sonnet-4-5`, retired on `2026-11-30`, gets historical first-party prices through `2026-11-30` from `rateDetails.historicalStandard`. They are used for old Claude Code usage.
3. `scripts/gen-price-catalog.py` adds sources for nonstandard public prices.
   - `grok-composer-2.5-fast` has no separate pricing row in the public Grok API. It uses `rateDetails.productRate`, sets `providerScope` to `"cursor"`, and is marked `official-ambiguous`.
   - The script reads `pricing/sol-pricing-codex.json` to add older OpenAI models that appear only in Codex native history. Codex usage of `gpt-5.3-codex` and `gpt-5.5` in the few days before their public API launch uses their launch prices. `codex-auto-review` has no public price and stays unpriced.
   - For the Antigravity variant `gemini-4-argon-trial` (aligned with `gemini-4-argon`), the script copies the price entries for the matching date ranges and marks them `proxy-estimate`. `gemini-4-neon-a` has no separate price. `ModelCanonicalizer` merges it directly into `gemini-4-neon` (see ADR 0002).
4. In `ModelPriceCatalog.cost(of:at:longContextAware:)` in `Sources/QuotaCore/Pricing/ModelPricing.swift`, a model with no published `cacheWritePerMTok` is charged for cache writes at `inputPerMTok`. When long context is enabled and no `longContextCacheWritePerMTok` is published, the base write price is scaled up by the same input multiplier, `inputRate / price.inputPerMTok`.

## Consequences

Historical estimates do not jump or lose cost on promotion switch dates or retirement dates. Alias variants and missing cache-write prices also get a stable, reproducible approximation. When a new promotion expires, a model is retired, or a variant mapping is needed, update `scripts/gen-price-catalog.py` and regenerate `ModelPriceCatalog+Entries.swift`.
