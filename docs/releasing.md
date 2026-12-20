# Releasing Quota

Quota ships as a Developer ID signed and notarized arm64 disk image (DMG) built on macOS 26. The DMG contains Quota.app and a symlink to /Applications, and both the app and the DMG are notarized and stapled. `scripts/release.sh` lays out the DMG window with dmgbuild 2.0.0 run through `uvx`, using `scripts/dmg-settings.py` and the background images in `Assets/dmg/`.

## Automated CI releases

Releases run automatically in GitHub Actions (`.github/workflows/release.yml`) on `macos-26` for every push to `main`, or when triggered manually via `workflow_dispatch`. The workflow publishes only when the tag for the current `VERSION` does not exist yet, so a push that leaves `VERSION` unchanged stops after the tag check, and a release that failed is retried by the next push. A run whose commit is no longer the tip of `main` when it is ready to tag stops without publishing and leaves the release to the run for the newer commit, because the workflow token cannot tag a commit whose workflow files differ from `main`.

1. Run the local pre-commit checks in [AGENTS.md](../AGENTS.md).
2. Update `VERSION` and add the matching `## [<version>]` section in [CHANGELOG.md](../CHANGELOG.md) in the same commit on `main`.
3. Push to `main`. The workflow verifies that `v<version>` does not already exist on the remote, runs `swift test --build-system swiftbuild --no-parallel` and `./scripts/audit-readonly.sh`, installs `uv`, creates an ephemeral keychain, runs `scripts/release.sh`, extracts the changelog section, creates tag `v<version>`, and publishes `Quota-<version>.dmg` and `Quota-<version>.dmg.sha256` on GitHub Releases.
4. Existing official installs detect the published release automatically and update themselves.

### Required repository secrets

| Secret | Purpose |
| --- | --- |
| `DEVELOPER_ID_P12_BASE64` | Base64-encoded `.p12` bundle containing the Developer ID Application certificate and private key |
| `DEVELOPER_ID_P12_PASSWORD` | Password used to import the `.p12` bundle into the temporary keychain |
| `NOTARY_API_KEY_P8_BASE64` | Base64-encoded App Store Connect API `.p8` private key for `notarytool` |
| `NOTARY_API_KEY_ID` | App Store Connect API key ID |
| `NOTARY_API_ISSUER_ID` | App Store Connect API issuer UUID |
| `MAC_PROVISIONING_PROFILE_BASE64` | Optional. Base64-encoded Developer ID provisioning profile for `com.yuhanwang.quota` with the iCloud container `iCloud.com.yuhanwang.quota`. Without it the release is signed as before and cannot sync to iPhone |

## iOS TestFlight releases

`.github/workflows/release-ios.yml` archives `QuotaPhone` manually via `workflow_dispatch` and uploads the package to TestFlight. The iPhone app, widgets and Apple Watch app read their version from `VERSION` and take their build number from the workflow run number, so updating `VERSION` for a new Mac release keeps the iOS version aligned. See [iOS/README.md](../iOS/README.md) for signing secrets and portal setup.

The iOS simulator and TestFlight jobs use GitHub’s [`xcode-27` image](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md). The release job checks the selected SDKs before signing and verifies the exported IPA before upload. Keep the iPhone, widget and Watch deployment targets at 26.0 when updating the build toolchain.

## iCloud sync signing

iPhone sync needs the CloudKit entitlements in `Assets/QuotaCloudKit.entitlements`. macOS launches a Developer ID app with these entitlements only when a matching provisioning profile is embedded, so they are applied only when a profile is supplied. See [ADR 0022](adr/0022-iphone-companion-cloudkit.md).

1. In the Apple Developer portal, enable iCloud with CloudKit for the App ID `com.yuhanwang.quota`, assign the container `iCloud.com.yuhanwang.quota`, and create a Developer ID provisioning profile for that App ID.
2. In the CloudKit console, deploy the development schema to Production. It holds the record type `MacSnapshot` with the encrypted field `payload` and the fields `generatedAt` and `schemaVersion`.
3. For CI, store the profile as the `MAC_PROVISIONING_PROFILE_BASE64` secret (`base64 -i Quota.provisionprofile | pbcopy`). For a local release, set `QUOTA_PROVISIONING_PROFILE=/path/to/Quota.provisionprofile`.

With a profile, `scripts/build-app.sh` copies it to `Quota.app/Contents/embedded.provisionprofile` and signs with `--entitlements Assets/QuotaCloudKit.entitlements`. It needs `--sign` with a Developer ID identity and stops before building when the profile is combined with the default ad-hoc identity. `scripts/release.sh` always passes its identity. `scripts/release.sh` first checks that the profile grants `H757XFW8A9.com.yuhanwang.quota` and the container, then checks that the staged app embeds the profile and carries the entitlements. Without a profile, both scripts sign exactly as before, and `scripts/release.sh` checks that the staged app carries no CloudKit signing material. Hardened runtime, timestamps and notarization are the same in both modes.

## Manual fallback (`scripts/release.sh`)

Maintainers can still build and publish a release locally when needed.

### Prerequisites

- An Apple silicon Mac running macOS 26 with the Swift 6.2 toolchain.
- A `Developer ID Application` certificate installed in your keychain.
- An App Store Connect API key (`.p8`) for notarization.
- [uv](https://docs.astral.sh/uv/), which provides the `uvx` command that runs the pinned dmgbuild.
- The GitHub CLI (`gh`) authenticated with release permissions.

### One-time setup

Store your App Store Connect API credentials in the keychain using `notarytool`:

```sh
xcrun notarytool store-credentials <profile> --key <path to AuthKey_KEYID.p8> --key-id <KEYID> --issuer <ISSUER_UUID>
```

Keep the chosen `<profile>` name for future manual releases.

### Local release steps

1. Run the five pre-commit checks described in [AGENTS.md](../AGENTS.md) and confirm every check passes.
2. Update `VERSION` and [CHANGELOG.md](../CHANGELOG.md), then commit the changes on `main`. `scripts/release.sh` refuses to run when the working tree has uncommitted changes.
3. Build, sign, notarize, staple and package the DMG using either the keychain profile or API key variables:

```sh
QUOTA_NOTARY_PROFILE=<profile> ./scripts/release.sh
```

Or with API key variables directly:

```sh
QUOTA_NOTARY_KEY_PATH=/path/to/AuthKey.p8 QUOTA_NOTARY_KEY_ID=<KEYID> QUOTA_NOTARY_ISSUER=<ISSUER_UUID> ./scripts/release.sh
```

Add `QUOTA_PROVISIONING_PROFILE=/path/to/Quota.provisionprofile` to either command to produce a build that syncs to iPhone.

By default `scripts/release.sh` picks the first `Developer ID Application` identity returned by `security find-identity -v -p codesigning`. Set `QUOTA_SIGN_IDENTITY` to select a specific identity. If no notary credentials are set, the script creates a signed-only DMG without notarization. It strips debug symbols from the release executable, mounts the DMG read-only to verify the DMG and the app inside it, and writes `dist/Quota-<version>.dmg` and `dist/Quota-<version>.dmg.sha256`.

4. Create and push the release tag:

```sh
git tag v<version>
git push origin v<version>
```

5. Publish the GitHub release with the DMG, checksum file and notes extracted from [CHANGELOG.md](../CHANGELOG.md):

```sh
gh release create v<version> dist/Quota-<version>.dmg dist/Quota-<version>.dmg.sha256 --title "Quota <version>" --notes-file <a file containing that version's CHANGELOG section>
```
