# Contributing

You need macOS 26 or later, the Swift 6.2 toolchain and Python 3. The project has no third-party package dependencies. Building and testing use local tools and the fixtures in the repository. No AI account setup is needed.

## Build and test

From the repository root, run one build or test command at a time. Some tests inspect process-wide state. These checks run without access to signing keys or a personal account.

```sh
swift build --build-system swiftbuild -Xswiftc -warnings-as-errors
swift test --build-system swiftbuild --no-parallel
./scripts/audit-readonly.sh
python3 scripts/lint-comments.py
python3 scripts/lint-strings.py
python3 scripts/check-companion-fields.py
python3 scripts/check-readmes.py
python3 scripts/check-ios-sdk.py --self-test
python3 scripts/release-guard.py --self-test
./scripts/build-app.sh --debug
python3 scripts/install-app.py --self-test build/Quota.app
```

The packaged app stays in `build/Quota.app`. The installer self-test uses a temporary directory. Do not replace your official copy to run a test. A local ad-hoc build cannot publish to iCloud.

### iPhone, widgets and Watch

With Xcode 27 or later selected, build all three targets without signing. The minimum supported OS is still 26.

```sh
python3 scripts/check-ios-sdk.py
xcodebuild -project iOS/QuotaPhone.xcodeproj -scheme QuotaPhone \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES -quiet build
```

The [simulator guide](iOS/README.md#build-in-the-simulator) covers launching a signed preview with synthetic data. Use the following checks for the surfaces you changed. State any unavailable device or runtime in the pull request.

| Change | What to check |
| --- | --- |
| Quota or model totals | Compare the same synthetic inputs on Mac, phone and Watch. Include disabled sources, missing data and a zero reading. |
| Sync, widget or Live Activity | Review the [data inventory](docs/companion-data.md). Test a legacy snapshot, an account change, a stale reading and removal of cached data. Review any custom encoding separately. |
| UI or translation | Test English and Simplified Chinese, light and dark mode, a narrow window or small device, and increased text size. Use synthetic data in screenshots. |
| Signing or release workflow | Run the release guard and installer checks. Validate workflow YAML with `actionlint` if available. Use a dry run or fixtures. Never attach a provisioning profile, an archive or credentials. |

## Changing code

- Do not write comments in code. Express intent through naming and structure. The only exceptions are the toolchain declaration of the Swift package and the shebang on the first line of scripts. Record design decisions in [docs/adr/](docs/adr/), following the existing format and numbering in sequence.
- Quota reads local usage records without modifying them. Subprocesses and their arguments follow an allow-list. SQLite is opened read-only, and databases are never copied. Quota parses only the metadata it needs, never reads credentials and never shows conversation content. The updater makes HTTPS GET requests to GitHub Releases. The [reference rate reader](docs/adr/0046-usd-reference-rates.md) can fetch a public ECB table to convert non-USD list prices. The iPhone companion publisher in `Sources/Quota/Sync/CompanionCloudSync.swift` writes an allow-listed summary to the user's CloudKit private database. See [AGENTS.md](AGENTS.md) for the full rules.
- Tests use synthetic data only. Fixtures go in `Tests/QuotaCoreTests/SyntheticFixtures/`. Do not change existing synthetic fixtures. Create a new fixture when you need one. Before you commit, check fixtures, screenshots and diagnostics, and keep account identifiers, local paths and real usage out of them.

## Commits and pull requests

Create your branch from main. Write commit messages in English, as one line that summarises the change. Keep each PR focused on one problem. Explain the change for users, the reasons for it and how you verified it. Link the related issue and decision record when available. Update both READMEs for a user-visible change and both language catalogs for new UI text.

Keep the branch up to date with `main` and resolve review conversations. GitHub requires both `verify` and `ios`. Leave `VERSION` alone unless preparing a release. A new version merged to main can reach users through automatic updates. See [releasing](docs/releasing.md).

## Reporting a problem

Use the bug report template with synthetic steps. Describe the affected platform, build and install channel. Do not share local paths, account details, usage dumps or private records. Send a suspected vulnerability through the [private reporting process](SECURITY.md#reporting-privately).
