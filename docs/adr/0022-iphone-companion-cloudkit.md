# ADR-0022: iPhone companion through the CloudKit private database

## Status

Accepted (2026-12-12)

## Context

Quota collects everything on the Mac and showed it only in the menu bar, the panel and the detail window. Users also want the quota rings, alerts and recent usage on an iPhone and in widgets when they are away from the Mac.

The Mac had no channel to another device. A server run by the project would have to host accounts and would hold everyone's usage. A direct link over the local network would need pairing, a listener on the Mac and both devices on the same network. The CloudKit private database belongs to the user's own Apple Account, needs no server, and the developer cannot read it. Fields stored in `CKRecord.encryptedValues` are encrypted on the device with key material from the user's iCloud Keychain before upload ([Encrypting User Data](https://developer.apple.com/documentation/cloudkit/encrypting-user-data)).

CloudKit entitlements are restricted on macOS. A Developer ID build that claims them needs an embedded provisioning profile, and `CKContainer` traps at runtime when the running binary lacks the iCloud container entitlement. Local ad-hoc builds and `swift run` cannot carry that profile.

## Decision

1. Shared contract (`Sources/QuotaShared`)
   - `CompanionSnapshot` is the only data that leaves the Mac. It holds rings per model family, the overall alert level, account groups, and usage summaries for today, 7 days, 30 days and all time. `CompanionSnapshotCodec` encodes it as JSON compressed with LZFSE, refuses payloads over 512 KB, and rejects any string longer than 64 characters, with a line break, or containing `@`, `/Users/`, `sk-`, `****` or `file://`.
   - `CompanionCloudSchema` pins the container `iCloud.com.yuhanwang.quota`, the zone `QuotaCompanion`, the record type `MacSnapshot` and its keys. The module uses only Foundation and builds for macOS 26 and iOS 26, so the iPhone app decodes with the same code.
2. Projection (`CompanionSnapshotProjector` in QuotaCore)
   - The projector maps the coordinator snapshot, preferences and a clock to a `CompanionSnapshot`. It never serializes `CoordinatorSnapshot` or the `--dump-snapshot` output.
   - Rings use `FocusAggregator.capacityWeightedRemainingFractionByGroup` with the resolved starred accounts and `PlanCapacity.effectiveMultiplier`, so they match the menu bar. The order is Claude, GPT, Gemini, as in the menu bar. The overall alert level is `FocusStatus.alertLevel`. Ring and window alert levels come from `MenuBarAlertLevel(remainingFraction:)`, which now holds the 5 % and 20 % thresholds that `FocusAggregator` also uses.
   - Accounts keep the masked email names the Mac UI shows (such as `o***e`, the shape `AgyPlanRecord.isValidMaskedEmail` accepts), plain vendor names such as `Claude` or `DeepSeek API`, slot tags and the agy pool labels (`Gemini`, `Claude & GPT`). Plan titles and levels come from `PlanBadge`. Status follows the panel's tags (`Reauth`, `Paused`, `Issue`). Windows list the primary windows and then the secondary windows.
   - Some Mac names and disambiguators are built from identifiers. ocx marks duplicate names with the first six characters of the account id, extra ocx API keys are named `<Vendor> API #<first four characters of the account id>`, and agy falls back to the local account folder name or appends it to duplicate masked names. The companion replaces each of these with a label made of the plan title (or the provider name) and the first four hex characters of the SHA-256 of the account id, for example `Plus · 3f2a`. A duplicate agy name keeps its masked email part (`q***z · 3f2a`). For agy the hash covers the account part of the id, so both pools of one account share the suffix. Any other name that is neither a masked email nor a vendor name is replaced the same way.
   - Usage summaries come from `OverviewReport.build` for the four `UsageRange` values with the same source gating as the panel. Daily points carry `tokensByFamily` split into Claude, GPT, Gemini and other. Model rows keep the report's order.
   - Sources that are disabled in preferences or not installed are left out of quota and usage entirely.
   - Account ids become the first 16 hex characters of their SHA-256. Reset times are rounded to the minute and other times to the second. Values that are not finite become `nil`.
   - Every string passes the codec's own validation before it is used. A failing account name falls back to the masked local part of an email, the sanitized name cut to 64 characters, the vendor name and finally the group title. A failing model name is cut to 64 characters or dropped. A failing label, window or day is dropped. Lists are capped at 64 accounts, 6 windows per account and 400 daily points. [ADR 0027](0027-companion-model-ranking.md) extends the original 30 model rows to 512 per range.
