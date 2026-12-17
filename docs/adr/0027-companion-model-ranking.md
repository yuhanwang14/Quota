# ADR-0027: Compatible model lists and a bounded Apple Watch summary

## Status

Accepted (2026-12-17)

## Context

The Mac may see dozens of models in one period. Earlier phones reject a snapshot if any `models` array exceeds 30 rows. Expanding a list on a newer phone must leave sync working for older clients on the same iCloud account.

## Decision

The Mac keeps the first 30 rows in `models` and puts the rest in the optional `additionalModels` array. Both parts pass the same text checks. Together they hold at most 512 rows per range. Schema version 1 and the 512 KiB compressed payload limit stay in force.

The phone ranks named models by tokens, then requests, preserving Mac order for ties. Unclassified rows stay separate. The first five are visible immediately. The disclosure sums the remaining rows, omitting missing prices and showing an unavailable value when no prices are known.

The paired watch receives optional daily input and output counts, estimated cost, and up to five rows containing a model name, family, tokens and requests. Further models contribute only a count and a token total. Validate the full name before shortening it at a character boundary to fit 256 UTF-8 bytes. The phone and watch enforce an 8 KiB limit on the version 1 WatchConnectivity context payload.

## Consequences

Older phones can ignore the extension. New phones see only the rows the Mac last published. Totals for a time range still come from the full Mac report. The watch needs no account labels, daily history, new entitlements or direct iCloud access.
