# ADR-0043 · Keep long Mac usage tables responsive

## Status

Accepted. Extends [ADR 0015](0015-detail-scroll-performance.md).

## Context

The Mac detail report has one scroll view for the charts and the usage table. Choosing Show All built every row and attached a separate AppKit view to each cell that could display a tooltip. As rows scrolled under a stationary pointer, a change to the table’s hovered row ID caused SwiftUI to evaluate metric text for the whole table again.

## Decision

- Keep the header in the report and use a lazy vertical stack for the rows. Reserve the exact height of the visible list using the same fixed row height as the cells. Include expanded source rows in this count.
- Store the highlight state in a modifier on each row. Clear it when the row leaves the view.
- Share one AppKit anchor across the inline cells and the header. The tooltip presenter uses that anchor to find the host window and positions the tooltip relative to the pointer. Each cell retains its own identity, text updates and dismissal. A metrics popover belongs to a separate window and keeps its own anchors.

## Consequences

SwiftUI can prepare nearby rows as they approach the viewport. The scroll extent stays stable while the user moves between charts and rows. A future change to variable-height rows must replace the fixed height calculation. A tooltip that needs a cell’s screen coordinates would also require a different anchor strategy.

## Verification

The regression test hosts a synthetic 51-row report at three widths. It checks that the last row is deferred and reachable, that the same anchor remains in the host window, and that collapsing at the bottom restores the original extent. For manual profiling, expand a long report, leave the pointer over the requests column and scroll down and back. Check row highlights, tooltips, sorting and source disclosure, including the metrics popover in a narrow window.
