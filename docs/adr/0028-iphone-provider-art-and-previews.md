# ADR-0028 — Offline iPhone provider icons and isolated previews

## Status

Accepted (2026-12-18)

## Context

The Mac can read installed application icons using AppKit. The phone has only the provider group and a private summary. Earlier iPhone releases could display examples while a real cache remained on disk. Switching that preference off during upgrade could expose a previous account's readings before iCloud verifies the current account.

## Decision

Bundle three provider marks in the phone asset catalog. Keep their license in the app and their sources in [Third-party notices](../../THIRD_PARTY_NOTICES.md). Use a system symbol for unknown groups. The companion payload and network policy stay unchanged.

Remove the sample switch and its empty-state shortcut. A Debug simulator can display a temporary local fixture. The widget gallery keeps its own placeholders. Neither feeds the live timeline or sync pipeline.

While the legacy sample flag is set, widgets return no readings. Retire the flag after checking the account against the cache or clearing that cache. End legacy sample Live Activities and reject sample messages at the watch receiver. Keep the wire field for earlier clients.

## Consequences

An upgrade from sample mode can show an empty widget until the first account check. The next real snapshot populates all surfaces through the usual paths. TestFlight setup instructions direct testers to the Connection Guide.
