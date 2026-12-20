#!/usr/bin/env bash
set -euo pipefail
TOOLS_DIR="$1"
if [[ -e "$TOOLS_DIR" || -L "$TOOLS_DIR" ]]; then
    echo "Choose an unused directory for the DMG tools." >&2
    exit 1
fi
python3 -m venv "$TOOLS_DIR"
"$TOOLS_DIR/bin/python" -m pip --isolated --disable-pip-version-check install \
    --only-binary=:all: --require-hashes -r "$(dirname "$0")/dmgbuild-requirements.txt"
"$TOOLS_DIR/bin/dmgbuild" --help >/dev/null
