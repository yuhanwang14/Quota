# Cost estimates

The amounts Quota shows are API-equivalent costs, meaning what the same tokens would cost at each provider's official API list prices. Subscription accounts actually pay according to their plan. This figure is for comparing the scale of usage and the cost differences between models.

## Reading the Mac table

The API list price column shows estimated dollar amounts with `~` and four fractional digits. A second line reports excluded requests when supplied. The request column separates recorded requests from those with metering. Each source can supply different counters. A dash means the measurement is unavailable. Known free usage and measured local usage have separate labels. DeepSeek rows use reported spend when available.

A model’s cache detail lists total reads and writes. The percentage uses only input for which cache behavior was observed, so the displayed read count can include more tokens than the rate’s numerator. Output speed uses the source’s throughput measurement. Quota does not infer it from the age of a session.

## Local inference

Completed requests served by the managed Splash instance count as measured usage with **$0** API fees. Input, output, cache reads and speed still contribute to the selected period. There is no estimate for electricity or hardware. A hosted model with a similar name keeps its own provider's pricing. See [Splash](data-sources.md#splash).

## Price table

The price table is `Sources/QuotaCore/Pricing/ModelPriceCatalog+Entries.swift`. `scripts/gen-price-catalog.py` generates it from the research data under `pricing/`. Each row is a `ModelPrice`.

| Field | Meaning |
| --- | --- |
| `modelID` | Canonical model name, matching the output of `ModelCanonicalizer` |
| `providerScope` | Set when the price applies to one provider only. For example, Grok Composer 2.5 Fast applies only to cursor |
| `inputPerMTok`, `cachedInputPerMTok`, `cacheWritePerMTok`, `outputPerMTok` | Price in US dollars per million tokens |
| `longContextThresholdTokens` and `longContext*` | Long-context tier. When the input of a single request exceeds the threshold, the whole request is priced at the long-context rate. When `longContextInclusive` is true, input equal to the threshold also counts |
| `effectiveFrom`, `effectiveTo` | The period in which the price applies, used to handle expiring promotional prices and retired models |

`ModelPriceCatalog.price(for:provider:onDay:)` looks up a price by canonical name, provider and the date of the usage. `ModelPriceCatalog.version` is the price table version. It is written into the cache, and when the version changes, the costs in the cache are recalculated.

### Claude 5.6

For usage from 21 December 2026, Quota can supplement missing costs using Anthropic's standard global API rates. Each column is in USD per million tokens. Quota uses the five-minute write rate when a source gives no cache duration, following [ADR 0010](adr/0010-price-catalog-overrides-and-cost-formula.md).

| Model | Input | Cache read | Cache write (5 min) | Output |
| --- | ---: | ---: | ---: | ---: |
| [Claude Opus 5.6](https://platform.claude.com/docs/en/models/opus-5-6/overview) | 4 | 0.20 | 5 | 20 |
| [Claude Sonnet 5.6](https://platform.claude.com/docs/en/models/sonnet-5-6/overview) | 2 | 0.10 | 2.50 | 10 |

## Method per source

| Source | Pricing granularity | Long-context tiers |
| --- | --- | --- |
| OpenCodex | Uses the amount from ocx first. Missing amounts are supplemented per day per model | No tiers. Only aggregate totals are known |
| Antigravity | Each step at that day's price | Tiered |
| Codex | Each turn at that day's price | Tiered |
| Claude Code archive | Total volume per model | No tiers |
| Claude project files, Claude Desktop, OpenCode, Pi and CC Switch | Each measured response at that day's price | Per response |
| VS Code | Per-model counters for each chat request | Counts can cover several calls |

### ocx

ocx computes an amount itself for the requests it can price, and Quota reuses that amount wherever it can.

1. At every layer (summary, daily, daily per model, model, provider, app, account pool), the amount is stored unchanged as the native amount. Quota never rewrites it. Negative and non-finite values are treated as anomalies. The layer is marked as anomalous and its tokens count as unpriced.
2. The smallest unit for supplements is a single model on a single day. A row gets a supplement at that day's price when its native amount is missing, it has an input and output split, the price table has a price for it, and it is not a free model. Rows whose native amount is explicitly 0 stay at 0.
3. Add daily supplements to the native amount in the same scope. Use the last available day's price for any verified gap between a model total and its daily rows. Matching uses the provider and requested route. A unique paid alias can cover a row, even when one spelling includes the pool prefix. Ambiguous routes receive no guessed difference. See [ADR 0035](adr/0035-usage-evidence.md).
4. When filtering by 7 days, 30 days or a date, the summary, models and providers are all summed again from the daily data that remains, so the amounts agree across layers.
5. The calculation is idempotent. Calculating a cached report again gives the same result. The algorithm has a version number. When the version changes, Quota recalculates from the native amounts in the cache.

DeepSeek shows Actual Spend, which equals the sum of the native amounts of DeepSeek rows and never exceeds the estimate.

### Claude Code

For the statistics archive, Quota prices each model on its total volume and allocates cost in proportion to daily non-cached tokens. For later project entries, it prices the recorded input, output, cache reads and cache writes on the day of each response. See [data-sources.md](data-sources.md).

The Claude Code report divides total cost by the number of days with recorded requests or tokens. A history timestamp alone adds an active day without changing this divisor.

## Unpriced and free

- Models without a public API price count as unpriced tokens, and the UI shows — for their amount. These currently include codex-auto-review, auto-intelligence, gpt-reserve and gpt-live.
- The opencode-free provider and models whose names end in `-free` are treated as free, with an amount of 0.
- Rows that have only total tokens and no input and output split are not priced. All of their tokens count as unpriced.

## Updating prices

1. Confirm the official prices through web research and write them into `pricing/sol-pricing.json`. Models used only for old history go in `pricing/sol-pricing-codex.json`. Follow the format of the existing entries. Write each price change as a separate entry with its effective date.
2. Put special cases that need date ranges, aliases or product prices in `scripts/gen-price-catalog.py`, and record the reason in docs/adr/.
3. Run `python3 scripts/gen-price-catalog.py`, and change `ModelPriceCatalog.version` in the generator to a new version number.
4. Run all the checks in AGENTS.md, and use `--dump-snapshot` to confirm that the cost changes match your expectations.
