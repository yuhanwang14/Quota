#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="debug"
INSTALL=0
REPLACE=0
SIGN_IDENTITY="-"
PROVISIONING_PROFILE="${QUOTA_PROVISIONING_PROFILE:-}"
ENTITLEMENTS_FILE="$ROOT_DIR/Assets/QuotaCloudKit.entitlements"
CONTAINER_IDENTIFIER="iCloud.com.yuhanwang.quota"

usage() {
    echo "Usage: [QUOTA_PROVISIONING_PROFILE=PATH] $0 [--debug | --release] [--install [--replace]] [--sign IDENTITY]" >&2
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --debug)
            CONFIG="debug"
            shift
            ;;
        --release)
            CONFIG="release"
            shift
            ;;
        --install)
            INSTALL=1
            shift
            ;;
        --replace)
            REPLACE=1
            shift
            ;;
        --sign)
            if [[ $# -lt 2 || -z "$2" ]]; then
                echo "Error: --sign requires a non-empty identity" >&2
                usage
                exit 1
            fi
            SIGN_IDENTITY="$2"
            shift 2
            ;;
        *)
            usage
            exit 1
            ;;
    esac
done

if [[ "$REPLACE" -eq 1 && "$INSTALL" -eq 0 ]]; then
    echo "Error: --replace requires --install" >&2
    exit 1
fi

if [[ "$INSTALL" -eq 1 && "$REPLACE" -eq 0 && ( -e /Applications/Quota.app || -L /Applications/Quota.app ) ]]; then
    echo "Quota is already installed. Build without --install or explicitly use --install --replace." >&2
    exit 1
fi

VERSION_FILE="$ROOT_DIR/VERSION"
if [[ ! -f "$VERSION_FILE" ]]; then
    echo "Error: VERSION file not found at $VERSION_FILE" >&2
    exit 1
fi
VERSION="$(tr -d '[:space:]' < "$VERSION_FILE")"
if [[ -z "$VERSION" ]]; then
    echo "Error: VERSION file is empty at $VERSION_FILE" >&2
    exit 1
fi

CODESIGN_ENTITLEMENT_ARGS=()
if [[ -n "$PROVISIONING_PROFILE" ]]; then
    if [[ "$SIGN_IDENTITY" == "-" ]]; then
        echo "Error: QUOTA_PROVISIONING_PROFILE requires --sign with a Developer ID identity. An ad-hoc signature cannot claim the iCloud entitlements." >&2
        exit 1
    fi
    if [[ ! -f "$PROVISIONING_PROFILE" ]]; then
        echo "Error: QUOTA_PROVISIONING_PROFILE does not exist: $PROVISIONING_PROFILE" >&2
        exit 1
    fi
    plutil -lint "$ENTITLEMENTS_FILE"
    CODESIGN_ENTITLEMENT_ARGS=(--entitlements "$ENTITLEMENTS_FILE")
    echo "Signing with CloudKit entitlements and the provisioning profile from QUOTA_PROVISIONING_PROFILE"
fi

echo "Building Quota $VERSION ($CONFIG, arm64)..."
swift build --build-system swiftbuild -c "$CONFIG" --arch arm64

BIN_DIR="$(swift build --build-system swiftbuild -c "$CONFIG" --arch arm64 --show-bin-path)"
BIN_PATH="$BIN_DIR/Quota"
if [[ ! -x "$BIN_PATH" ]]; then
    echo "Error: Built binary not found at $BIN_PATH" >&2
    exit 1
fi

STAGING_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGING_DIR"' EXIT
APP_DIR="$STAGING_DIR/Quota.app"
OUTPUT_APP="$ROOT_DIR/build/Quota.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/Quota"
chmod +x "$MACOS_DIR/Quota"
cp "$ROOT_DIR/Assets/ocx-logo-light.svg" "$ROOT_DIR/Assets/ocx-logo-dark.svg" "$RESOURCES_DIR/"
cp "$ROOT_DIR/Assets/AppIcon.icns" "$RESOURCES_DIR/"
cp "$ROOT_DIR/LICENSE" "$ROOT_DIR/THIRD_PARTY_NOTICES.md" "$RESOURCES_DIR/"

for BUNDLE_PATH in "$BIN_DIR"/*_*.bundle; do
    [[ -d "$BUNDLE_PATH" ]] || continue
    BUNDLE_NAME="$(basename "$BUNDLE_PATH")"
    if [[ "$BUNDLE_NAME" == *Tests.bundle ]]; then
        continue
    fi
    ditto --norsrc --noextattr "$BUNDLE_PATH" "$RESOURCES_DIR/$BUNDLE_NAME"
    rm -rf "$RESOURCES_DIR/$BUNDLE_NAME/Contents/_CodeSignature"
done

REQUIRED_RESOURCE_BUNDLES=(
    "Quota_Quota.bundle"
    "Quota_QuotaCore.bundle"
    "Quota_QuotaDesign.bundle"
    "Quota_QuotaShared.bundle"
)
for REQUIRED_BUNDLE in "${REQUIRED_RESOURCE_BUNDLES[@]}"; do
    BUNDLED_PATH="$RESOURCES_DIR/$REQUIRED_BUNDLE"
    if [[ ! -d "$BUNDLED_PATH" ]] || [[ ! -f "$BUNDLED_PATH/Contents/Info.plist" ]]; then
        echo "Error: Missing required resource bundle at $BUNDLED_PATH" >&2
        exit 1
    fi
    for LOC_CODE in en zh-Hans; do
        if [[ ! -f "$BUNDLED_PATH/Contents/Resources/${LOC_CODE}.lproj/Localizable.strings" ]]; then
            echo "Error: Missing ${LOC_CODE}.lproj/Localizable.strings in $BUNDLED_PATH" >&2
            exit 1
        fi
    done
done
if [[ -n "$PROVISIONING_PROFILE" ]]; then
    cp "$PROVISIONING_PROFILE" "$CONTENTS_DIR/embedded.provisionprofile"
    WIDGET_DIR="$CONTENTS_DIR/PlugIns/QuotaMacWidgets.appex"
    WIDGET_BUILD="$ROOT_DIR/build/MacWidgets"
    WIDGET_CONFIG="Release"
    if [[ "$CONFIG" == "debug" ]]; then WIDGET_CONFIG="Debug"; fi
    xcodebuild -quiet -project iOS/QuotaPhone.xcodeproj -scheme QuotaMacWidgets \
        -configuration "$WIDGET_CONFIG" -destination 'generic/platform=macOS' \
        -derivedDataPath "$WIDGET_BUILD" ARCHS=arm64 CODE_SIGNING_ALLOWED=NO \
        MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$VERSION" build
    ditto --norsrc --noextattr "$WIDGET_BUILD/Build/Products/$WIDGET_CONFIG/QuotaMacWidgets.appex" "$WIDGET_DIR"
    xattr -cr "$WIDGET_DIR"
    codesign --force --options runtime --timestamp --entitlements iOS/Config/QuotaMacWidgets.entitlements \
        --sign "$SIGN_IDENTITY" "$WIDGET_DIR"
fi

cat > "$CONTENTS_DIR/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>com.yuhanwang.quota.navigation</string>
            <key>CFBundleURLSchemes</key>
            <array><string>yuhan-quota</string></array>
        </dict>
    </array>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>zh-Hans</string>
    </array>
    <key>CFBundleDisplayName</key>
    <string>Quota</string>
    <key>CFBundleExecutable</key>
    <string>Quota</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.yuhanwang.quota</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Quota</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

plutil -lint "$CONTENTS_DIR/Info.plist"
if [[ "$CONFIG" == "release" ]]; then
    strip -S "$MACOS_DIR/Quota"
    if LC_ALL=C grep -a -F -q -- "$ROOT_DIR" "$MACOS_DIR/Quota" || { [[ -n "${HOME:-}" ]] && LC_ALL=C grep -a -F -q -- "$HOME/" "$MACOS_DIR/Quota"; }; then
        echo "Error: Release binary still contains local path strings" >&2
        exit 1
    fi
fi
xattr -cr "$APP_DIR"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --sign - "$APP_DIR"
else
    codesign --force --options runtime --timestamp ${CODESIGN_ENTITLEMENT_ARGS[@]+"${CODESIGN_ENTITLEMENT_ARGS[@]}"} --sign "$SIGN_IDENTITY" "$APP_DIR"
fi

codesign --verify --deep --strict "$APP_DIR"

swift -e '
import Foundation
let appURL = URL(fileURLWithPath: CommandLine.arguments[1])
guard let appBundle = Bundle(url: appURL), let resURL = appBundle.resourceURL else {
    fputs("Error: could not resolve Bundle.resourceURL for app\n", stderr)
    exit(1)
}
for name in ["Quota_Quota", "Quota_QuotaCore", "Quota_QuotaDesign", "Quota_QuotaShared"] {
    let url = resURL.appendingPathComponent(name + ".bundle")
    guard let modBundle = Bundle(url: url) else {
        fputs("Error: failed to load resource bundle \(url.path)\n", stderr)
        exit(1)
    }
    for loc in ["en", "zh-Hans"] {
        guard modBundle.url(forResource: loc, withExtension: "lproj") != nil else {
            fputs("Error: missing \(loc).lproj in \(name).bundle\n", stderr)
            exit(1)
        }
    }
}
' "$APP_DIR"

if [[ -n "$PROVISIONING_PROFILE" ]]; then
    SIGNED_ENTITLEMENTS="$(codesign -d --entitlements - --xml "$APP_DIR" 2>/dev/null || true)"
    if ! grep -qF "$CONTAINER_IDENTIFIER" <<< "$SIGNED_ENTITLEMENTS"; then
        echo "Error: the signature of Quota.app does not carry the $CONTAINER_IDENTIFIER entitlement" >&2
        exit 1
    fi
fi

BUILD_INFO="$(vtool -show-build "$MACOS_DIR/Quota")"
echo "$BUILD_INFO"
if ! grep -q "minos 26.0" <<< "$BUILD_INFO"; then
    echo "Error: Expected minos 26.0 in $MACOS_DIR/Quota" >&2
    exit 1
fi

rm -rf "$OUTPUT_APP"
mkdir -p "$ROOT_DIR/build"
ditto --norsrc --noextattr "$APP_DIR" "$OUTPUT_APP"
xattr -cr "$OUTPUT_APP"
codesign --verify --deep --strict "$OUTPUT_APP"

if [[ "$INSTALL" -eq 1 ]]; then
    if [[ "$REPLACE" -eq 1 ]]; then
        python3 scripts/install-app.py "$OUTPUT_APP" --replace
    else
        python3 scripts/install-app.py "$OUTPUT_APP"
    fi
fi

echo "App bundle ready: $OUTPUT_APP"
