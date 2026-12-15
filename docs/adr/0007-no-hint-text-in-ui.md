# ADR-0007: No hint text in the UI

## Status

Accepted (2026-12-07)

## Context

The early UI had a lot of small text explaining how figures were counted, for example "subscription, not actual spend", "merged across pools", and "thread cumulative basis (cannot be added to ocx)". It also had orange explanatory text. Users already know this information. Showing it permanently only takes up space and distracts.

## Decision

- Hints, reminders, and text explaining how figures are counted are not shown permanently.
- Information that must be conveyed is built into the design through color, segmented bars, status icons, a ~ before estimated amounts, or a hover tooltip.
- Only errors, data source read failures, quota alerts, and empty states are shown directly as text.
- Orange is used only for quota alerts and errors. Claude's brand orange is a data color.

## Consequences

- When adding a UI element, first consider whether it can be expressed visually. Consider text only as a last resort.
- Details of how figures are counted go in hover tooltips and documentation.
