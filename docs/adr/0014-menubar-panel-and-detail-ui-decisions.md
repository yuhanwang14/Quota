# ADR-0014: Menu bar icon, panel rendering, and UI statistics display rules

## Status

Accepted (2026-12-07)

## Context

Quota shares state between the menu bar, the Liquid Glass pop-up panel, and the separate detail window. It has to handle shadow clipping of glass backgrounds on macOS 26, memory retained by Swift Charts, trade-offs in how to show multiple account pools, alert boundaries, and formatting of percentages and tokens that does not mislead.

## Decision

1. Memory and shadow handling for windows and glass material (`PanelController`, `DetailWindowController`)
   - `PanelController.ensurePanelCreated()` wraps `NSGlassEffectView` in a rounded container `NSView` with `cornerRadius = 20` and `masksToBounds = true`. The window shadow calculation treats the `NSGlassEffectView` background as opaque, so without clipping it leaves square shadow corners outside the rounded corners.
   - When the detail window closes, `DetailWindowController.windowWillClose(_:)` immediately sets `contentViewController`, `contentView`, and `delegate` to nil and asynchronously calls `Darwin.malloc_zone_pressure_relief(nil, 0)`. This promptly releases the resident memory held by SwiftUI and the Swift Charts renderer.
2. Account display, icon caching, and alert conditions (`QuotaTabView`, `SourceLogo`, `QuotaAccount`, `FocusAggregator`, `OverviewActivityHeatmap`)
   - `QuotaTabView.standardGroupSection` skips the active and backup folding for `group == .codex`, because the user uses all ChatGPT accounts in the Codex pool at the same time.
   - `SourceLogo` reads the icons of locally installed apps through Launch Services. Only the light and dark `ocx` SVGs are bundled into the app. A `nil` lookup result for an app that is not installed is also cached, so it is not queried again on every render. Only `ocx` uses separate cache keys for light and dark appearance.
   - `QuotaAccount.isBalanceOrUnlimitedOrDisabledOnly` returns `false` when the window list is empty. An active account with no quota windows but an abnormal status can therefore still trigger an alert.
   - `FocusAggregator.bestEligibleBackup` requires the backup account to match the target account's `provider` exactly (for example, `anthropic` and `anthropic2` do not substitute for each other). The backup must also be healthy, not paused, not in need of reauthentication, have quota available, and have more than 5% remaining.
   - `OverviewActivityHeatmap` pins the weekday labels outside the horizontal `ScrollView`, so they stay exactly aligned with the dynamic `pitch` and row height.
3. Number and percentage formatting that does not mislead (`MetricFormatters`)
   - `MetricFormatters.formatCompact(_:)` keeps three significant digits. If rounding reaches 1000 (such as `999,950`), it carries over to the next unit. After the calculation, if `99.999` rounds to `100.0`, it aligns the number of decimal places again.
   - `MetricFormatters.formatPercent(_:)` always shows `<1%` for values in `(0, 0.01)` instead of `0%`, and always shows `99%` for values in `[0.99, 1.0)` instead of `100%`. This keeps users from wrongly concluding that a quota is exhausted or fully restored.

## Consequences

The UI keeps the native Liquid Glass look and low memory use. Quota alerts and ratio displays do not mislead, and the layouts of the panel and the detail page stay stable at different window widths.
