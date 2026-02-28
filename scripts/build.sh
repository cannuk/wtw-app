#!/bin/bash
# Build WTW and create a .app bundle
# Usage: ./scripts/build.sh [--release]

set -euo pipefail

cd "$(dirname "$0")/.."

MODE="debug"
SWIFT_FLAGS=""
if [[ "${1:-}" == "--release" ]]; then
    MODE="release"
    SWIFT_FLAGS="-c release"
fi

echo "Building WTW ($MODE)..."
swift build $SWIFT_FLAGS

# Create the .app bundle structure
APP_DIR="build/WTW.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

# Copy the built executable
cp ".build/$MODE/WTW" "$MACOS_DIR/WTW"

# Copy menu bar icon resource
cp "Sources/WTW/walkie-talkie.png" "$RESOURCES_DIR/walkie-talkie.png"

# Generate .icns app icon from walkie-talkie.png
ICONSET_DIR="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
SOURCE_PNG="Sources/WTW/walkie-talkie.png"
sips -z 16 16     "$SOURCE_PNG" --out "$ICONSET_DIR/icon_16x16.png"      > /dev/null
sips -z 32 32     "$SOURCE_PNG" --out "$ICONSET_DIR/icon_16x16@2x.png"   > /dev/null
sips -z 32 32     "$SOURCE_PNG" --out "$ICONSET_DIR/icon_32x32.png"      > /dev/null
sips -z 64 64     "$SOURCE_PNG" --out "$ICONSET_DIR/icon_32x32@2x.png"   > /dev/null
sips -z 128 128   "$SOURCE_PNG" --out "$ICONSET_DIR/icon_128x128.png"    > /dev/null
sips -z 256 256   "$SOURCE_PNG" --out "$ICONSET_DIR/icon_128x128@2x.png" > /dev/null
sips -z 256 256   "$SOURCE_PNG" --out "$ICONSET_DIR/icon_256x256.png"    > /dev/null
sips -z 512 512   "$SOURCE_PNG" --out "$ICONSET_DIR/icon_256x256@2x.png" > /dev/null
sips -z 512 512   "$SOURCE_PNG" --out "$ICONSET_DIR/icon_512x512.png"    > /dev/null
cp "$SOURCE_PNG"                      "$ICONSET_DIR/icon_512x512@2x.png"
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$(dirname "$ICONSET_DIR")"

# Create Info.plist
cat > "$CONTENTS_DIR/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>WTW</string>
    <key>CFBundleDisplayName</key>
    <string>WTW - Walkie Talkie Wednesdays</string>
    <key>CFBundleIdentifier</key>
    <string>com.cannuk.wtw</string>
    <key>CFBundleVersion</key>
    <string>1.0.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleExecutable</key>
    <string>WTW</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSUIElement</key>
    <true/>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 Cannuk. All rights reserved.</string>
</dict>
</plist>
PLIST

echo "Built: $APP_DIR"
echo ""
echo "To run:  open build/WTW.app"
echo "Or:      .build/$MODE/WTW"
