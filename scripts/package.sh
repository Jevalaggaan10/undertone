#!/bin/bash
# Builds release/Undertone.dmg and its checksum, ready to attach to a GitHub release.
# Set SIGN_ID to a Developer ID to sign it for distribution.
set -euo pipefail
cd "$(dirname "$0")/.."
export BUILD_DIR="${BUILD_DIR:-/private/tmp/undertone-build}"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
./scripts/build-app.sh "$WORK/image"
# Nothing about the person who built it may ship.
if grep -raqF -e "$HOME" -e "/Users/$(id -un)" "$WORK/image/Undertone.app"; then
  echo "The app contains your home folder's path. Not packaging it." >&2
  exit 1
fi
ln -s /Applications "$WORK/image/Applications"
mkdir -p release
rm -f release/Undertone.dmg release/Undertone.dmg.sha256
hdiutil create -quiet -volname Undertone -srcfolder "$WORK/image" -format UDZO -fs HFS+ release/Undertone.dmg
(cd release && shasum -a 256 Undertone.dmg | tee Undertone.dmg.sha256)
