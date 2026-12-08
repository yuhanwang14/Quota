# ADR-0015: Detail page scroll performance

## Status

Accepted (2026-12-07)

## Context

The Overview page of the detail window dropped frames noticeably while scrolling. With Time Profiler attached to a release build and the same scroll-wheel script for every run, the main thread had 16 continuous busy stretches over 50ms, the longest 237ms. There were four causes.

1. The breakdown table is a SwiftUI `Table` inside the page `ScrollView`. `Table` brings its own `NSScrollView`, which swallows scroll-wheel events even when the content fits completely. When the cursor rests on the table, the page does not move.
2. Every time the `body` of the data sources section runs, it re-aggregates all Codex native events by the cutoff on the main thread and looks up prices one by one. This section reads `store.snapshot`, so it reruns on every refresh broadcast.
3. The sparklines in the metric cards use Swift Charts. `Chart` holds closures, so it re-renders every time the parent view recomputes.
4. The calendar heatmap is made of 371 separate views, and each cell has an overlay that depends on hover state.

## Decision

1. `OverviewBreakdownSection` gives the table only the first 10 items by default. The table height is computed exactly from the number of visible rows, with `.scrollDisabled(true)`, so scroll-wheel events go straight to the page. With more than 10 items, the table has "显示全部 N 项" (Show all N items) and "收起" (Collapse) buttons below it. Expanding the sources of a row makes the whole table taller.
2. `AppStore.displayCodexRollout(cutoff:)` caches the re-aggregated result by Codex data version, cutoff, and time zone. The data sources section and the Codex native page both read from it.
3. `SparklineShape` draws the sparkline as a single path. The vertical axis runs from 0 to the maximum, and the curve uses monotone cubic interpolation, which looks the same as Swift Charts `.monotone`.
4. One `Canvas` draws all heatmap cells. The hover outline is a single view layered on top, positioned from the hovered date. Hovering writes state only when it crosses to a different day. The heatmap on the "用量" (Usage) tab of the menu bar panel used to attach an `.onHover` and a `.help` to each cell, and now uses the same approach. Both share `OverviewHeatmapModel.day(at:pitch:)` and `cellPosition(of:)` for hover positioning.

## Consequences

With the same measurement script, busy stretches over 50ms dropped to 0, stretches over 33ms dropped from 25 to 2, the longest stretch was 47ms, and total main-thread work fell by about 57%. The breakdown table no longer scrolls internally, so seeing a long list requires clicking "显示全部" (Show all). Heatmap cells are no longer separate views. Adding accessibility labels or click interactions to individual cells later will need separate work outside the `Canvas`.
