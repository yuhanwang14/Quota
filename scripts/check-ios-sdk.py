#!/usr/bin/env python3
import argparse
import plistlib
import re
import subprocess
from pathlib import Path
from zipfile import ZipFile

MINIMUM_SDK = 27
BUNDLES = {
    "com.yuhanwang.quota.ios": "iphoneos",
    "com.yuhanwang.quota.ios.widgets": "iphoneos",
    "com.yuhanwang.quota.ios.watchkitapp": "watchos",
}


def check_sdk(bundle, platform, sdk):
    match = re.fullmatch(rf"{platform}([0-9]+)(?:\.[0-9]+)*", sdk)
    if not match or int(match[1]) < MINIMUM_SDK:
        raise SystemExit(f"{bundle} requires {platform} {MINIMUM_SDK} or later, found {sdk!r}")


def check_toolchain():
    subprocess.run(["xcodebuild", "-version"], check=True)
    for platform in sorted(set(BUNDLES.values())):
        version = subprocess.check_output(
            ["xcrun", "--sdk", platform, "--show-sdk-version"], text=True
        ).strip()
        check_sdk("Selected Xcode", platform, platform + version)
        print(f"Selected {platform} SDK {version}")


def check_package(path):
    pending = BUNDLES.copy()
    with ZipFile(path) as package:
        for entry in package.infolist():
            if not entry.filename.startswith("Payload/") or not entry.filename.endswith(
                (".app/Info.plist", ".appex/Info.plist")
            ):
                continue
            info = plistlib.loads(package.read(entry))
            bundle = info.get("CFBundleIdentifier")
            platform = pending.pop(bundle, None)
            if not platform:
                raise SystemExit(f"Unexpected or duplicate bundle in {entry.filename}")
            sdk = info.get("DTSDKName", "")
            check_sdk(bundle, platform, sdk)
            minimum = info.get("MinimumOSVersion", "")
            if not re.fullmatch(r"26(?:\.0)*", minimum):
                raise SystemExit(f"{bundle} must still support OS 26.0, found {minimum!r}")
            print(f"{bundle} built with {sdk}, minimum OS {minimum}")
    if pending:
        raise SystemExit(f"Missing bundles in IPA: {', '.join(sorted(pending))}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Check Quota's Apple toolchain or exported TestFlight IPA.")
    parser.add_argument("--ipa", type=Path)
    args = parser.parse_args()
    if args.ipa is None:
        check_toolchain()
    else:
        check_package(args.ipa)
