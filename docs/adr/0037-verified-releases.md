# ADR-0037 · Verify the release before signing and preserve installed apps

## Status

Accepted for 1.8.0. Updates [DMG packaging](0017-release-dmg-layout.md).

## Context

A merge can publish an automatic update to every Mac running Quota. TestFlight separately delivers an iPhone app, a widget extension and an Apple Watch app. Both pipelines use private signing material. A contributor should be able to test code without that material and without replacing an installed release that can sync to iCloud.

## Decision

Require pull requests on `main` with current `verify` and `ios` checks from GitHub Actions. Resolve review conversations before merging. Apply these protections to administrators and block force pushes and deletion. The single-maintainer repository requires no second approval. Revisit that choice when another maintainer can approve releases.

Run pull request checks with read-only repository permissions. Pin external actions by commit and leave no persisted checkout credentials. Limit release jobs to this repository and the `main` branch. Restrict the `macos-release` and `testflight` environments to that branch. Run Mac verification in a separate job with no signing secrets. Only the Mac publishing job needs write access to repository contents.

Check the selected commit before starting a new release and again before publishing. Recover an incomplete release only when its existing tag or draft matches the selected commit. Preserve completed releases. Prepare the pinned DMG packaging wheels with hash verification before importing CI signing material. Use a temporary keychain for each signing job.

Use one marketing version across platforms and a separate build number for each TestFlight run. Check all three exported bundles before upload. Keep internal-only uploads as the default. Select external groups separately in App Store Connect.

Build a local app in `build/`. First installs require `--install`. Replacements also require `--replace`. Stage the copy on the destination volume and verify its signature before swapping it into place. Restore the previous bundle if final validation fails. Do not follow a symlink at the install destination.

## Consequences

Branch and environment settings live on GitHub. Verify them after repository transfers or policy changes. A job's environment rule cannot restrict secrets that are still stored at repository scope. The [release guide](../releasing.md) describes separate provisioning and verification for each environment. Keep logs free of signing data.

Local development builds stay separate from the installed release by default. Building from source does not grant the iCloud entitlement. DMG packaging alone requires the pinned Python wheels. The [companion data inventory](../companion-data.md) and its source check provide a review point for changes to what the apps exchange.
