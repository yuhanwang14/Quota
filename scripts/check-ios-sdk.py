#!/usr/bin/env python3
import argparse
import plistlib
import re
import subprocess
from io import BytesIO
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


def project_version():
    root = Path(__file__).resolve().parent.parent
    version = (root / "VERSION").read_text().strip()
    if not re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", version):
        raise SystemExit("Expected VERSION to contain a release number in x.y.z format")
    project = (root / "iOS/QuotaPhone.xcodeproj/project.pbxproj").read_text()
    versions = re.findall(r"^\s*MARKETING_VERSION\s*=\s*(.+?);", project, re.M)
    if not versions or any(value != version for value in versions):
        raise SystemExit(f"Expected all Xcode marketing versions to be {version}, found {versions!r}")
    return version


def check_package(path, version, build_number=None, quiet=False):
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
            if info.get("CFBundleShortVersionString") != version:
                raise SystemExit(f"{bundle} must have marketing version {version}")
            build = info.get("CFBundleVersion")
            if not build or (build_number is not None and build_number != build):
                raise SystemExit(f"{bundle} has inconsistent build number {build!r}, expected {build_number!r}")
            build_number = build
            sdk = info.get("DTSDKName", "")
            check_sdk(bundle, platform, sdk)
            minimum = info.get("MinimumOSVersion", "")
            if not re.fullmatch(r"26(?:\.0)*", minimum):
                raise SystemExit(f"{bundle} must still support OS 26.0, found {minimum!r}")
            if not quiet:
                print(f"{bundle} {version} ({build}) built with {sdk}, minimum OS {minimum}")
    if pending:
        raise SystemExit(f"Missing bundles in IPA: {', '.join(sorted(pending))}")


def self_test(version):
    def sample(override):
        result = BytesIO()
        with ZipFile(result, "w") as package:
            for bundle, platform in BUNDLES.items():
                info = dict(CFBundleIdentifier=bundle, CFBundleShortVersionString=version,
                            CFBundleVersion="21", DTSDKName=platform + "27.0", MinimumOSVersion="26.0")
                if platform == "watchos":
                    info.update(override)
                suffix = "appex" if bundle.endswith("widgets") else "app"
                package.writestr(f"Payload/{bundle}.{suffix}/Info.plist", plistlib.dumps(info))
        return result

    check_package(sample({}), version, "21", quiet=True)
    for override in (dict(CFBundleShortVersionString="old"), dict(CFBundleVersion="20"),
                     dict(DTSDKName="watchos26.0"), dict(MinimumOSVersion="27.0")):
        try:
            check_package(sample(override), version, quiet=True)
        except SystemExit:
            continue
        raise AssertionError(f"Accepted mismatched Watch metadata {override}")
    print(f"Verified project version {version} and synthetic IPA checks")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Check Quota's Apple toolchain or exported TestFlight IPA.")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--ipa", type=Path)
    mode.add_argument("--self-test", action="store_true")
    parser.add_argument("--build-number")
    args = parser.parse_args()
    if args.build_number and not args.ipa:
        parser.error("--build-number requires --ipa")
    version = project_version()
    if args.self_test:
        self_test(version)
    elif args.ipa is None:
        check_toolchain()
    else:
        check_package(args.ipa, version, args.build_number)
