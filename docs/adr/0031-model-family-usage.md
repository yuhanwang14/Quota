# ADR-0031 — Model family totals, offline marks and quota sections

## Status

Accepted (2026-12-20). Extends [ADR 0028](0028-iphone-provider-art-and-previews.md) and [ADR 0030](0030-unified-splash-usage.md).

## Context

A single gateway can serve models from different vendors. A provider name can identify an account, but it cannot reliably attribute the tokens from every request. A short list of top models can also hide a family that accounts for a large share of usage across several models.

## Decision

Use one ordered set of model families in QuotaShared. The three quota instruments explicitly use Claude, GPT and Gemini. Recognised additional providers get separate account sections. Keep the local Splash profile out of quota readings.

Use the requested model's canonical ID to classify usage. Fall back to a known resolved model for an unrecognised route. Local and hosted Qwen belong to the same family. Keep the native identity for pricing and duplicate suppression. Bundle the marks and colour variants in QuotaDesign. No device fetches artwork at runtime.

Calculate family totals from the complete ranking. Use daily totals to fill missing attribution only when the differences fit inside the remaining token count. Assign any remainder to Other. When the Mac trims the companion ranking or history, include the complete totals. Send today's totals to the watch separately from the top five. Each entry contains only a family and a token count.

Keep the existing snapshot and CloudKit schema. Continue encoding the old family and account group keys. The existing optional `usageFamily` carries Qwen. New families travel in optional `usageBrand`, `providerBrand` and daily count fields. Legacy clients retain the total and can show unfamiliar families under Other.

## Consequences

A family remains visible even when its models fall below the ranking cutoff. Older senders may provide less detail until the Mac refreshes. Unused families have no usage tiles. A provider account can appear in Quota before it has made its first request.
