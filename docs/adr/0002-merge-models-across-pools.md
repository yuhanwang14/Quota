# ADR-0002: Merge the same model across account pools and providers

## Status

Accepted (2026-12-06)

## Context

The same model appears under different names in several places. Both Anthropic account pools have claude-opus-5-5. ocx model names carry a routing prefix (for example `main/gpt-6.2-sol` and `p000001/gpt-6.2-sol`). Claude Code model names carry a date suffix. Some names also carry a reasoning-effort suffix. Splitting rows by raw name breaks one model into many rows and hides its real usage.

## Decision

`ModelCanonicalizer` normalizes model names. It strips routing prefixes, date suffixes, and reasoning-effort suffixes, and it produces a single display name. The usage tables and the price table both align on the canonical name. A merged row keeps the breakdown for each source, and the UI can expand it.

Since 2026-12-03, Antigravity records responses from the same Gemini 4 Neon model as `gemini-4-neon-a`. Both have the same model ID in the local records, and Neon A cannot be selected in `agy models`. So `ModelCanonicalizer.servingAliases` merges it into `gemini-4-neon`.

## Consequences

- The price table needs only one copy, maintained by canonical name.
- When a new naming pattern appears, `ModelCanonicalizer` must be updated. Otherwise the model gets a row of its own. Check with the list of model display names from `--dump-snapshot`.
