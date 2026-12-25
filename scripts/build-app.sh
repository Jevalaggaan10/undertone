#!/bin/bash
# Builds dist/Undertone.app, or the folder given as the first argument. Set SIGN_ID to a Developer ID to sign for distribution.
set -euo pipefail
cd "$(dirname "$0")/.."
# The build folder's path ends up inside the program, so scripts/package.sh passes a neutral one.
BUILD="${BUILD_DIR:-.build}"
swift build -c release --product Undertone --scratch-path "$BUILD"
APP="${1:-dist}/Undertone.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/release/Undertone" "$APP/Contents/MacOS/"
# Runtime for the cleanup model, Apple Silicon half only.
mkdir -p "$APP/Contents/Frameworks"
cp -R "$BUILD/release/llama.framework" "$APP/Contents/Frameworks/"
LIB="$APP/Contents/Frameworks/llama.framework/Versions/A"
rm -rf "$LIB/Headers" "$LIB/Modules" "$APP/Contents/Frameworks/llama.framework/Headers" "$APP/Contents/Frameworks/llama.framework/Modules"
/usr/bin/lipo "$LIB/llama" -thin arm64 -output "$LIB/llama.thin" && mv "$LIB/llama.thin" "$LIB/llama"
/usr/bin/install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/Undertone" 2>/dev/null
# Only look for libraries inside the app and the system.
for r in $(/usr/bin/otool -l "$APP/Contents/MacOS/Undertone" | awk '/ path .*Xcode/{print $2}'); do
  /usr/bin/install_name_tool -delete_rpath "$r" "$APP/Contents/MacOS/Undertone" 2>/dev/null
done
cp Resources/Info.plist "$APP/Contents/"
cp LICENSE THIRD_PARTY.md "$APP/Contents/Resources/"
cp -R Resources/Licences "$APP/Contents/Resources/"
ICONS=$(mktemp -d)/AppIcon.iconset
swift scripts/icon.swift "$ICONS"
iconutil -c icns "$ICONS" -o "$APP/Contents/Resources/AppIcon.icns"
/usr/bin/strip -x "$APP/Contents/MacOS/Undertone"
/usr/bin/codesign --force --options runtime --sign "${SIGN_ID:--}" "$APP/Contents/Frameworks/llama.framework"
RIGHTS=$(mktemp)
cp Resources/Undertone.entitlements "$RIGHTS"
# Without a developer identity macOS cannot tell that the embedded library is ours, so local builds
# have to allow it. Builds signed with SIGN_ID keep the check.
[ -n "${SIGN_ID:-}" ] || /usr/libexec/PlistBuddy -c "Add :com.apple.security.cs.disable-library-validation bool true" "$RIGHTS"
/usr/bin/codesign --force --options runtime --entitlements "$RIGHTS" --sign "${SIGN_ID:--}" "$APP"
/usr/bin/codesign --verify --strict "$APP"
du -sh "$APP"
