# ADR-0019: Plan tier badges, masked email names and agy plan files

## Status

Accepted (2026-12-09)

## Context

Accounts were named by the custom labels set in ocx, such as `HPro` or `prolite`. These labels say nothing about the account and differ between machines. The plan appeared as grey raw text such as `default_claude_max_5x`.

`agy usage --json` reports no plan. Every agy pool counted as 1 in the capacity-weighted menu bar value, although Ultra plans get many times the Gemini tokens of Pro. On 2026-05-19 the Antigravity team announced that the $100 and $200 Google AI Ultra plans give 5 and 20 times the tokens of Google AI Pro ([Changes to Antigravity plans](https://antigravity.google/blog/changes-to-antigravity-plans/), [Antigravity plans](https://antigravity.google/docs/plans/)). Models other than Gemini keep separate limits, and Google publishes no ratio between tiers for them.

The agy-accounts launcher can read each account's plan from the agy status line and the login email from the account. The status line schema describes the plan as an optional free-form string ([status line](https://antigravity.google/docs/cli/statusline/)). The launcher writes one small plan file per account, and Quota reads it.

## Decision

1. Plan file contract, shared with agy-accounts
   - The file is `~/.agy-accounts/state/plans/<account>.json`. `<account>` is `main` for the primary login or the name of an extra account.
   - The content is one JSON object with exactly `account`, `plan`, `maskedEmail` and `capturedAt`. `plan` is the plan text as agy reports it. `maskedEmail` is only the local part of the email, as its first character, `***` and its last character, or the first character and `***` for a local part of one or two characters. `capturedAt` is an ISO 8601 UTC time.
   - The launcher writes the file atomically with mode 0600. The raw email, the domain, quota, tokens and any other payload are never written.
2. Reading (`AgyPlanFile`)
   - Quota reads only `main.json` and the files of discovered extra accounts, through `AgyAccountDiscovery.planRecord(forAccount:)`. Other names are refused before any file access.
   - From `~/.agy-accounts` the reader opens `state`, `plans` and the file level by level. Each component is checked with `fstatat` and `AT_SYMLINK_NOFOLLOW`, opened read-only with `openat` and `O_NOFOLLOW`, and must keep the same device and inode after the open. A symbolic link at any level, a file that is not regular or a file over 4096 bytes is rejected.
   - The object must have exactly the four keys. `account` must match the file name. `plan` must have visible text, at most 64 characters and no line break. `maskedEmail` must match `^[^@\s*]{1}\*\*\*[^@\s*]?$`, so it never contains `@`. `capturedAt` must parse as ISO 8601. Both `plan` and `maskedEmail` pass through `TextSanitizer`.
   - A missing or invalid file means an unknown plan and no email name. Nothing is cached apart from the resulting account rows.
   - The coordinator reads the files at the start of every agy quota refresh and applies them to the pools of each account after its `agy usage --json` succeeds.
3. Capacity (`PlanCapacity`)
   - Gemini pools of agy accounts use the table below. The match ignores letter case. Claude and GPT pools always count as 1.

     | Plan text | Multiplier |
     | --- | --- |
     | `Google AI Ultra`, `Ultra` | 20 |
     | `Google AI Pro`, `Pro` | 1 |
     | `Free`, `Antigravity Starter Quota`, anything else | 1 |

   - The plan text does not say which Ultra plan an account has, so Ultra counts as 20. The $100 plan is set to 5 with the existing per-account multiplier menu. Saved overrides always win over the plan (`PlanCapacity.effectiveMultiplier`).
   - A pool is a Gemini pool when its id ends in the group `Gemini Models` (`AgyQuotaMapper.isGeminiPool`). The default stars use the same check.
4. Names
   - An ocx account that is not an API key is named by the masked local part of its `email`, with the masking `TextSanitizer` already uses. When `email` is missing and `label` is itself an email, the label's local part is masked instead. Otherwise the account is named by its vendor. Custom labels are never shown.
   - Accounts in the same provider group that end up with the same name get the first six characters of the account id as their disambiguator. API keys keep `<Vendor> API`.
   - An agy pool is named by its account. The name is `maskedEmail` from the plan file, or `agy` for the primary and the account name for an extra account when there is none. The pool (`Gemini` or `Claude & GPT`) moves to the disambiguator, so every row reads as name, badge and pool. Two agy accounts with the same masked email become `<masked> · main` and `<masked> · <name>`.
   - The panel, the settings star and multiplier list, the hover cards and the Cursor account list in the detail window use these names. Error banners keep `agy · <name>`, because they name the launcher account when no data exists.
   - The account pool table in the detail window keeps the log labels from `ocx usage` (`main`, `p…`, `o…`, `k…`). Most of them are random ids kept in the ocx configuration, which Quota must not read, so they cannot be matched to accounts.
5. Badge (`PlanBadge`, `PlanBadgeView`)
   - The badge follows the name. Its title comes from a table per provider, for example `prolite` as Pro Lite, `default_claude_max_5x` as Max 5x and `Google AI Ultra` as Ultra. An unknown plan shows its raw value in title case.
   - The level comes from the plan's own multiplier. Entry is 1 or less, middle is above 1 and below 10, and top is 10 or more. For agy the Gemini multiplier sets the level of both pools, so an Ultra account looks the same in each. Overrides do not change the level.
   - The capsule has the size of the slot tag. Entry is neutral with a light fill and a hairline outline, so it differs from the filled slot tags. Middle has a soft blue tint. Top has an indigo to purple gradient. Orange is never used.
   - Reduce Transparency doubles the fill. Increase Contrast draws a 1pt outline and uses the primary text colour for entry badges. Differentiate Without Color adds one chevron to middle badges and two to top badges. The flags come from `NSWorkspace` like the other accessibility flags of `AppStore`.
   - The hover card of a quota row adds one line with the badge title and the multiplier in use, for example "Ultra · Capacity ×20". The panel shows no other hint text.

## Consequences

- Names stay the same across machines and do not depend on ocx labels.
- Without the launcher or its plan files, agy accounts keep the fallback names, show no badge and count as 1, as before.
- An account on the $100 Ultra plan counts as 20 until its multiplier is set to 5.
- New plan wording from agy shows as a title-cased badge and counts as 1 until the table learns it.
- Cached agy rows from older versions keep their old names until the next agy refresh.
