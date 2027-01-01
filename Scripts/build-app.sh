#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

echo "Running safety tests..."
swift test

echo "Building Banish..."
# ARCHS="arm64 x86_64" makes a universal binary (needs full Xcode).
ARCH_FLAGS=()
for arch in ${ARCHS:-}; do ARCH_FLAGS+=(--arch "$arch"); done

swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}

BIN="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"
APP="dist/Banish.app"
if [ -n "${ARCHS:-}" ]; then lipo "$BIN/Banish" -verify_arch $ARCHS; fi

mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"
mkdir -p ".build/Banish.iconset"

cp "$BIN/Banish" "$APP/Contents/MacOS/Banish"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# String Catalog translations: SwiftPM compiles Localizable.xcstrings into the
# target's resource bundle; Bundle.main only looks in Contents/Resources/*.lproj.
for bundle in "$BIN"/*.bundle; do
    [ -d "$bundle" ] || continue
    for lproj in "$bundle/Contents/Resources"/*.lproj; do
        [ -d "$lproj" ] || continue
        rm -rf "$APP/Contents/Resources/$(basename "$lproj")"
        cp -R "$lproj" "$APP/Contents/Resources/"
    done
done

# VERSION=0.2.0 overrides the number in Info.plist (the release workflow sets it from the tag).
if [ -n "${VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi

echo "Generating app icon..."
swift Scripts/icon.swift ".build/Banish.iconset"

iconutil -c icns \
    ".build/Banish.iconset" \
    -o "$APP/Contents/Resources/AppIcon.icns"

echo "Ad-hoc signing local development build..."

codesign \
    --force \
    --sign - \
    "$APP"

codesign --verify --strict --verbose=2 "$APP"

# The read-only command line companion, built alongside the app.
if [ -f "$BIN/banish-cli" ]; then
    cp "$BIN/banish-cli" "dist/banish-cli"
    chmod +x "dist/banish-cli"
    echo "Copied dist/banish-cli (read-only: list, scan, leftovers, history)."
fi

# DMG=0 skips the disk image.
if [ "${DMG:-1}" != "0" ]; then
    VERSION_NAME="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")"
    STAGE=".build/dmg"
    DMG_PATH="dist/Banish-$VERSION_NAME.dmg"
    rm -rf "$STAGE" "$DMG_PATH" "$DMG_PATH.sha256"
    mkdir -p "$STAGE"
    cp -R "$APP" "$STAGE/Banish.app"
    ln -s /Applications "$STAGE/Applications"
    hdiutil create -volname "Banish" -srcfolder "$STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null
    (cd dist && shasum -a 256 "Banish-$VERSION_NAME.dmg" > "Banish-$VERSION_NAME.dmg.sha256")
    echo "Built $DMG_PATH and its .sha256"
fi

echo ""
echo "Built $(pwd)/$APP (ad-hoc signed, not notarized)."
