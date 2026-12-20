# Security

Quota collects data from local command-line tools and databases with read-only access. The optional Qwen switch is the sole exception for service control. It parses only quota and usage metadata and does not read credential files. Two components use the network. The built-in updater makes HTTPS GET requests to GitHub Releases with no cookies, no URL cache, and no user data. When automatic update checks are turned off, no update requests run unless the user triggers a check manually. The iPhone companion publisher writes an allow-listed summary to the user's own CloudKit private database, described below. When the user explicitly runs a deep refresh, the local ocx tool may query upstream for quota. Preferences and the summary cache are stored on the local machine.

## Local service controls

Quota recognizes only the supported Qwen4 35B installation. It validates ownership, file modes, pinned code, launch settings and model files before invoking fixed status, start or stop arguments. Only an explicit switch action can change the service or its launch-at-login setting. Splash usage is read from completed requests in the local log. The cache keeps numeric aggregates and file metadata. The Mac opens no inbound port for remote control.

## Data that leaves the Mac

Official releases signed with the iCloud entitlement sync to the Quota iPhone app by default. Each Mac saves one summary record to the private database of the iCloud container `iCloud.com.yuhanwang.quota`, in the user's own iCloud account. The summary is stored in a CloudKit encrypted field, encrypted on the Mac with key material from the user's iCloud Keychain. The record also carries its generation time and schema version as plain fields. Quota runs no server and the developer cannot read the private database.

- The summary contains masked account names, account pool labels and slot tags, plan titles and levels, star flags, account status, quota window labels with remaining fractions, reset times and alert levels, per-family ring fractions, the overall alert level, request and token counts, cache hit rates, API-equivalent cost estimates, daily token totals split by model family, model display names, the Mac's time zone identifier and refresh times.
- Emails, API keys, masked key fragments, local paths, raw account ids, account id prefixes, local agy account folder names, ocx labels, conversation content, caches, preferences, diagnostics and the `--dump-snapshot` output never leave the Mac. Sources turned off in settings are left out. Where the Mac names an account after part of its id or its local folder, the summary uses the plan or provider name with a short code derived from a hash of the account id.
- Every string in the summary is checked against `CompanionSnapshotCodec` rules before upload. Text that looks like an email, a key, a masked key or a path is masked or dropped.
- On supported Macs the summary also includes service state, local usage and the latest acknowledgement. With remote control enabled, iPhone can send a desired state from the phone or paired watch in a separate private CloudKit zone. Only the timestamp and schema version are clear fields. The encrypted request contains an ID, revision, timestamp and Boolean. The Mac rejects expired requests and stale revisions. Disabling remote control keeps the summary available.
- Turning off Automatic Sync under Sync to iPhone in Settings stops publishing and command polling. Delete iCloud Data turns sync off and deletes both records for this Mac. Local ad-hoc builds never sync.

[ADR 0022](docs/adr/0022-iphone-companion-cloudkit.md) and [ADR 0029](docs/adr/0029-local-splash.md) record the design.

## Reporting privately

Do not disclose vulnerability details in a public issue or PR. Do not attach credentials, raw databases, real conversations or usage snapshots either.

- If the repository has private vulnerability reporting enabled, submit a report under **Security → Report a vulnerability**. State the affected version or commit, the scope of the impact, and the result of reproducing the issue with synthetic data.
- If you cannot see the report button, contact the maintainer privately first to confirm how to submit.

For the steps, see [GitHub's documentation on private vulnerability reporting](https://docs.github.com/en/code-security/how-tos/report-and-fix-vulnerabilities/report-privately).
