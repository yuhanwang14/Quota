# ADR-0045 · Fit activity labels to the Mac chart plot

## Status

Accepted.

## Context

A year of history can contain just a few active weeks next to each other. A limit on the number of labels still lets those values overlap. The same series also has much less space in the menu bar than in a wide report.

## Decision

Use one label layout for both Mac surfaces. Keep the existing candidates and moving average anchors. Measure their text with the display font and project the dates and values into the actual plot. Use the local day boundaries for daily bars and the plotted centers and widths for weekly bars.

Place the highest total first, preferring the latest occurrence on a tie. Keep labels inside the plot. Skip a label if its box would crowd another label, a column or the bounding rectangle of a monotone line segment. Draw the text behind the interaction layer so it cannot intercept pointer events.

## Consequences

The visible labels adapt as the plot changes size. The segment bounds can hide a value near a steep curve even when the curve narrowly misses the text. All bars remain available for inspection. The report data, the calendar and companion snapshots stay unchanged.
