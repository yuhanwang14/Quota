# ADR-0020: In-app automatic updates

## Status

Accepted (2026-12-10)

## Context

Quota previously required downloading each new DMG manually from GitHub Releases and had zero network calls in the app (ADR-0001). Users want automatic update checks and installation without adding third-party frameworks such as Sparkle, which would violate the zero-dependency rule. At the same time, the app must preserve its strict read-only guarantees, send no user data, and accept only official Developer ID releases signed by team `H757XFW8A9`.

## Decision

1. Network isolation and feed parsing (`UpdateFeed`, `UpdateNetworkClient`)
   - `UpdateNetworkClient` is the only file in the codebase allowed to use `URLSession`, and all other network APIs remain forbidden everywhere.
   - Requests use an ephemeral `URLSession` with cookies and URL caching disabled, HTTPS GET only, a 30-second request timeout, and only `Accept: application/vnd.github+json` and `User-Agent: Quota/<current version>`. No user data or telemetry is sent.
   - The release feed is pinned to `https://api.github.com/repos/yuhanwang14/Quota/releases/latest`. Drafts and prereleases are ignored. Version tags accept an optional leading `v` and compare numerically per component (`1.10.0 > 1.9.0`).
   - Asset selection matches `Quota-<version>.dmg` and `Quota-<version>.dmg.sha256` exactly, rejecting any `browser_download_url` outside `https://github.com/yuhanwang14/Quota/releases/download/`.
   - HTTP redirects are checked by a session delegate and allowed only over HTTPS to `github.com`, `objects.githubusercontent.com`, and `release-assets.githubusercontent.com`.
2. Verification and installation (`UpdateInstaller`, `CommandRunner`)
   - The downloaded DMG is verified with `CryptoKit` SHA-256 against the `.sha256` file before mounting.
   - `CommandRunner` adds two fixed `WhitelistedInvocation` cases for `/usr/bin/hdiutil` (`hdiutilAttach` with `-nobrowse -readonly -noautoopen -mountpoint` and `hdiutilDetach` with optional `-force`). Free-form arguments remain disallowed.
   - `<mount>/Quota.app` is copied into a hidden staging directory next to the running bundle on the same volume. `FileManager.copyItem` is allowed only in `UpdateInstaller` for staging the app bundle and remains forbidden everywhere else so databases are never copied.
   - The staged app is verified with `SecStaticCodeCheckValidity` (`kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode`) against `anchor apple generic and identifier "com.yuhanwang.quota" and certificate leaf[subject.OU] = "H757XFW8A9"`, plus `CFBundleIdentifier` and `CFBundleShortVersionString` matching the release version and exceeding the running version.
   - `FileManager.replaceItemAt` swaps the running bundle atomically, temporary mounts and staging folders are cleaned up on every exit path, and `AppUpdateController` relaunches with `NSWorkspace.openApplication(createsNewApplicationInstance: true)` before terminating the old process.
3. Eligibility and schedule (`UpdateEligibility`, `UpdateSchedulePolicy`, `AppUpdateController`)
   - Installation is enabled only when the running bundle satisfies the same signing requirement, has a writable parent directory, and does not run from `/Volumes` or an App Translocation path. Local ad-hoc builds can check for updates (`Local Build`) but never download or install.
   - `UserPreferences` adds `automaticallyChecksForUpdates` and `automaticallyInstallsUpdates`, both defaulting to `true` and decoded leniently.
   - Automatic checks run 60 seconds after launch and then every 6 hours, enforcing a 30-minute floor across launches and manual checks. Failed checks retry after the 30-minute floor, and only successful checks start the 6-hour interval. When `automaticallyChecksForUpdates` is false, nothing happens over the network unless the user clicks `Check for Updates` or `Check for Updates…`.
   - When `automaticallyInstallsUpdates` is true on an eligible build, updates download and verify in the background and wait to install until both the panel and the detail window are not visible (re-checking every minute).
4. Automated releases (`release.yml`, `scripts/release.sh`)
   - `scripts/release.sh` accepts App Store Connect notary API key credentials (`QUOTA_NOTARY_KEY_PATH`, `QUOTA_NOTARY_KEY_ID`, `QUOTA_NOTARY_ISSUER`) alongside the existing keychain profile.
   - GitHub Actions runs tests and audits on pull requests and pushes (`ci.yml`) and automatically builds, signs, notarizes, staples, tags, and publishes releases when `VERSION` changes on `main` (`release.yml`).

## Consequences

- `UpdateNetworkClient.swift` is the sole exception to the zero-network policy, enforced statically by `scripts/audit-readonly.sh`.
- Local ad-hoc builds never self-replace, while official notarized builds update seamlessly in the background without third-party dependencies.
- Release automation in CI depends only on `actions/checkout`, Xcode/Swift on `macos-26`, `brew install uv` for pinned `dmgbuild`, and repository signing/notary secrets.

See [ADR 0034](0034-sync-and-update-cancellation.md) for cancellation and account invalidation.
