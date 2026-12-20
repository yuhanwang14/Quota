# ADR-0034 · Stop pending work at the next write or request

## Status

Accepted for 1.7.1.

## Context

A disabled control must prevent the next operation even if an earlier step is suspended. Checking state only when applying a result leaves a gap during zone creation, account verification and update downloads.

## Decision

The Mac cancels its publish task when ending a sync session. The publisher checks cancellation before creating a zone or submitting a record, including on retry. The controller retains the task until completion, so a new session waits for it. Deletion also waits, even for a cancelled task. An operation already submitted to the server can finish.

On the phone, both an account-change notification and a verified identity mismatch invalidate the local cache, Live Activity and queued Watch context immediately. The phone sends an explicit empty context so a later session activation cannot replay the previous account. An offline watch may continue to show its last delivered reading until it receives the replacement.

The updater distinguishes scheduled checks, automatic transfers, manual actions and the installation step. Turning off automatic checks stops scheduled checks and automatic transfers. Turning off automatic installation stops the automatic transfer. Manual operations remain available. A replacement already in progress must finish safely.

## Consequences

A cancelled publish can delay the next session. A cancellation does not erase data already stored in iCloud. Users can still choose Delete iCloud Data. Offline tests cover disable, reactivation, delete ordering, verified account changes, cancellation and a manual check after opting out.

This extends [0020](0020-in-app-updates.md), [0022](0022-iphone-companion-cloudkit.md), [0023](0023-iphone-cache-and-history.md) and [0024](0024-apple-watch-summary.md).
