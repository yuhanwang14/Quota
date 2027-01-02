# Privacy policy

Effective 20 December 2026. Updated 2 January 2027. This policy covers Quota for Mac, iPhone and Apple Watch, including widgets.

## Summary

Quota has no server and no analytics. The developer receives none of your data.

## Quota for Mac

- Quota opens local usage files and databases read-only. The [source list](data-sources.md) gives the paths and fields for each tool. Quota stores its own cache on your Mac.
- Claude Code, Claude Desktop, Pi and VS Code can store usage in files that also contain conversations. Quota decodes only metering and routing metadata. It keeps temporary identifiers in memory to find duplicates. It does not retain prompts, responses, code or tool arguments. OpenCode and CC Switch queries project metering fields only. You can turn off any source in Settings.
- When Claude Code is enabled, Quota also uses timestamps from local Claude Code history and the optional claude-mem database to count active days. It keeps the dates in memory on the Mac. It does not decode prompt text from these sources or sync these dates.
- Email addresses, API keys and local paths are masked or left out before anything is shown or cached.
- If a model needs a non-USD list price to estimate a missing cost, Quota may download the [European Central Bank's daily reference rates](https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html). It requests the same public table for every currency. The bank can see the connection IP address and request time. Quota sends no cookies, credentials, currency selection, model names, token counts or account data. It stores only public rates, the reference date and the time checked in its local rate cache. The phone and Watch receive dollar estimates through the existing summary.
- The built-in updater sends read-only HTTPS requests to GitHub Releases for `yuhanwang14/Quota` to check for new versions. These requests carry no cookies and no usage data. You can turn automatic checks off in settings.
- When iPhone sync is on, Quota writes one summary record to the CloudKit private database of the Apple Account signed in on the Mac. The summary is listed in [the companion data inventory](companion-data.md) and contains masked account names, plan names, quota percentages and reset times, and token counts and API-equivalent cost estimates by day and by model. When available, it includes the service identifier, remaining account balance with its currency, credits, expiry dates and [token totals by model family](adr/0031-model-family-usage.md). The apps use bundled logos. See [Quota by service](quota-services.md) for the data types. CloudKit encrypts the summary on the Mac with keys from your iCloud Keychain before upload. Turn sync off or delete the record under Settings → Sync to iPhone.

## Local Qwen usage

On a Mac with a supported Splash installation, Quota checks model configuration and file metadata, reads completion counts and caches numeric aggregates and file offsets locally. With sync enabled, Qwen appears in the standard model and usage summaries. These exclude prompts, replies, tool content and file paths. Quota does not control the service. Deleting this Mac's iCloud data also removes any control record left by version 1.5.0.

## Quota iPhone app and widgets

- The app reads the summary from your own CloudKit private database and stores a copy in the app's shared container on the iPhone so the widgets can show it.
- The app collects no data, contains no third-party code, and uses no tracking or advertising identifiers.
- Deleting the app removes the local copy. The record in iCloud stays until you delete it from the Mac or remove Quota's data in iCloud settings on any of your devices.

## Apple Watch

The iPhone sends its paired watch a summary through WatchConnectivity. It includes quota readings, daily usage, estimated cost, the top five model names and counts, combined totals for other models, token counts by family, update times, the Mac time zone and language. It excludes account labels and historical records. The watch may display its last reading until the next update or removal arrives from the phone.

## Apple services

iCloud and CloudKit are operated by Apple under the [Apple Privacy Policy](https://www.apple.com/legal/privacy/). The developer cannot read your private database.

## Children

Quota is a developer tool and is not directed at children.

## Changes and contact

Changes to this policy are published in this file with a new effective date. Questions go to [GitHub Issues](https://github.com/yuhanwang14/Quota/issues).
