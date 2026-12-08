#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

STAGE_DIR=""
NOTARY_TMP_DIR=""
MOUNT_DIR=""
DMG_ATTACHED=0
cleanup() {
    if [[ "$DMG_ATTACHED" -eq 1 ]]; then
        hdiutil detach "$MOUNT_DIR" -force || true
    fi
    if [[ -n "$MOUNT_DIR" ]]; then
        rmdir "$MOUNT_DIR" || true
    fi
    if [[ -n "$STAGE_DIR" ]]; then
        rm -rf "$STAGE_DIR"
    fi
    if [[ -n "$NOTARY_TMP_DIR" ]]; then
        rm -rf "$NOTARY_TMP_DIR"
    fi
}
trap cleanup EXIT

notarize_file() {
    local file_path="$1"
    local file_name
    file_name="$(basename "$file_path")"

    local notary_exit=0
    local notary_json=""
    notary_json="$(xcrun notarytool submit "$file_path" --keychain-profile "$QUOTA_NOTARY_PROFILE" --wait --output-format json)" || notary_exit=$?

    local notary_status=""
    local submission_id=""
    if [[ -n "$notary_json" ]]; then
        notary_status="$(plutil -extract status raw -o - - <<< "$notary_json" 2>/dev/null || true)"
        submission_id="$(plutil -extract id raw -o - - <<< "$notary_json" 2>/dev/null || true)"
    fi

    if [[ "$notary_exit" -ne 0 || "$notary_status" != "Accepted" ]]; then
        echo "Error: notarization of $file_name failed (status: ${notary_status:-unknown}, id: ${submission_id:-unknown})" >&2
        if [[ -n "$submission_id" ]]; then
            echo "Submission ID: $submission_id" >&2
            echo "Inspect log: xcrun notarytool log --keychain-profile \"$QUOTA_NOTARY_PROFILE\" \"$submission_id\"" >&2
        fi
        if [[ -n "$notary_json" ]]; then
            echo "$notary_json" >&2
        fi
        exit 1
    fi

    echo "Notarization of $file_name accepted (submission ID: ${submission_id:-unknown})"
}

if [[ -n "$(git status --porcelain)" ]]; then
    echo "Error: working tree is not clean. Commit or stash changes before releasing." >&2
    exit 1
fi

if ! command -v uvx > /dev/null 2>&1; then
    echo "Error: uvx not found. Install uv (https://docs.astral.sh/uv/) so the release can run dmgbuild to lay out the DMG." >&2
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

if [[ -n "${QUOTA_SIGN_IDENTITY:-}" ]]; then
    IDENTITY="$QUOTA_SIGN_IDENTITY"
else
    IDENTITY="$(security find-identity -v -p codesigning | awk '/"Developer ID Application/ && $2 ~ /^[0-9A-Fa-f]{40,}$/ { print $2; exit }')"
fi

if [[ -z "$IDENTITY" ]]; then
    echo "Error: no Developer ID Application signing identity found. Set QUOTA_SIGN_IDENTITY or install a Developer ID Application certificate." >&2
    exit 1
fi

./scripts/build-app.sh --release --sign "$IDENTITY"

STAGE_DIR="$(mktemp -d)"
STAGED_APP="$STAGE_DIR/Quota.app"
ditto build/Quota.app "$STAGED_APP"
xattr -cr "$STAGED_APP"

codesign --verify --strict --verbose=2 "$STAGED_APP"
CODESIGN_INFO="$(codesign -dvv "$STAGED_APP" 2>&1)"
echo "$CODESIGN_INFO"
if ! grep -q '^Authority=Developer ID Application:' <<< "$CODESIGN_INFO"; then
    echo "Error: staged Quota.app is not signed with a Developer ID Application certificate" >&2
    exit 1
fi
if ! grep -qE 'flags=0x[0-9a-fA-F]+\([^)]*\bruntime\b[^)]*\)' <<< "$CODESIGN_INFO"; then
    echo "Error: staged Quota.app does not have the hardened runtime flag" >&2
    exit 1
fi

NOTARIZED=0
if [[ -n "${QUOTA_NOTARY_PROFILE:-}" ]]; then
    NOTARY_TMP_DIR="$(mktemp -d)"
    NOTARY_ZIP="$NOTARY_TMP_DIR/Quota.zip"
    ditto -c -k --sequesterRsrc --keepParent "$STAGED_APP" "$NOTARY_ZIP"
    notarize_file "$NOTARY_ZIP"

    xcrun stapler staple "$STAGED_APP"
    xcrun stapler validate "$STAGED_APP"
    spctl --assess --type execute --verbose=2 "$STAGED_APP"
    NOTARIZED=1
else
    echo "Warning: staged Quota.app is signed but not notarized (QUOTA_NOTARY_PROFILE is not set)" >&2
fi

DMG_NAME="Quota-${VERSION}.dmg"
STAGED_DMG="$STAGE_DIR/$DMG_NAME"
uvx --from dmgbuild==2.0.0 dmgbuild \
    -s "$ROOT_DIR/scripts/dmg-settings.py" \
    -D app="$STAGED_APP" \
    -D volume_icon="$ROOT_DIR/Assets/AppIcon.icns" \
    -D background="$ROOT_DIR/Assets/dmg/background.png" \
    Quota "$STAGED_DMG"
codesign --force --timestamp --sign "$IDENTITY" "$STAGED_DMG"

if [[ "$NOTARIZED" -eq 1 ]]; then
    notarize_file "$STAGED_DMG"
    xcrun stapler staple "$STAGED_DMG"
    xcrun stapler validate "$STAGED_DMG"
fi

codesign --verify --strict --verbose=2 "$STAGED_DMG"

MOUNT_DIR="$(mktemp -d)"
hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$MOUNT_DIR" "$STAGED_DMG"
DMG_ATTACHED=1
MOUNTED_APP="$MOUNT_DIR/Quota.app"
codesign --verify --strict --verbose=2 "$MOUNTED_APP"
if [[ "$(readlink "$MOUNT_DIR/Applications")" != "/Applications" ]]; then
    echo "Error: $DMG_NAME does not contain an Applications symlink to /Applications" >&2
    exit 1
fi
for LAYOUT_FILE in .DS_Store .background.tiff; do
    if [[ ! -f "$MOUNT_DIR/$LAYOUT_FILE" ]]; then
        echo "Error: $DMG_NAME does not contain $LAYOUT_FILE at the volume root" >&2
        exit 1
    fi
done
if [[ "$NOTARIZED" -eq 1 ]]; then
    spctl --assess --type open --context context:primary-signature --verbose=2 "$STAGED_DMG"
    xcrun stapler validate "$MOUNTED_APP"
    spctl --assess --type execute --verbose=2 "$MOUNTED_APP"
fi
hdiutil detach "$MOUNT_DIR"
DMG_ATTACHED=0

DIST_DIR="$ROOT_DIR/dist"
DMG_PATH="$DIST_DIR/$DMG_NAME"
SHA_NAME="${DMG_NAME}.sha256"
SHA_PATH="$DIST_DIR/$SHA_NAME"

mkdir -p "$DIST_DIR"
rm -f "$DMG_PATH" "$SHA_PATH"
cp "$STAGED_DMG" "$DMG_PATH"
(
    cd "$DIST_DIR"
    shasum -a 256 "$DMG_NAME" > "$SHA_NAME"
)

CHECKSUM="$(<"$SHA_PATH")"
echo "Release DMG:  $DMG_PATH"
echo "SHA-256 file: $SHA_PATH"
echo "Checksum:     $CHECKSUM"
