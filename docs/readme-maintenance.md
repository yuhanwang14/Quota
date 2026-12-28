# README and screenshot maintenance

Review [English](../README.md) and [Simplified Chinese](../README.zh-CN.md) together for every release. Check the GitHub About description when supported devices or the scope of the app change. Keep installation near the top and developer instructions at the end.

1. Update the release summary in both guides. Match `VERSION` and link to the [changelog](../CHANGELOG.md).
2. Check the source tables against `DataSourceKind`. Verify service names, local readers, OS requirements, distribution and sync behavior in the current build.
3. Retake affected screenshots in both languages when an interface changes. Use synthetic data only. Retain the same file names and pixel dimensions across languages.
4. Run `python3 scripts/check-readmes.py`. The existing verification job checks the version, release link, source inventory, local links and paired PNGs on every pull request and release. Visually check labels, crop, contrast and account masking yourself. The script cannot tell when a design has changed.

## Mac

From the repository root on a Mac with a Retina display, run the opt-in capture test. It renders the production overview and model family views using in-memory data, an isolated preferences domain and an empty cache. The normal test run skips capture.

```sh
QUOTA_CAPTURE_README=1 swift test --build-system swiftbuild --no-parallel --filter ReadmeCaptureTests
open .build/readme
```

Review all seven images. Copy the two `mac-overview-*.png` files per language into the matching `docs/assets/en` and `docs/assets/zh` folders. Copy `.build/readme/en/family-*.png` to `docs/assets/` for the [design system](design-system.md). The README uses a picture element to follow GitHub’s active color scheme.

## iPhone and Apple Watch

Use isolated iPhone and Apple Watch simulators with the [debug builds](../iOS/README.md). Leave iCloud signed out. The current set uses an iPhone 17 Pro and a 46 mm Series 11, both on OS 26.5. Use the matching locale and appearance before each capture. Always include `--demo-data`.

| Output | Appearance | Extra launch arguments |
| --- | --- | --- |
| `phone-accounts.png` | Dark | `--tab quota` |
| `phone-usage.png` | Dark | `--tab usage --preview-brands --preview-range 7d -familyUsageMode ranking` |
| `phone-share.png` | Light | `--tab usage --preview-brands --preview-range today -familyUsageMode share` |
| `watch-quota.png` | Watch | `--tab quota --preview-brands` |
| `watch-usage.png` | Watch | `--tab usage --preview-brands` |
| `watch-models.png` | Watch | `--tab models --preview-brands` |

For example, set `PHONE` to the isolated simulator’s UDID. Let the view settle before running the screenshot command.

```sh
mkdir -p .build/readme/en .build/readme/zh
xcrun simctl ui "$PHONE" appearance dark
xcrun simctl launch --terminate-running-process "$PHONE" com.yuhanwang.quota.ios \
  --demo-data -AppleLanguages '(en)' -AppleLocale en_US \
  --tab usage --preview-brands --preview-range 7d -familyUsageMode ranking
xcrun simctl io "$PHONE" screenshot .build/readme/en/phone-usage.png
```

For Simplified Chinese, use `-AppleLanguages '(zh-Hans)' -AppleLocale zh_CN` and write to `.build/readme/zh`. For Watch, use the Watch simulator UDID and `com.yuhanwang.quota.ios.watchkitapp`. Check the three pages separately. Copy only reviewed images to the matching language folders and run the README check again.
