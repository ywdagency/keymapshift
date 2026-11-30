#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="${INSTALL_DIR:-$HOME/Applications}"
INSTALL_APP_PATH="$INSTALL_DIR/KeymapShift Dev.app"
CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:-}"
if [[ -z "$CODE_SIGN_IDENTITY" ]]; then
    CODE_SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F '"' '/Apple Development/ { print $2; exit }')"
fi
if [[ -z "$CODE_SIGN_IDENTITY" || "$CODE_SIGN_IDENTITY" == - ]]; then
    echo 'A stable code-signing certificate is required for installation. Ad-hoc builds lose privacy grants when their code changes. Use build-app.sh for an uninstalled packaging check.' >&2
    exit 1
fi
export CODE_SIGN_IDENTITY APP_VARIANT=development SIGN_FOR_DISTRIBUTION=0
"$ROOT_DIR/scripts/build-app.sh"
python3 "$ROOT_DIR/scripts/install-app.py" "$ROOT_DIR/.build/KeymapShift Dev.app" "$INSTALL_APP_PATH" --development
echo "Signed with: $CODE_SIGN_IDENTITY"
