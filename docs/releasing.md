# Releasing Quota

The Mac release is an arm64 DMG for macOS 26. It contains Quota.app and a shortcut to Applications. The app and the disk image are signed, notarized and stapled. The [layout](adr/0017-release-dmg-layout.md) uses dmgbuild, the settings in `scripts/dmg-settings.py` and the artwork in `Assets/dmg/`.

## Automated CI releases

1. Run the [contributor checks](../CONTRIBUTING.md). Set `VERSION` and the Xcode project marketing versions to the same value. Add a matching version section and release link to [CHANGELOG.md](../CHANGELOG.md). Review both [README files and their screenshots](readme-maintenance.md) and run `python3 scripts/check-readmes.py`.
2. Open a pull request against `main`. Resolve conversations and wait for both required checks, `verify` and `ios`, on a branch up to date with `main`. Merge the pull request.
3. Follow **Release** in Actions. The read-only check job verifies the release state and runs the test suite. The `macos-release` job rechecks the commit, prepares a temporary Python environment with hash-verified DMG tools, signs in a temporary keychain and runs `scripts/release.sh`. It checks release state again before publishing the version tag, the DMG and its SHA-256 file.
4. Verify the published assets on a Mac. Confirm the version tag points to the merged commit, the release is public and the intended release is marked latest. Existing official installations with automatic checks enabled will pick it up.

```sh
version="$(cat VERSION)"
mkdir -p "build/check-$version"
gh release download "v$version" -D "build/check-$version"
(
  cd "build/check-$version"
  shasum -a 256 -c "Quota-$version.dmg.sha256"
  hdiutil verify "Quota-$version.dmg"
  codesign --verify --strict "Quota-$version.dmg"
  xcrun stapler validate "Quota-$version.dmg"
)
```

A complete release is left untouched. If the branch advances before a new release is tagged, its newer run takes over. Retry a failed job from the original run for a partial upload. A pre-existing tag or draft must point to the selected commit. Stop on a mismatch and investigate before retrying. Do not move published tags or overwrite an existing release.

### Repository settings

Keep `main` protected for administrators as well as contributors. Require pull requests, current GitHub Actions checks `verify` and `ios`, and resolved conversations. Prevent deletion and force pushes. The single-maintainer policy currently allows a merge without a second approver. Permit only the `main` branch in both deployment environments, with no tag rules. See [ADR 0037](adr/0037-verified-releases.md).

### Signing secrets

