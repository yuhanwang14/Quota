# ADR-0046 · Convert published model prices to USD using ECB reference rates

## Status

Accepted on 2 January 2027. Extends the read-only network boundary in [ADR 0020](0020-in-app-updates.md) and [ADR 0022](0022-iphone-companion-cloudkit.md).

## Context

The [Ling API price sheet](https://developer.ant-ling.com/en/docs/models/price/) quotes CNY per million tokens. Quota adds model estimates across providers and sends USD totals to companion devices. Adding CNY numbers directly would inflate those totals. Hard-coded exchange rates would age between releases.

## Decision

Keep list prices in their original currency. Prefer a valid native USD amount and then a published USD price. A model must match its pricing window and have usable metering data. Exclude local runtimes and free routes from hosted supplements. Keep account balances and credits separate from cost estimates.

For eligible OpenCodex or client log rows, convert foreign amounts using the latest public [ECB reference rates](https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html). Calculate the cross rate as units of USD per euro divided by units of the source currency per euro. Apply that factor once before adding to USD totals. A client's local and paid usage can share a name and day. Carry only the eligible part of that row through conversion.

The Mac requests a single, fixed, query-free daily table over HTTPS. The request takes no usage-derived input. The client disables cookies, credentials, URL caching and redirects. It limits the resource timeout to six seconds and reads at most 32 KiB. Reject malformed XML, declarations of external entities, invalid calendar dates, duplicate codes, missing required quotes, nonpositive or nonfinite values, future days and regressions. The ECB can see the source IP and request time. No model names, accounts, amounts or currency selection are sent.

A shared actor coalesces requests. It stores the validated public table, publication day and check time in local defaults. Reuse a result for six hours, throttle retries for 15 minutes and accept reference dates at most seven UTC days old. Snapshot restoration is local. Diagnostics identifies the rate day or a missing rate. A cached estimate retains its original day until the report refreshes or its price catalog changes.

## Consequences

The same tokens can have a different USD estimate after rates change. A fresh report without a usable rate keeps those tokens and excludes their cost, including from companion totals. The companion schema stays the same. Only the Mac needs this network exception. Offline tests supply synthetic XML and a clock. The read-only audit checks the host, request policy and file boundary.
