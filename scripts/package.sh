#!/bin/bash
# Build WTW release and create a DMG installer
# Usage: ./scripts/package.sh

set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="1.0.0"
DMG_NAME="WTW-${VERSION}.dmg"
DMG_PATH="build/${DMG_NAME}"

echo "=== Packaging WTW v${VERSION} ==="
echo ""

# Step 1: Release build + app bundle
./scripts/build.sh --release

# Step 2: Create staging directory for DMG contents
STAGING_DIR="$(mktemp -d)"
cp -R "build/WTW.app" "$STAGING_DIR/WTW.app"
ln -s /Applications "$STAGING_DIR/Applications"

# Step 3: Create DMG
echo ""
echo "Creating DMG..."
rm -f "$DMG_PATH"
hdiutil create \
    -volname "WTW" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

# Cleanup
rm -rf "$STAGING_DIR"

echo ""
echo "=== Done ==="
echo "DMG: $DMG_PATH"
echo "Size: $(du -h "$DMG_PATH" | cut -f1)"
echo ""
echo "To distribute: upload $DMG_NAME to a GitHub Release"
