# Companion data inventory

Quota collects usage on the Mac. With Automatic Sync enabled, an eligible signed build publishes a summary to your own iCloud account. The iPhone reads that summary and sends a smaller one to its paired watch. No public sharing link is created.

## What each surface can read

| Destination | Channel | Scope |
| --- | --- | --- |
| iCloud | Private CloudKit database in `iCloud.com.yuhanwang.quota` | One `MacSnapshot` record per Mac in the `QuotaCompanion` zone. A random device UUID identifies the record. Generation time and schema version are plain record fields. The payload is a CloudKit encrypted field. |
| iPhone and its widgets | Shared app group | The selected Mac snapshot is cached alongside a hash of the iCloud user identifier. The hash stays on the phone. Widgets read locally. |
| Apple Watch | WatchConnectivity application context `quota.watch.v1` | Up to 8 KiB. Quota rings, freshness, today's usage and cost, family totals, five leading models, counts and tokens for the rest, language and an example flag. No individual accounts or daily history. |
| Live Activity and Dynamic Island | ActivityKit on iPhone | Remaining quota for Claude, GPT and Gemini, available five-hour and weekly readings, update times, today's request and token counts. An example flag is a static attribute. |
| Mac desktop widgets | Local shared storage | Rings, freshness, alert level, today and seven-day counters, and up to seven daily family breakdowns. The Mac removes account groups, model rows and costs for this cache. |

The Mac encodes a validated `CompanionSnapshot` as JSON with ISO 8601 dates and compresses it using LZFSE. The compressed limit is 512 KiB. The codec allows up to 64 accounts, six windows per account, 400 daily points and 512 model rows per range. The first 30 rows use the legacy list for compatibility. Rankings initially display five. Aggregate family totals can cover models beyond a truncated list.

### How to interpret the readings

- **Identity.** Account IDs become short opaque hashes. Display names can include a masked email, plan, service, pool or short disambiguation code. Services use a catalog identifier. The phone resolves the artwork and title locally.
- **Allowance.** Windows carry a remaining fraction or an amount, a credit count or unlimited status. Monetary values include a currency symbol or code. A time can be a reset or expiry. A reference window may be displayed but cannot trigger a quota alert. The shared quota timestamp is the oldest successful visible reading.
- **Usage.** Today, seven days, 30 days and all time share a format. Cost is an API-equivalent estimate. Model names may reveal which products you use. An extra family map stores token counts by family identifier. Local Splash contributes to the same totals at zero API cost.
- **Request counts.** An optional completeness flag separates unavailable counts from measured zeros. The phone labels a partial count as known requests. Small surfaces omit incomplete counts. In older snapshots without the flag, a positive count is a known subtotal. A zero without evidence of completeness is unavailable.
- **Exclusions.** The projector omits disabled sources, full email addresses, API keys, raw account identifiers, local account folder names, paths, prompts, responses, raw logs, diagnostics and preference files. No commands or model controls travel through this channel.

Session, proxy and local inference measurements feed the same usage summaries as the existing sources. Source switches apply before projection. The companion receives no transcript identifiers, file stamps, local installation details or date-matching evidence.

The Mac excludes the additional Claude Code activity dates before projection. Their count does not affect the companion’s daily usage or refresh time.

## Stopping sync and removing data

In Mac Settings, open **Sync to iPhone** and turn off **Automatic Sync** to stop publishing. A write already sent may complete. **Delete This Mac’s iCloud Snapshot…** asks for confirmation. **Turn Off Sync and Delete** disables automatic sync before removing this Mac’s record. Automatic sync stays off if the request fails. Other Macs have independent records. Removing the phone app alone leaves the cloud record in place. An account change invalidates the phone cache and queues an empty Watch context. An offline watch can retain its last reading until delivery.

## Field reference

The table uses serialized names, including compatibility keys. Optional values may be absent. `CompanionWindowValue` lists the case names of a tagged value. `QuotaService` is a single ID. `AdditionalFamilyTokens` is a string-to-integer map. The local cache envelope, watch context and Live Activity have separate rows because they travel on different channels.

