# ADR-0023: iPhone account isolation and history

## Status

Accepted (2026-12-13)

## Context

An App Group file survives an iCloud account change. A fetch for the new account may fail while a previous fetch is still in flight. Multiple Macs can also publish a snapshot in the same second.

## Decision

- Store a SHA-256 digest of the CloudKit user record ID beside the compressed payload in one atomic, protected file. The iPhone verifies the account before restoring the cache and again after fetching records. A cold start waits for identity verification.
- Keep writes on the main actor. An account change cancels the existing refresh and clears shared state before scheduling a new fetch. Cancelled work cannot publish a snapshot, update subscription state or clear a newer task.
- Widgets use the last account digest verified by the app. They have only the App Group entitlement. Clearing a snapshot removes the digest and requests a timeline reload. WidgetKit controls when a previously rendered timeline disappears.
- For equally recent readable records, choose the lexicographically greatest record name. Compare the whole snapshot to detect a change when the winning record disappears.
- Interpret day labels in the Mac's time zone. Lay out Monday-based weeks and insert missing calendar days inside the displayed range before averaging. Use the available prefix for the first few days or weeks.
- Restrict CloudKit data to the private database. The MacSnapshot type needs no public database grants or indexes.

## Consequences

An offline cold start can show an empty state. The app can reuse verified data during a later network outage. Widgets learn of account changes when the app observes or verifies the new account. The all-time total covers the full history, while the daily chart covers up to 400 calendar days.

See [ADR 0034](0034-sync-and-update-cancellation.md) for cancellation and account invalidation.