3. Transport (`Sources/Quota/Sync/CompanionCloudSync.swift`)
   - This is the only file in `Sources/` that imports CloudKit. `scripts/audit-readonly.sh` fails when CloudKit appears anywhere else, and checks that the file uses the private database, stores the payload in `encryptedValues`, creates `CKContainer` only after the eligibility guard, and never sees `CoordinatorSnapshot`, `DumpSnapshotPayload`, `JSONEncoder` or `URLSession`.
   - Each Mac writes one `MacSnapshot` record named `mac-<device id>` in the zone `QuotaCompanion` of the private database. The device id is a random UUID stored in `UserPreferences.companionDeviceID` when the Mac first publishes. The payload goes in `encryptedValues["payload"]`. `generatedAt` and `schemaVersion` are plain fields so the iPhone can sort and filter records without decrypting them. Saves use `savePolicy .allKeys` and replace the whole record.
   - The zone is created before the first save of a session and created again when a save reports `zoneNotFound`.
4. Cadence (`CompanionSyncPolicy`, `CompanionStateFingerprint`, `CompanionSyncController`)
   - `CompanionSyncPolicy` is a pure value type in QuotaCore and holds every decision. The controller in the app target only executes it.
   - A state change schedules a build 60 seconds after the first unpublished change, so quota polls every few seconds coalesce into one publish. A rise in the overall alert level builds at once. A heartbeat builds every 15 minutes without changes, so the iPhone can tell live data from stale data.
   - `CompanionStateFingerprint` compares the quota accounts, stars, alert level, usage version stamps, source availability, capacity overrides, disabled sources and local day. Coordinator broadcasts that change none of these, such as refresh flags, do not schedule a build. An idle Mac builds only for the heartbeat.
   - The payload signature is the encoded snapshot with its refresh times removed. A build whose signature matches the last successful publish is skipped until the heartbeat is due.
   - A change that arrives while a publish is in flight stays pending.
   - No build is scheduled until the coordinator has finished its first source availability probe (`CoordinatorSnapshot.hasProbedSourceAvailability`). The cached snapshot at launch treats every source as installed, so publishing earlier could include a source that has since been removed. Alert escalation is immediate once the probe is done.
   - A failed save forgets the last published signature, because the save may have reached CloudKit before the response was lost. The next build always publishes, and a successful publish clears the failure count and the retry time. A skip therefore only happens after a confirmed publish and never leaves a retry pending.
   - Failures back off from 30 seconds, doubling up to 30 minutes. A longer `CKError.retryAfterSeconds` wins and also delays alert escalation. Missing iCloud sign-in, restricted accounts, full iCloud storage, network loss and service errors become states in the settings status line. `CKAccountChanged` restarts the sync session from scratch.
   - Building the payload runs in a utility-priority task off the main thread.
5. Background freshness
   - While sync is on and the iCloud account is available, the controller calls `RefreshCoordinator.onUsageRangeSelected` for the four ranges every 5 minutes. This is the entry point the panel uses when the user picks a range. The coordinator's limits still apply (60 seconds for today's ocx usage, 180 seconds for 7 and 30 days, 600 seconds for all time, and the 300-second floor with file stamps for local history), and nothing is forced. Full-history scans therefore run no more often than while the detail window is open.
   - The loop pauses while the Mac sleeps and while Low Power Mode is on. Quota polling keeps its existing schedule.
