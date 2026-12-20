# ADR-0029 — Native Splash accounting and local Qwen controls

## Status

Accepted for 1.5.0 (2026-12-20). [ADR 0030](0030-unified-splash-usage.md) supersedes discovery and control in 1.5.1.

## Context

A Mac may have a managed Splash service that serves Qwen4 35B over loopback. Pi Agent and other clients can use it directly. Counting only routed traffic would miss direct calls. Counting both would duplicate requests. The service can remain available after releasing weights.

## Decision

Discover the deployment through the fixed local installation in [Data sources](../data-sources.md#splash). Validate the launch agent, model and draft files, selection, wrapper, service script digest, ownership and access modes before invoking the allow-listed service commands. Never accept a path or command-line arguments over the wire. A missing or unrecognized installation yields no local section. A failed probe of a recognized service leaves the switch disabled.

Read completed requests from the managed Splash log. Keep a bounded numeric checkpoint and file identity under Quota's cache directory. Reject linked files and rebuild on replacement or truncation. Place completions without a defensible calendar date only in the all-time total. Exclude the matching local route from proxy totals even when the native log is absent. Reserve a separate provider identity for Splash and set its API cost to zero.

The optional companion field carries state, revision, remote-control permission, the latest acknowledged command ID and result, and numeric aggregates for today, seven days, thirty days and all time. Apple Watch receives only today's local aggregate and the control state. Earlier clients can ignore the field. Old Mac snapshots have no switch.

Mac and iPhone exchange state through the existing private CloudKit database. The phone selects the Mac whose snapshot it displays and checks the signed-in account and current revision again before sending. A watch sends an interactive message to its paired iPhone. An unreachable phone does not queue a future command.

Store one command per Mac in a separate `QuotaModelControl` zone under the same opaque device record name. Reuse the deployed `MacSnapshot` record type and its encrypted payload field. Keep the normal snapshot reader confined to `QuotaCompanion`. The clear fields are the version and issue time. The command payload contains a random ID, the target revision, an on/off value and issue time. Reject unknown fields, messages over 512 bytes and commands outside their 60-second validity window. Use conditional saves to protect another unconsumed request.

An awake, signed Mac reads the command only after publishing under the current account with sync and remote control enabled. It rechecks authorization after the status probe and at the launch boundary. Desired state changes are serialized. The service can decline to stop an active request. Changing permission, switching accounts, sleeping, changing the service's enabled state and completing an action invalidate previous revisions. Acknowledgements trigger an immediate snapshot subject to CloudKit retry deadlines. The UI waits for the Mac's state.

## Consequences

The Mac needs no additional public listener or remote shell. The watch needs a reachable paired phone. Network and CloudKit delays can cause an action to expire, in which case the user can retry. Turning off remote control keeps usage visible. Deleting cloud data removes this Mac's summary and control record. The latter may otherwise retain the last expired command until it is replaced.

The supported service changes its launch-at-login setting together with its running state. Changing the installation profile or service script requires a new compatibility check. Raw log lines, prompts, responses, tools and model paths never enter the companion payload.
