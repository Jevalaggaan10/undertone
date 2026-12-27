#!/bin/bash
# Builds dist/Undertone.app, or the folder given as the first argument. Set SIGN_ID to a Developer ID to sign for distribution.
# Otherwise the certificate from scripts/signing-key.sh is used, if there is one, so that updates keep their permissions.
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
cp LICENSE Resources/ThirdPartyNotices.txt "$APP/Contents/Resources/"
ICONS=$(mktemp -d)/AppIcon.iconset
swift scripts/icon.swift "$ICONS"
iconutil -c icns "$ICONS" -o "$APP/Contents/Resources/AppIcon.icns"
/usr/bin/strip -x "$APP/Contents/MacOS/Undertone"
KEYCHAIN="$HOME/Library/Application Support/Undertone Signing/signing.keychain-db"
SIGN=(--sign "${SIGN_ID:--}")
if [ -z "${SIGN_ID:-}" ] && [ -e "$KEYCHAIN" ]; then
  printf 'unlock-keychain -p %s "%s"\n' "$(security find-generic-password -a signing -s "Undertone Signing" -w)" "$KEYCHAIN" | security -i
  # codesign only finds keys in listed keychains, so this one is listed until the script ends.
  LISTED=()
  while IFS= read -r k; do LISTED+=("$k"); done < <(security list-keychains -d user | sed -E 's/^ *"(.*)"$/\1/')
  trap 'security list-keychains -d user -s "${LISTED[@]}"; security lock-keychain "$KEYCHAIN"' EXIT
  security list-keychains -d user -s "${LISTED[@]}" "$KEYCHAIN"
  SIGN=(--keychain "$KEYCHAIN" --sign "$(security find-identity -p codesigning "$KEYCHAIN" | awk '/"Undertone"/{print $2; exit}')")
fi
/usr/bin/codesign --force --options runtime "${SIGN[@]}" "$APP/Contents/Frameworks/llama.framework"
RIGHTS=$(mktemp)
cp Resources/Undertone.entitlements "$RIGHTS"
# Without a developer identity macOS cannot tell that the embedded library is ours, so local builds
# have to allow it. Builds signed with SIGN_ID keep the check.
[ -n "${SIGN_ID:-}" ] || /usr/libexec/PlistBuddy -c "Add :com.apple.security.cs.disable-library-validation bool true" "$RIGHTS"
/usr/bin/codesign --force --options runtime --entitlements "$RIGHTS" "${SIGN[@]}" "$APP"
/usr/bin/codesign --verify --strict "$APP"
/usr/bin/codesign -d -r- "$APP" 2>&1 | grep designated
du -sh "$APP"
