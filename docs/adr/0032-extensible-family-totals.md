# ADR-0032 — Stable family ordering and compatible daily and Watch totals

## Status

Accepted (2026-12-20). Extends [ADR 0031](0031-model-family-usage.md).

## Context

A Mac can update while its paired phone or watch still runs an earlier build. Quota 1.6.0 decodes unfamiliar family names as Other. Its summary reader also rejects duplicate families or more than nine entries. Sending a new entry for each additional family could therefore invalidate the entire summary.

## Decision

Use the declaration order of `CompanionModelFamily` for usage tiles, chart stacks and additional provider groups. Drop entries with no positive token count before laying out the usage grid. Filter quota groups independently by actual accounts. Keep the three ring families explicit. Preserve token ranking for the top five models.

On the wire, keep the eight original brands and a single Other entry in the complete usage totals and Watch summary. Include new families in that Other total. An optional `extraFamilyTokens` dictionary gives the token count for each additional family. Accept positive counts only for new families, bounded by the available Other count. Subtract recognised counts from Other exactly once. Leave unknown keys in Other.

Daily points already carry a total, so they keep their existing fields and add the dictionary alongside them. A reader calculates any unclassified remainder using the total and the families it recognises. The optional fields carry family IDs and counts only. The existing model rows, CloudKit schema and 8 KiB Watch budget stay in place.

## Consequences

A device can upgrade independently without losing chart totals or the other device's quota readings. A new receiver may still show Other until a sender with the expanded catalogue refreshes. A new family requires a distinct raw ID, recognition tests, bundled artwork and light and dark chart colours. Never reuse an existing raw ID.
