# Contributing

You need macOS 26 or later, the Swift 6.2 toolchain and Python 3. The project has no third-party package dependencies. Building and testing use local tools and the fixtures in the repository. No AI account setup is needed.

## Build and test

Run the five pre-commit checks in order from the repository root. The build should produce zero warnings, and the tests and audits should all pass.

```sh
swift build --build-system swiftbuild
swift test --build-system swiftbuild --no-parallel
./scripts/audit-readonly.sh
python3 scripts/lint-comments.py
python3 scripts/lint-strings.py
```

## Changing code

- Do not write comments in code. Express intent through naming and structure. The only exceptions are the toolchain declaration of the Swift package and the shebang on the first line of scripts. Record design decisions in [docs/adr/](docs/adr/), following the existing format and numbering in sequence.
- Quota only reads local data sources. Subprocesses and their arguments follow an allow-list. SQLite is opened read-only, and databases are never copied. Quota parses only the metadata it needs, never reads credentials and never shows conversation content. Zero networking has two exceptions. The built-in updater makes read-only HTTPS GET requests to GitHub Releases, and the iPhone companion publisher in `Sources/Quota/Sync/CompanionCloudSync.swift` writes an allow-listed summary to the user's CloudKit private database. See [AGENTS.md](AGENTS.md) for the full rules.
- Tests use synthetic data only. Fixtures go in `Tests/QuotaCoreTests/SyntheticFixtures/`. Do not change existing synthetic fixtures. Create a new fixture when you need one. Before you commit, check fixtures, screenshots and diagnostics, and keep account identifiers, local paths and real usage out of them.

## Commits and pull requests

Create your branch from main. Write commit messages in English, as one line that summarises the change. Keep each PR focused on one problem. Explain why the change is needed, what changes for users and the results of the five checks. Link the related issue when there is one.
