#!/usr/bin/env bash
set -euo pipefail

# Build, package and (re)install Bilge into /Applications, then launch it.
# Same script shape as VoxKey, ClipVault and upkeep.
#
#   ./scripts/install.sh

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PLIST="$ROOT_DIR/Packaging/Info.plist"
APP_NAME="$(/usr/libexec/PlistBuddy -c 'Print CFBundleName' "$PLIST")"
TARGET="/Applications/$APP_NAME.app"

"$ROOT_DIR/scripts/package-app.sh"

if pgrep -xq "$APP_NAME"; then
    echo "Quitting running ${APP_NAME}..."
    pkill -x "$APP_NAME" || true
    for _ in $(seq 1 40); do pgrep -xq "$APP_NAME" || break; sleep 0.25; done
fi

rm -rf "$TARGET"
cp -R "$ROOT_DIR/dist/$APP_NAME.app" "$TARGET"

open "$TARGET"
echo "✅ Installed and launched $TARGET ($(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$PLIST"))"