| Type | Serialized keys |
| --- | --- |
| `MacSnapshot` | `generatedAt`, `payload`, `schemaVersion` |
| `CompanionRing` | `alertLevel`, `family`, `fiveHourRemaining`, `remainingFraction`, `weeklyRemaining` |
| `CompanionWindow` | `alertLevel`, `generatedIndex`, `generatedKind`, `isDisabled`, `isDisplayOnly`, `isExpiry`, `kind`, `label`, `remainingFraction`, `resetsAt`, `value` |
| `CompanionAccount` | `id`, `isStarred`, `isUnclassifiedName`, `isUnclassifiedPoolLabel`, `name`, `planLevel`, `planTitle`, `poolKind`, `poolLabel`, `providerBrand`, `quotaService`, `slotKind`, `slotTag`, `status`, `windows` |
| `CompanionAccountGroup` | `accounts`, `group` |
| `CompanionDailyPoint` | `claudeTokens`, `date`, `estimatedCostUsd`, `extraFamilyTokens`, `geminiTokens`, `glmTokens`, `gptTokens`, `grokTokens`, `kimiTokens`, `minimaxTokens`, `otherTokens`, `qwenTokens`, `totalTokens` |
| `CompanionModelRow` | `displayName`, `estimatedCostUsd`, `family`, `isUnclassified`, `requestCountIncomplete`, `requests`, `totalTokens`, `usageBrand`, `usageFamily` |
| `CompanionUsageSummary` | `additionalModels`, `cacheHitRate`, `cacheReadTokens`, `daily`, `estimatedCostUsd`, `extraFamilyTokens`, `fullFamilyUsage`, `inputTokens`, `models`, `outputTokens`, `range`, `requestCountIncomplete`, `requests`, `totalTokens`, `unpricedTokens` |
| `CompanionSnapshot` | `generatedAt`, `groups`, `overallAlertLevel`, `quotaUpdatedAt`, `rings`, `schemaVersion`, `timeZoneIdentifier`, `usage`, `usageUpdatedAt` |
| `FamilyUsage` | `family`, `tokens` |
| `WatchModelUsage` | `displayName`, `family`, `requestCountIncomplete`, `requests`, `totalTokens`, `usageBrand`, `usageFamily` |
| `WatchSummary` | `cacheHitRate`, `estimatedCostUsd`, `extraFamilyTokens`, `families`, `generatedAt`, `inputTokens`, `isExample`, `languageCode`, `outputTokens`, `quotaUpdatedAt`, `remainingModelCount`, `remainingModelTokens`, `requestCountIncomplete`, `requests`, `rings`, `timeZoneIdentifier`, `todayTokens`, `topModels`, `usageUpdatedAt` |
| `CompanionCacheEntry` | `payload`, `userHash` |
| `CompanionWindowValue` | `credits`, `money`, `unlimited` |
| `QuotaActivity` | `example` |
| `QuotaActivity.ContentState` | `claude`, `claudeFiveHour`, `claudeWeekly`, `gemini`, `geminiFiveHour`, `geminiWeekly`, `generatedAt`, `gpt`, `gptFiveHour`, `gptWeekly`, `requestCountIncomplete`, `requests`, `tokens`, `updatedAt` |

## Maintaining the contract

Before adding a field, identify its recipient, test redaction, check old readers and update the privacy notice when the data category changes. Use `python3 scripts/check-companion-fields.py --print-table` to inspect the proposed field list. The check compares the Swift stored properties and explicit coding keys with this table. It does not inspect actual user data or prove that a custom encoder is safe. Review changes to codecs and projections separately.

See [CloudKit publishing](adr/0022-iphone-companion-cloudkit.md), [account isolation](adr/0023-iphone-cache-and-history.md), [watch delivery](adr/0024-apple-watch-summary.md), [widgets](adr/0025-widget-and-live-activity.md), [service quotas](adr/0033-service-quotas.md) and [cancellation](adr/0034-sync-and-update-cancellation.md).
