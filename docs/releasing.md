# Releasing Quota

Quota ships as a Developer ID signed and notarized arm64 disk image (DMG) built on macOS 26. The DMG contains Quota.app and a symlink to /Applications, and both the app and the DMG are notarized and stapled. `scripts/release.sh` lays out the DMG window with dmgbuild 2.0.0 run through `uvx`, using `scripts/dmg-settings.py` and the background images in `Assets/dmg/`.

## Prerequisites

- An Apple silicon Mac running macOS 26 with the Swift 6.2 toolchain.
- A `Developer ID Application` certificate installed in your keychain.
- An App Store Connect API key (`.p8`) for notarization.
- [uv](https://docs.astral.sh/uv/), which provides the `uvx` command that runs the pinned dmgbuild.
- The GitHub CLI (`gh`) authenticated with release permissions.

## One-time setup

Store your App Store Connect API credentials in the keychain using `notarytool`:

```sh
xcrun notarytool store-credentials <profile> --key <path to AuthKey_KEYID.p8> --key-id <KEYID> --issuer <ISSUER_UUID>
```

Keep the chosen `<profile>` name for future releases.

## Release steps

1. Run the four pre-commit checks described in [AGENTS.md](../AGENTS.md) and confirm every check passes.
2. Update `VERSION` and [CHANGELOG.md](../CHANGELOG.md), then commit the changes on `main`. `scripts/release.sh` refuses to run when the working tree has uncommitted changes.
3. Build, sign, notarize, staple and package the DMG:

```sh
QUOTA_NOTARY_PROFILE=<profile> ./scripts/release.sh
```

By default `scripts/release.sh` picks the first `Developer ID Application` identity returned by `security find-identity -v -p codesigning`. Set `QUOTA_SIGN_IDENTITY` to select a specific identity. If `QUOTA_NOTARY_PROFILE` is omitted, the script creates a signed-only DMG without notarization. The script strips debug symbols from the release executable. It mounts the DMG read-only and verifies the DMG and the app inside it before copying the DMG to `dist/`. It writes `dist/Quota-<version>.dmg` and `dist/Quota-<version>.dmg.sha256`.

4. Create and push the release tag:

```sh
git tag v<version>
git push origin v<version>
```

5. Publish the GitHub release with the DMG, checksum file and notes extracted from [CHANGELOG.md](../CHANGELOG.md):

```sh
gh release create v<version> dist/Quota-<version>.dmg dist/Quota-<version>.dmg.sha256 --title "Quota <version>" --notes-file <a file containing that version's CHANGELOG section>
```
