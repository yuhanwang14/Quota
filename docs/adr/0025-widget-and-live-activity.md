# ADR 0025 — Desktop widgets, controls and Live Activities

## Status

Accepted. The [companion data inventory](../companion-data.md) lists the current fields.

## Decision

The iOS and macOS WidgetKit targets share the same SwiftUI views and navigation routes. Each platform reads a local snapshot. Widget extensions have no access to provider tools, credentials, or CloudKit. The original iPhone quota widget keeps its kind and accessory families, so existing placements survive an update.

The signed Mac app embeds a sandboxed extension. Both signatures use a team-prefixed [macOS App Group](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.application-groups). The build script packages this target only with the Developer ID profile. Ad hoc builds skip the extension. The local cache contains the three gauges, freshness, alert severity, daily and weekly counters and at most seven days of family totals. Account names, account IDs, model lists and costs are excluded. The host replaces this file atomically and coalesces writes to one per minute after startup. A desktop usage widget can request fresh reports through the host's existing coordinator even when iCloud sync is off.

The phone extension uses the existing account-bound cache. System controls store privacy and period selections in the device's own group. A period change only affects the usage widgets. Hiding data requests a new timeline without a payload. WidgetKit controls the refresh time. This switch cannot hide other surfaces, including a running Live Activity. Metric views also opt into system privacy redaction. Widget URLs accept only fixed quota, today and seven-day routes. The URLs contain no private values.

An explicit foreground action starts one [ActivityKit session](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities). The session carries three fractions, tokens, request count, timestamp and demo status. Updates follow the existing iPhone refresh path, including background CloudKit deliveries. There is no live polling or additional remote push channel. The earlier of the freshness deadline and the next midnight in the Mac time zone marks the activity stale. Changing accounts, clearing the snapshot or changing example mode ends the previous session. iOS controls background delivery and session duration.

## Verification

Run the Swift suites, build both extension targets and verify the signed Mac app recursively. Check that the widget picker shows both collections. Test compact and expanded activity layouts, dismissal, stale readings, a cold launch from a widget, the privacy toggle and source midnight with synthetic data. Control Center placement and background delivery need a device check.
