# ADR-0040 · Inspect a date within a usage period

## Status

Accepted. Extends [ADR 0038](0038-family-usage-views.md).

## Context

An iPhone disclosure and a layout menu both looked like tinted headings with a downward arrow. Opening the disclosure inserted a second card and a repeated period heading. It was hard to tell whether choosing one date also filtered the model families.

## Decision

The selected period owns the total, requests, cost estimate, cache hit rate and model families. Place the metrics above the chart. Put the model family menu at the end of a separate section heading on Mac and iPhone. Keep the stored layout preference.

On iPhone a bar, calendar cell or labelled disclosure opens an inline reading below the chart. Previous and next move within the current range. Keep vertical scrolling available across the chart. A second tap on the same mark clears the reading. Changing the period or switching between days and weeks clears it too.

In the Mac panel, pointer movement previews a bar. A click pins the reading. Arrow keys move the selection and Escape clears it when the chart has focus.

## Consequences

A date selection never changes the ranking denominator. No extra sync fields, persistent selections or Watch changes are needed. The phone can distinguish an observed zero from a missing reading. Inspecting a date leaves the plot in the same place.
