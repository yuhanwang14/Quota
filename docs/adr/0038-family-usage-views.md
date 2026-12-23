# ADR-0038 · Three views of model family usage

## Status

Accepted. Extends [ADR 0031](0031-model-family-usage.md).

## Context

Cards in catalogue order make a familiar logo easy to find. Comparing billions of tokens with millions requires reading every card. A donut makes the dominant families clear, but the smallest arcs can be narrower than a pixel. The Watch has room for only a few rows at a time.

## Decision

Build a single presentation from the full family totals for the selected range. On Watch use today's family totals from the existing summary, including models outside the top five. Keep Other in the denominator and omit zero usage. Cache the Mac totals with the report so changing views never rescans the source data.

Default to a descending ranking with catalogue order for ties. Size bars and arcs by each family's share of all measured tokens. Show one decimal place from 1% upwards and two below 1%. Reserve 100% for a single family. Use `<0.01%` and `>99.9%` at the extremes to preserve evidence of small positive shares.

Give the donut the same ordered, accessible list of values. Every segment can also be selected through its row. Keep the original cards in catalogue order. Store the view choice in local app defaults so the Mac menu and detail window agree while the phone and watch can use different layouts.

## Consequences

The three views follow the same filters. Rounded labels may not add up to exactly 100%. Individual model rankings, service quotas and the three headline quota rings retain their existing meanings. The design needs no new snapshot fields, Watch payload, CloudKit migration or network calls.
