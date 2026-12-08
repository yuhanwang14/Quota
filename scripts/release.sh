#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

STAGE_DIR=""
NOTARY_TMP_DIR=""
EXTRACT_DIR=""
cleanup() {
    if [[ -n "$STAGE_DIR" ]]; then
        rm -rf "$STAGE_DIR"
    fi
    if [[ -n "$NOTARY_TMP_DIR" ]]; then
        rm -rf "$NOTARY_TMP_DIR"
    fi
    if [[ -n "$EXTRACT_DIR" ]]; then
        rm -rf "$EXTRACT_DIR"
    fi
}
trap cleanup EXIT

if [[ -n "$(git status --porcelain)" ]]; then
    echo "Error: working tree is not clean. Commit or stash changes before releasing." >&2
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

    NOTARY_EXIT=0
    NOTARY_JSON="$(xcrun notarytool submit "$NOTARY_ZIP" --keychain-profile "$QUOTA_NOTARY_PROFILE" --wait --output-format json)" || NOTARY_EXIT=$?

    NOTARY_STATUS=""
    SUBMISSION_ID=""
    if [[ -n "$NOTARY_JSON" ]]; then
        NOTARY_STATUS="$(plutil -extract status raw -o - - <<< "$NOTARY_JSON" 2>/dev/null || true)"
        SUBMISSION_ID="$(plutil -extract id raw -o - - <<< "$NOTARY_JSON" 2>/dev/null || true)"
    fi

    if [[ "$NOTARY_EXIT" -ne 0 || "$NOTARY_STATUS" != "Accepted" ]]; then
        echo "Error: notarization failed (status: ${NOTARY_STATUS:-unknown}, id: ${SUBMISSION_ID:-unknown})" >&2
        if [[ -n "$SUBMISSION_ID" ]]; then
            echo "Submission ID: $SUBMISSION_ID" >&2
            echo "Inspect log: xcrun notarytool log --keychain-profile \"$QUOTA_NOTARY_PROFILE\" \"$SUBMISSION_ID\"" >&2
        fi
        if [[ -n "$NOTARY_JSON" ]]; then
            echo "$NOTARY_JSON" >&2
        fi
        exit 1
    fi

    echo "Notarization accepted (submission ID: ${SUBMISSION_ID:-unknown})"
    xcrun stapler staple "$STAGED_APP"
    xcrun stapler validate "$STAGED_APP"
    spctl --assess --type execute --verbose=2 "$STAGED_APP"
    NOTARIZED=1
else
    echo "Warning: staged Quota.app is signed but not notarized (QUOTA_NOTARY_PROFILE is not set)" >&2
fi

ARCHIVE_NAME="Quota-${VERSION}.zip"
STAGED_ZIP="$STAGE_DIR/$ARCHIVE_NAME"
ditto -c -k --sequesterRsrc --keepParent "$STAGED_APP" "$STAGED_ZIP"

EXTRACT_DIR="$(mktemp -d)"
ditto -x -k "$STAGED_ZIP" "$EXTRACT_DIR"
EXTRACTED_APP="$EXTRACT_DIR/Quota.app"
codesign --verify --strict --verbose=2 "$EXTRACTED_APP"
if [[ "$NOTARIZED" -eq 1 ]]; then
    xcrun stapler validate "$EXTRACTED_APP"
    spctl --assess --type execute --verbose=2 "$EXTRACTED_APP"
fi

DIST_DIR="$ROOT_DIR/dist"
ARCHIVE_PATH="$DIST_DIR/$ARCHIVE_NAME"
SHA_NAME="${ARCHIVE_NAME}.sha256"
SHA_PATH="$DIST_DIR/$SHA_NAME"

mkdir -p "$DIST_DIR"
rm -f "$ARCHIVE_PATH" "$SHA_PATH"
cp "$STAGED_ZIP" "$ARCHIVE_PATH"
(
    cd "$DIST_DIR"
    shasum -a 256 "$ARCHIVE_NAME" > "$SHA_NAME"
)

CHECKSUM="$(<"$SHA_PATH")"
echo "Release archive: $ARCHIVE_PATH"
echo "SHA-256 file:    $SHA_PATH"
echo "Checksum:        $CHECKSUM"
