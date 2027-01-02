# Security

Security fixes target the current release and the latest active TestFlight build. Include the platform and build number in your report so the maintainer can check the affected code.

Quota has read-only access to local command-line tools and databases. It parses only quota and usage metadata and does not read credential files. Three components use the network. The built-in updater makes HTTPS GET requests to GitHub Releases with no cookies, no URL cache, and no user data. When automatic update checks are turned off, no update requests run unless the user triggers a check manually. The [currency converter](docs/adr/0046-usd-reference-rates.md) can fetch one public ECB daily rate table with a fixed HTTPS GET. It refuses redirects and sends no cookies, credentials, query parameters or local records. The ECB sees the connection IP address and request time. The iPhone companion publisher writes an allow-listed summary to the user's own CloudKit private database, described below. When the user explicitly runs a deep refresh, the local ocx tool may query upstream for quota. Preferences and the summary cache are stored on the local machine.

For Splash, Quota checks local file metadata and a bounded model profile, then reads the completion log under the current user's Qwen directory. It skips linked files, never connects to the model endpoint and never executes model code. Only numeric usage and a model label appear in the normal summary. Deleting iCloud data also removes any old control record created by version 1.5.0.

## Data that leaves the Mac

Official releases signed with the iCloud entitlement sync to the Quota iPhone app by default. Each Mac saves one record to the private database of the iCloud container `iCloud.com.yuhanwang.quota`, in the user's own iCloud account. The summary is stored in a CloudKit encrypted field, encrypted on the Mac with key material from the user's iCloud Keychain. The record also carries its generation time and schema version as plain fields. Quota runs no server and the developer cannot read the private database.

- The [companion data inventory](docs/companion-data.md) lists the fields for each destination. The snapshot includes masked account and plan information, service IDs, window labels and levels, amounts with currency, remaining credits, expiry and reference flags, quota readings, model names, family counts, API-equivalent estimates, usage, timestamps and the Mac time zone.
- Emails, API keys, masked key fragments, local paths, raw account ids, account id prefixes, local agy account folder names, ocx labels, conversation content, caches, preferences, diagnostics and the `--dump-snapshot` output never leave the Mac. Sources turned off in settings are left out. Where the Mac names an account after part of its id or its local folder, the summary uses the plan or provider name with a short code derived from a hash of the account id.
- Every string in the summary is checked against `CompanionSnapshotCodec` rules before upload. Text that looks like an email, a key, a masked key or a path is masked or dropped.
- Turning off Automatic Sync under Sync to iPhone in Settings stops publishing. Delete iCloud Data turns sync off and deletes this Mac's record. Local ad-hoc builds never sync.

[ADR 0022](docs/adr/0022-iphone-companion-cloudkit.md) records the design.

## Reporting privately

Do not disclose vulnerability details in a public issue or PR. Do not attach credentials, raw databases, real conversations or usage snapshots either.

- [Submit a private report](https://github.com/yuhanwang14/Quota/security/advisories/new). Include the affected version, the impact and a reproduction using synthetic data.
- If you cannot see the report button, contact the maintainer privately first to confirm how to submit.

For the steps, see [GitHub's documentation on private vulnerability reporting](https://docs.github.com/en/code-security/how-tos/report-and-fix-vulnerabilities/report-privately).
