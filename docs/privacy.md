# Privacy policy

Effective 20 December 2026. This policy covers Quota for Mac, iPhone and Apple Watch, including widgets.

## Summary

Quota has no server and no analytics. The developer receives none of your data.

## Quota for Mac

- Quota reads usage and quota information from tools installed on your Mac, such as opencodex, Antigravity, Codex, Claude Code and Grok Build. It opens their files and databases read-only and keeps its own cache on your Mac.
- Email addresses, API keys and local paths are masked or left out before anything is shown or cached.
- The built-in updater sends read-only HTTPS requests to GitHub Releases for `yuhanwang14/Quota` to check for new versions. These requests carry no cookies and no usage data. You can turn automatic checks off in settings.
- When iPhone sync is on, Quota writes one summary record to the CloudKit private database of the Apple Account signed in on the Mac. The summary is listed in [ADR 0022](adr/0022-iphone-companion-cloudkit.md) and contains masked account names, plan names, quota percentages and reset times, and token counts and API-equivalent cost estimates by day and by model. CloudKit encrypts the summary on the Mac with keys from your iCloud Keychain before upload. Turn sync off or delete the record under Settings → Sync to iPhone.

## Optional local Qwen service

On Macs with a supported installation, Quota reads the service state and counts completed requests in the native Splash log. It caches numeric usage and file metadata. Prompts, responses, tools and model paths stay out of the summary. With sync on, your summary also includes the model state, local usage, control permission, revision and last acknowledgement. Your paired watch gets today's local figures and the switch state through your phone.

When you use the switch on iPhone or Apple Watch, the iPhone writes a request to a separate zone in your private iCloud database. The encrypted request contains a random ID, revision, time and desired state. The time and schema version also appear outside the encrypted field. Requests expire after one minute. The last one can remain until replaced or deleted. In Settings → Sync to iPhone on the Mac, you can disable remote control while keeping usage sync, or delete both records for that Mac. See [ADR 0029](adr/0029-local-splash.md).

## Quota iPhone app and widgets

- The app reads the summary from your own CloudKit private database and stores a copy in the app's shared container on the iPhone so the widgets can show it.
- The app collects no data, contains no third-party code, and uses no tracking or advertising identifiers.
- Deleting the app removes the local copy. The record in iCloud stays until you delete it from the Mac or remove Quota's data in iCloud settings on any of your devices.

## Apple Watch

The iPhone sends its paired watch a summary through WatchConnectivity. It includes quota readings, daily usage, estimated cost, the top five model names and counts, combined totals for other models, update times, the Mac time zone and language. It excludes account labels and historical records. The watch may display its last reading until the next update or removal arrives from the phone.

## Apple services

iCloud and CloudKit are operated by Apple under the [Apple Privacy Policy](https://www.apple.com/legal/privacy/). The developer cannot read your private database.

## Children

Quota is a developer tool and is not directed at children.

## Changes and contact

Changes to this policy are published in this file with a new effective date. Questions go to [GitHub Issues](https://github.com/yuhanwang14/Quota/issues).
