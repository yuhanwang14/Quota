# Quota for iPhone and Apple Watch

The iPhone app and its widgets show the snapshot that Quota for Mac publishes to the user's CloudKit private database. They never read local data sources, and they never write CloudKit records. The only CloudKit write is the database subscription for silent pushes.

## Install a beta

Install [TestFlight](https://apps.apple.com/app/testflight/id899247664) on an iPhone running iOS 26 or later. Accept a Quota invitation and install the build. On a paired Apple Watch running watchOS 26 or later, use automatic app installation or tap **Install** beside Quota in the iPhone Watch app. The watch receives updates from the phone. A signed Mac release using the same iCloud account supplies the data.

Without an invitation, use the [simulator instructions](#build-in-the-simulator) with synthetic previews. The [companion data inventory](../docs/companion-data.md) explains what each device receives.

## Layout

| Path | Contents |
| --- | --- |
| `iOS/QuotaPhone.xcodeproj` | Hand-written project in format 77. Source folders are synchronized groups, so a new file joins its target without project edits. Shared schemes cover the app, widgets and watch. |
| `iOS/QuotaPhone/` | App target `com.yuhanwang.quota.ios`. `CompanionCloudSync.swift` is the only file that imports CloudKit. |
| `iOS/QuotaWidgets/` | WidgetKit extension `com.yuhanwang.quota.ios.widgets`. It reads only the App Group cache. |
| `iOS/Shared/` | Code compiled into both targets. It holds the App Group cache, preferences, family colours, rings and bars. |
| `iOS/QuotaWatch/` | Paired watchOS 26 app embedded by QuotaPhone. Open the QuotaWatch scheme to run it on a paired simulator. See [ADR 0024](../docs/adr/0024-apple-watch-summary.md). |
| `iOS/Config/` | Info.plist files, entitlements and `ExportOptions.plist`. This folder belongs to no target. |

All three targets link the QuotaShared and [QuotaDesign](../docs/design-system.md) products of the Swift package at the repository root. The project targets iOS 26.0 in Swift 6 language mode.

## Data flow

1. Quota for Mac writes `MacSnapshot` records into the `QuotaCompanion` zone of `iCloud.com.yuhanwang.quota`. The LZFSE payload sits in `encryptedValues`.
2. The app fetches the zone with record zone changes. It uses no `CKQuery`, so the schema needs no queryable indexes. Records are collected by record ID across pages, and each page's deletions are applied before the newest snapshot is chosen. Any record-level error aborts the fetch.
3. The app chooses the newest readable snapshot by `generatedAt`, breaking ties by CloudKit record name. It compares the entire snapshot before replacing the App Group cache and reloading widget timelines. The protected cache stores the compressed payload and a hash of the verified account. See [ADR 0023](../docs/adr/0023-iphone-cache-and-history.md).
4. The app saves the `CKDatabaseSubscription` `quota-companion-zone-changes` once per iCloud user. It stores a SHA-256 hash of the CloudKit user record ID and saves the subscription again when the hash changes, when `CKAccountChanged` arrives or after the account signs out. Each silent push runs the same fetch and then calls the completion handler.
5. The app also fetches on launch, whenever the scene becomes active, and on pull to refresh.
6. Widgets add an entry every 10 minutes plus one at the moment the snapshot turns stale, and ask for a new timeline after 30 minutes. The app reloads them whenever the cache changes.
7. Usage ranks `allModels` for the selected period and folds rows after the first five. The phone sends the paired watch today's five leaders, a combined count and token total for the rest, and the token total for each active model family. The watch has native Quota, Usage and Models pages. See [ADR 0027](../docs/adr/0027-companion-model-ranking.md).

| Situation | Behaviour |
| --- | --- |
| Signed out, restricted or switched accounts | The app cancels the old refresh, drops its local snapshot, resets the subscription marker and requests new widget timelines. |
| Zone not found, or a complete fetch finds no `MacSnapshot` records | The app clears the cache. Tap Sync Now to retry or open Settings → Devices → Connection Guide to check the Mac setup. |
| Newer schema version from the Mac | The app keeps the last readable snapshot and shows Update Quota. |
| Newest record has no readable payload | The app keeps the last readable snapshot and shows Unable to Read Data. |
| Network, service or record-level errors | A previously verified, same-account snapshot stays available. A cold start hides the cache until the app verifies its owner. |
| Snapshot older than 30 minutes | The freshness banner and the Home Screen widgets switch to an orange warning. Lock Screen widgets dim their values and show a small clock. |

## Local Qwen usage

When the Mac detects Splash, Qwen4 35B participates in the standard usage totals, chart and ranked models. Both companions remain read-only. [ADR 0030](../docs/adr/0030-unified-splash-usage.md) covers compatibility with earlier builds.

## Usage charts

When several families have usage, use the menu beside **Model families**. The default view is **Family ranking**. Switch to **Token share** for a donut chart with a full legend, or **Family cards** for the original grid. Tap a row, segment or card to see the family's share and model rows. On the watch, tap **By family** on the Models page to see today's active families. The phone and watch remember their choices separately. Family totals include models beyond the top five. Claude, GPT and Gemini remain the three quota families. A compact surface can show the tightest available quota. See [ADR 0031](../docs/adr/0031-model-family-usage.md) and [ADR 0038](../docs/adr/0038-family-usage-views.md).

Tap a bar or expand **Daily Breakdown** below the chart to see the selected date and its family totals. Use the arrows to move through adjacent dates. Tap the same bar again or collapse the row to clear the selection. The summary and family list always cover the full period.

All time opens a daily heatmap. Tap a square to inspect a date or switch to weekly bars with a four-week average. A 30-day chart overlays a seven-day average. Daily detail covers up to 400 calendar days, while the all-time headline includes the full history. The chart follows the Mac's time zone.

## Build in the simulator

Use Xcode 27 or later for the iPhone app, widgets and paired Watch app. They still run on iOS 26 and watchOS 26. CI uses GitHub’s [Xcode 27 runner](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md) and builds all three targets without signing.

```sh
python3 scripts/check-ios-sdk.py
xcodebuild -project iOS/QuotaPhone.xcodeproj -scheme QuotaPhone \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

To run the app, sign it ad hoc so the simulator receives the CloudKit and App Group entitlements. Without them CloudKit raises an exception when the app creates its container.

```sh
xcodebuild -project iOS/QuotaPhone.xcodeproj -scheme QuotaPhone \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath build/ios CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- build
xcrun simctl install booted build/ios/Build/Products/Debug-iphonesimulator/QuotaPhone.app
xcrun simctl launch booted com.yuhanwang.quota.ios --demo-data --tab usage
```

Only Debug builds on simulators accept `--demo-data`. Use `--preview-splash` to add local Qwen or `--preview-brands` to show nine model families, including DeepSeek and both local and hosted Qwen. Use `--preview-services --tab quota` with `--demo-data` on iPhone for separate service cards, currencies and credits. See [Quota by service](../docs/quota-services.md). Add `--preview-family deepseek --tab usage` to open the DeepSeek breakdown on iPhone. Omitting the family ID opens Qwen. The preview stays in memory and never reaches the cache, CloudKit, widgets, Live Activities or a paired watch. `--tab` accepts `quota`, `usage` or `settings` on iPhone. Watch previews accept `quota`, `usage` or `models`. Launch without the preview flag to check the signed-out state on a simulator with no iCloud account. See [ADR 0028](../docs/adr/0028-iphone-provider-art-and-previews.md).

Use `--demo-data --preview-brands --tab usage --preview-range today` on iPhone to match the Watch period. Other ranges are `7d`, `30d` and `all`. For the watch family screen, launch the simulator build with `--demo-data --preview-brands --tab models --preview-family`. To capture a particular view on either simulator, add `-familyUsageMode ranking`, `-familyUsageMode share` or `-familyUsageMode cards`. Omit the override when testing persistence.

In Xcode, open `iOS/QuotaPhone.xcodeproj` and run the `QuotaPhone` scheme. The project uses automatic signing with team `H757XFW8A9`. Use the `QuotaWidgets` scheme to debug the widget extension.

## Developer portal prerequisites

- iCloud container `iCloud.com.yuhanwang.quota`, shared with the Mac app `com.yuhanwang.quota`.
- App ID `com.yuhanwang.quota.ios` with iCloud (CloudKit, container above), Push Notifications and App Groups.
- App ID `com.yuhanwang.quota.ios.widgets` with App Groups.
- App Group `group.com.yuhanwang.quota` assigned to both App IDs.
- Push Notifications enabled on the app ID. CloudKit sends the silent pushes, so no APNs key or certificate is needed.
- The `MacSnapshot` record type deployed from the Development to the Production CloudKit environment. TestFlight and App Store builds read Production.
- Watch App ID `com.yuhanwang.quota.ios.watchkitapp` with no App Group or CloudKit entitlement.
- An Apple Distribution certificate and an App Store provisioning profile for each of the three App IDs.
- An App Store Connect app record for `com.yuhanwang.quota.ios` with Simplified Chinese as the primary language. Exclude China mainland from availability.

The app entitlements set `aps-environment` to `production` to match the App Store profiles. `ITSAppUsesNonExemptEncryption` is `NO`, so uploads skip the export compliance question.

## Release workflow

Run **Release iOS** from `main` in GitHub Actions using the `testflight` environment. The job verifies the branch tip before signing and again before upload. Merging a change does not upload a build. Keep **Restrict this build to internal TestFlight testing** selected for team builds. Apple will not accept these builds for external testing or App Store distribution. For a named external group, clear the restriction before building. Once processing finishes, select the group and build in App Store Connect. Complete Beta App Review if prompted. Verify the intended groups, tester list and public link setting separately. The workflow does not submit to the App Store.

`.github/workflows/release-ios.yml` runs on manual dispatch. It signs manually because the App Store Connect API key has the Developer role, which cannot create certificates or profiles. The project itself stays on automatic signing for local development.

1. It checks for iOS and watchOS SDKs version 27 or later before installing any signing material. It imports the distribution certificate into a temporary keychain and installs all three provisioning profiles. It reads each profile's name from the decoded profile and checks its bundle ID.
2. It archives the `QuotaPhone` scheme with `CODE_SIGN_STYLE=Manual`. `PROVISIONING_PROFILE_SPECIFIER=$(QUOTA_PROFILE_$(TARGET_NAME))` gives each target its own profile and gives the `QuotaShared` package target none.
3. It sets the build number to `github.run_number` and reads the marketing version from the repository's `VERSION` file.
4. It exports an IPA with `iOS/Config/ExportOptions.plist` after it fills in the profile names. The export step puts Apple’s system tools first in `PATH` so Xcode uses the same version of `rsync` for both sides of its local copy. A Homebrew build can reject Apple’s `--extended-attributes` flag and stop the export with `Copy failed`.
5. It checks the marketing version, build number, SDK and minimum OS in each signed bundle. The iPhone app and widgets must use the iOS 27 SDK or later. The Watch app must use the watchOS 27 SDK or later. All three must keep the 26.0 deployment target. To check a local export, run `python3 scripts/check-ios-sdk.py --ipa path/to/QuotaPhone.ipa`.
6. It uploads the verified IPA to App Store Connect with `xcrun altool --upload-app`. The build appears in TestFlight once processing finishes.

| Secret | Contents |
| --- | --- |
| `IOS_DISTRIBUTION_P12_BASE64` | Base64 of the Apple Distribution certificate and private key exported as .p12 |
| `IOS_DISTRIBUTION_P12_PASSWORD` | Password of that .p12 |
| `IOS_APP_PROFILE_BASE64` | Base64 of the App Store profile for `com.yuhanwang.quota.ios` |
| `IOS_WATCH_PROFILE_BASE64` | App Store profile for the paired watch target, encoded as Base64 |
| `IOS_WIDGET_PROFILE_BASE64` | Base64 of the App Store profile for `com.yuhanwang.quota.ios.widgets` |
| `NOTARY_API_KEY_P8_BASE64` | Existing secret. Base64 of the App Store Connect API key (.p8) |
| `NOTARY_API_KEY_ID` | Existing secret. Key ID of that API key |
| `NOTARY_API_ISSUER_ID` | Existing secret. Issuer ID of that API key |

Use [environment-scoped secrets](../docs/releasing.md#signing-secrets) when provisioning these values. For a file, pipe the encoded value directly into `gh secret set NAME --env testflight`.

## Privacy

The iPhone and widget privacy manifests declare UserDefaults access with reason `1C8F.1` for the App Group defaults. The phone and watch also declare `CA92.1` for the local family view preference. All three targets declare no tracking and no collected data. The [companion data inventory](../docs/companion-data.md) lists the fields the phone forwards to the paired watch. [ADR 0024](../docs/adr/0024-apple-watch-summary.md) explains the transport.