6. Default-on switch and deletion
   - `UserPreferences.companionSyncEnabled` defaults to `true` and decodes leniently, like the other preferences. The data goes only to the user's own private database, encrypted, and the iPhone app shows nothing without it.
   - Settings has a `Sync to iPhone` section with the `Automatic Sync` switch, a status line (`Synced · 3m ago`, `Waiting to Sync`, `Not Signed In to iCloud`, `Local build, sync unavailable`, an error, or `Off`) and `Delete iCloud Data`.
   - Turning the switch off stops publishing and the 5-minute refresh loop. `Delete iCloud Data` turns the switch off, waits for a publish in flight, then deletes this Mac's record. The zone stays because the iPhone's zone subscription is attached to it and other Macs may still publish there.
   - When CloudKit reports `userDeletedZone`, the user removed the data in iCloud settings. The Mac turns sync off and shows the reason instead of uploading again.
7. Eligibility and signing
   - Before any `CKContainer` exists, `CompanionSyncEligibility.current()` reads `com.apple.developer.icloud-container-identifiers` from the running binary with `SecTaskCreateFromSelf` and `SecTaskCopyValueForEntitlement`. Only a list that contains `iCloud.com.yuhanwang.quota` is eligible. `CompanionCloudSync` has a failable initializer that returns `nil` for any other result.
   - Ineligible builds show `Local build, sync unavailable`, never touch CloudKit and run no extra refreshes. The menu bar app behaves exactly as before when sync is ineligible or off.
   - `Assets/QuotaCloudKit.entitlements` holds the application identifier `H757XFW8A9.com.yuhanwang.quota`, the team identifier, the CloudKit service, the container and the Production environment. `scripts/build-app.sh` copies the profile named by `QUOTA_PROVISIONING_PROFILE` to `Quota.app/Contents/embedded.provisionprofile` and signs with these entitlements. It refuses to start when a profile is set together with the ad-hoc identity, so an ad-hoc build can never claim the restricted entitlements. Without the variable the bundle is signed exactly as before. `scripts/release.sh` checks that the profile grants the application identifier and the container, and that the staged app embeds it and carries the entitlements. `release.yml` decodes the optional `MAC_PROVISIONING_PROFILE_BASE64` secret. Hardened runtime, timestamps and notarization are unchanged.

## What leaves the Mac

- Masked account names, account pool labels and slot tags, plan titles and levels, star flags and account status.
- Window labels with remaining fractions, reset times rounded to the minute and alert levels.
- Ring fractions for Claude, GPT and Gemini and the overall alert level.
- Request counts, token counts, cache hit rates, unpriced token counts and API-equivalent cost estimates for today, 7 days, 30 days and all time.
- Daily token totals and costs split into Claude, GPT, Gemini and other, and model display names with their requests, tokens and costs.
- The Mac's time zone identifier, the generation time and the last quota and usage refresh times.

## What never leaves the Mac

- Emails, API keys, masked key fragments and local paths.
- Raw account ids, ocx account id prefixes, API account id prefixes, local agy account folder names, ocx account labels and account pool log labels.
- Conversation content, prompts, file names, workspace names and thread metadata.
- `CoordinatorSnapshot`, the `--dump-snapshot` output, caches, preferences and diagnostics.

## Consequences

- Quota now writes to the network, but only through CloudKit to the user's own private database, only from a build signed with the provisioning profile, and only while the switch is on. The updater keeps its read-only HTTPS GET boundary.
- Official builds made without the `MAC_PROVISIONING_PROFILE_BASE64` secret also show `Local build, sync unavailable`, because they lack the entitlement.
- The record type `MacSnapshot` with the encrypted `payload` field must be deployed to the Production environment in the CloudKit console before release builds can save.
- Each Mac keeps one record of about 10 KB in the user's iCloud storage.
- Macs on earlier versions publish nothing. The iPhone app ignores payloads whose `schemaVersion` is newer than it understands.

See [ADR 0034](0034-sync-and-update-cancellation.md) for cancellation and account invalidation.
