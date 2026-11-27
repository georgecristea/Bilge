#!/usr/bin/env bash
set -euo pipefail

# Build a universal release binary and wrap it in dist/Bilge.app (same approach as ClipVault/upkeep).

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Bilge"
APP_DIR="$ROOT_DIR/dist/$APP_NAME.app"
BUILD_ARTIFACT_DIR="$ROOT_DIR/builds/latest"
BUILD_ARTIFACT_ZIP="$BUILD_ARTIFACT_DIR/$APP_NAME.app.zip"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$ROOT_DIR"

# Ask SwiftPM where it put the binary: the universal output folder differs between toolchains.
if swift build -c release --arch arm64 --arch x86_64; then
    BINARY_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$APP_NAME"
else
    echo "Universal build failed; falling back to host-architecture release build." >&2
    swift build -c release
    BINARY_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
fi

if [[ ! -f "$BINARY_PATH" ]]; then
    echo "Could not find built binary at $BINARY_PATH" >&2
    exit 1
fi

if [[ "$APP_DIR" != "$ROOT_DIR/dist/$APP_NAME.app" ]]; then
    echo "Refusing to package unexpected app path: $APP_DIR" >&2
    exit 1
fi

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BINARY_PATH" "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Packaging/Info.plist" "$CONTENTS_DIR/Info.plist"
chmod +x "$MACOS_DIR/$APP_NAME"

# Prefer the stable "Local Code Signing" certificate so the Full Disk Access grant survives
# rebuilds; otherwise an Apple Development certificate; otherwise ad-hoc.
if command -v codesign >/dev/null 2>&1; then
    SIGN_IDENTITY="${CODE_SIGN_IDENTITY:-}"
    LOCAL_SIGN_NAME="${LOCAL_SIGN_NAME:-Local Code Signing}"
    if [[ -z "$SIGN_IDENTITY" ]] && security find-certificate -c "$LOCAL_SIGN_NAME" >/dev/null 2>&1; then
        SIGN_IDENTITY="$LOCAL_SIGN_NAME"
    fi
    if [[ -z "$SIGN_IDENTITY" ]]; then
        SIGN_IDENTITY="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development:.*\)".*/\1/p' | head -n 1)"
    fi
    SIGN_IDENTITY="${SIGN_IDENTITY:--}"
    if [[ "$SIGN_IDENTITY" == "-" ]]; then
        echo "WARNING: signing ad-hoc; macOS will forget the Full Disk Access grant on every rebuild." >&2
    fi
    echo "Signing with: $SIGN_IDENTITY"
    codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_DIR" >/dev/null
fi

mkdir -p "$BUILD_ARTIFACT_DIR"
rm -f "$BUILD_ARTIFACT_ZIP"
(
    cd "$ROOT_DIR/dist"
    zip -qry -X "$BUILD_ARTIFACT_ZIP" "$APP_NAME.app"
)

echo "Packaged $APP_DIR"
echo "Wrote $BUILD_ARTIFACT_ZIP"
