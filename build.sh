#!/bin/bash
# Build DiscreteScroll, sign it, and install it to /Applications.
#
# Usage: ./build.sh [--no-install]
#
# Signing: if a code-signing identity named "$SIGN_IDENTITY" (default
# "DiscreteScroll Local") exists in your keychain, the app is signed with it.
# A stable identity lets macOS remember the accessibility permission across
# rebuilds. Otherwise the app is signed ad hoc. See README.md.

set -euo pipefail
cd "$(dirname "$0")"

IDENTITY="${SIGN_IDENTITY:-DiscreteScroll Local}"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
BUILD_DIR="build"
APP="$BUILD_DIR/Release/DiscreteScroll.app"

xcodebuild \
    -project DiscreteScroll.xcodeproj \
    -target DiscreteScroll \
    -configuration Release \
    SYMROOT="$PWD/$BUILD_DIR" \
    OBJROOT="$PWD/$BUILD_DIR/obj" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY=- \
    DEVELOPMENT_TEAM= \
    -quiet build

# Self-signed certificates are usually "not trusted", so search without -v.
if security find-identity -p codesigning | grep -qF "\"$IDENTITY\""; then
    echo "Signing with \"$IDENTITY\""
    codesign --force --sign "$IDENTITY" --timestamp=none "$APP"
else
    echo "Identity \"$IDENTITY\" not found; using ad-hoc signature."
    echo "You may need to re-grant accessibility access after each rebuild."
    codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"
codesign -dv "$APP" 2>&1 | grep -E '^(Identifier|Authority|Signature)='

if [[ "${1:-}" == "--no-install" ]]; then
    echo "Built $APP"
    exit 0
fi

# Older versions (1.x) don't handle Apple Events, so `quit app` would hang;
# SIGTERM works for both, and the event tap goes away with the process.
if pgrep -xq DiscreteScroll; then
    echo "Stopping running DiscreteScroll"
    pkill -x DiscreteScroll || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        pgrep -xq DiscreteScroll || break
        sleep 0.5
    done
fi
rm -rf "$INSTALL_DIR/DiscreteScroll.app"
ditto "$APP" "$INSTALL_DIR/DiscreteScroll.app"
echo "Installed to $INSTALL_DIR/DiscreteScroll.app"
open "$INSTALL_DIR/DiscreteScroll.app"
