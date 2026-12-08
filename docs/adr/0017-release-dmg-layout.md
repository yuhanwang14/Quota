# ADR-0017: Release DMG layout

## Status

Accepted (2026-12-08)

## Context

The release DMG used to be a plain image made with `hdiutil create`. Finder opened it in a default window with the toolbar, sidebar and status bar. The icons had no fixed positions, and the volume used the generic disk icon. A polished installer window needs a background picture, fixed icon positions and hidden window chrome. Finder reads all of these from the `.DS_Store` records at the volume root. The background record is an alias that points at an image inside the volume. The volume icon comes from `.VolumeIcon.icns` and the custom icon flag on the volume root.

The common way to get these records is to script Finder and let Finder write `.DS_Store`. The maintainer has ruled out osascript, AppleScript, System Events and any other Finder scripting.

## Decision

1. `scripts/release.sh` builds the DMG with dmgbuild, pinned to version 2.0.0. It runs `uvx --from dmgbuild==2.0.0 dmgbuild` only at release time and installs nothing. dmgbuild writes `.DS_Store` directly with the ds_store and mac_alias libraries. It uses hdiutil and `/usr/bin/SetFile` and never talks to Finder.
2. `scripts/dmg-settings.py` holds the layout. The window is 660 by 400 points with no toolbar, sidebar, status bar, tab bar or path bar. Icons are 128 points with 13 point labels. Quota.app sits at (165, 190) and the Applications symlink at (495, 190). The release script passes the app, the volume icon `Assets/AppIcon.icns` and the background as `-D` values.
   - The settings do not set `hide_extensions`. dmgbuild sets the hidden extension flag with `SetFile`, which adds a `com.apple.FinderInfo` attribute to the app bundle. `codesign --verify --strict` then rejects the mounted app. Finder already hides the `.app` extension of applications unless the user shows all filename extensions, and in that case the flag does not hide it either.
3. The background is `Assets/dmg/background.png` at 660 by 400 pixels, with `background@2x.png` at 1320 by 800 pixels next to it. dmgbuild combines them into a HiDPI `.background.tiff` at the volume root. The art is a quiet light gradient with a drag arrow between the two icons and no text. The arrow is a row of grey segments that ends in one glowing mint segment and a mint chevron. It echoes the app icon, where one frosted segment glows mint.
4. The background stays light, especially under both icon labels. Finder always draws icon labels in black on a custom background picture, also in Dark Mode.
5. The mounted DMG check in `scripts/release.sh` also confirms that `.DS_Store` and `.background.tiff` exist at the volume root.

## Consequences

- Releasing needs uv. `scripts/release.sh` stops before the build with a clear message when `uvx` is missing. On a machine where dmgbuild is not in the uv cache yet, the release needs network access to fetch it.
- The app, `swift build`, `swift test` and `scripts/build-app.sh` stay free of third-party dependencies and run without network access. dmgbuild only takes part in release packaging.
- A change to the window size or icon positions in `scripts/dmg-settings.py` also needs both background images redrawn to match.
- Moving to a newer dmgbuild is a deliberate change to the pinned version in `scripts/release.sh`.