Use the following names for `macos-release` and the [mobile list](../iOS/README.md#release-workflow) for `testflight`. Both jobs currently use the same three App Store Connect key names. Store them separately for each environment when migrating.

Environment branch restrictions apply to jobs that name the environment. [Repository secrets](https://docs.github.com/en/actions/reference/security/secrets) remain available at repository scope until they are removed there. For a migration, provision originals from approved storage with `gh secret set NAME --env ENVIRONMENT` or use fresh signing material. Confirm the names with `gh secret list --env ENVIRONMENT` and verify a signed release for each platform. Remove the corresponding repository copies only once every consumer is covered. Never print decoded credentials or add them to a commit.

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

The iOS simulator and TestFlight jobs use GitHub’s [`xcode-27` image](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md). The job verifies the current main commit before signing and before upload. It checks the selected SDKs and the SDK, deployment target, version and build number of each exported bundle. Select external groups separately in App Store Connect. Uploading an eligible build does not select testers. Keep the iPhone, widget and Watch deployment targets at 26.0 when updating the build toolchain.

## iCloud sync signing

iPhone sync needs the CloudKit entitlements in `Assets/QuotaCloudKit.entitlements`. macOS launches a Developer ID app with these entitlements only when a matching provisioning profile is embedded, so they are applied only when a profile is supplied. See [ADR 0022](adr/0022-iphone-companion-cloudkit.md).

1. In the Apple Developer portal, enable iCloud with CloudKit for the App ID `com.yuhanwang.quota`, assign the container `iCloud.com.yuhanwang.quota`, and create a Developer ID provisioning profile for that App ID.
2. In the CloudKit console, deploy the development schema to Production. It holds the record type `MacSnapshot` with the encrypted field `payload` and the fields `generatedAt` and `schemaVersion`.
3. For CI, store the profile as the `MAC_PROVISIONING_PROFILE_BASE64` secret (`base64 -i Quota.provisionprofile | gh secret set MAC_PROVISIONING_PROFILE_BASE64 --env macos-release`). For a local release, set `QUOTA_PROVISIONING_PROFILE=/path/to/Quota.provisionprofile`.

With a profile, `scripts/build-app.sh` copies it to `Quota.app/Contents/embedded.provisionprofile` and signs with `--entitlements Assets/QuotaCloudKit.entitlements`. It needs `--sign` with a Developer ID identity and stops before building when the profile is combined with the default ad-hoc identity. `scripts/release.sh` always passes its identity. `scripts/release.sh` first checks that the profile grants `H757XFW8A9.com.yuhanwang.quota` and the container, then checks that the staged app embeds the profile and carries the entitlements. Without a profile, both scripts sign exactly as before, and `scripts/release.sh` checks that the staged app carries no CloudKit signing material. Hardened runtime, timestamps and notarization are the same in both modes.

## Manual fallback (`scripts/release.sh`)

Maintainers can still build and publish a release locally when needed.

### Prerequisites

- An Apple silicon Mac running macOS 26 with the Swift 6.2 toolchain.
- A `Developer ID Application` certificate installed in your keychain.
- An App Store Connect API key (`.p8`) for notarization.
- Python 3 with venv and pip. The packaging script installs the exact wheels in `scripts/dmgbuild-requirements.txt` into a temporary environment. Review versions and hashes together when updating this file.
- The GitHub CLI (`gh`) authenticated with release permissions.

### One-time setup

Set `QUOTA_NOTARY_KEY_PATH`, `QUOTA_NOTARY_KEY_ID` and `QUOTA_NOTARY_ISSUER` in your shell. Save the credentials in your keychain with `notarytool`.

```sh
xcrun notarytool store-credentials QuotaLocal --key "$QUOTA_NOTARY_KEY_PATH" --key-id "$QUOTA_NOTARY_KEY_ID" --issuer "$QUOTA_NOTARY_ISSUER"
```

This example uses the profile name `QuotaLocal`.

### Local release steps

1. Confirm that the automated run is stopped. Run the checks in [AGENTS.md](../AGENTS.md).
2. Check out the merged commit that contains the approved release version and changelog. `scripts/release.sh` refuses to run when the working tree has uncommitted changes.
3. Build, sign, notarize, staple and package the DMG using the keychain profile.

```sh
QUOTA_NOTARY_PROFILE=QuotaLocal ./scripts/release.sh
```

Alternatively, export the three API key variables above and run `./scripts/release.sh` directly.

Add `QUOTA_PROVISIONING_PROFILE=/path/to/Quota.provisionprofile` to either command to produce a build that syncs to iPhone.

By default `scripts/release.sh` picks the first `Developer ID Application` identity returned by `security find-identity -v -p codesigning`. Set `QUOTA_SIGN_IDENTITY` to select a specific identity. Without notary credentials the script creates a signed-only DMG. Never publish that build. It strips debug symbols from the release executable, mounts the DMG read-only to verify the DMG and the app inside it, and writes `dist/Quota-<version>.dmg` and `dist/Quota-<version>.dmg.sha256`.

4. Recheck the remote release state, validate the signature, checksum and stapled ticket, then create the tag only if it is still missing.

```sh
version="$(cat VERSION)"
git tag "v$version" && git push origin "refs/tags/v$version"
```

5. Publish both verified assets and the notes from [CHANGELOG.md](../CHANGELOG.md) for the same version. Save just that section in `build/release-notes.md` before running this command.

```sh
gh release create "v$version" --verify-tag "dist/Quota-$version.dmg" "dist/Quota-$version.dmg.sha256" --title "Quota $version" --notes-file build/release-notes.md
```
