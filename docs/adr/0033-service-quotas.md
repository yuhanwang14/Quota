# ADR-0033 — Service and plan quotas independent of model usage

## Status

Accepted (2026-12-20). Extends [ADR 0031](0031-model-family-usage.md) and [ADR 0032](0032-extensible-family-totals.md).

## Context

A gateway such as Cursor or OpenCode Go may serve many models. A model brand cannot identify the account that owns a time window, and the presence of a route cannot establish an allowance. Some accounts report a wallet, credit grant or unlimited access without a usable percentage. Reading every registered provider as an active account would crowd real limits out of the phone summary.

## Decision

Keep model canonicalisation, pricing provenance and account identity independent. Model IDs drive usage. A stable service ID groups accounts. Keep separate IDs for distinct plans, including Go and Zen, even when they use the same mark. Reserve the three headline rings for eligible readings from the existing account groups. Only the Gemini pool of native Antigravity can supply its Gemini ring.

Use the existing read-only OpenCodex account response. Interpret shared time windows, recognised balances and provider-specific details. Keep display-only entries out of active quota calculations. Prefer a measured custom window over a display duplicate. A genuine zero, missing data and a disabled window have different meanings. Retain actionable account problems and filter empty additional services before applying the account budget.

Use the same offline catalogue on Mac and iPhone. Encode the stable service ID, optional typed value, reference and expiry flags on the existing summary. Resolve names and artwork locally. Fall back to a legacy category for older summaries and to a generic service for unrecognised IDs. Do not forward credentials, endpoint strings or account-specific model identifiers in service IDs. Keep the existing limits of 64 accounts and six windows per account. Keep the compact Watch payload unchanged.

## Consequences

A new route can start showing known kinds of limits without another sign-in or a provider-specific client in Quota. A new service name, artwork or unit may require a catalogue or parser change. The provider remains responsible for the availability and freshness of a reading. The Mac can show more detail than the bounded phone summary. Old clients can ignore the new fields while retaining their rings and usage totals.
