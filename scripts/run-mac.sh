#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
# Sign outside an iCloud/File Provider folder: it can reattach FinderInfo during signing.
CONVOY_STAGE=$(mktemp -d /tmp/last-convoy.XXXXXX)
trap 'rm -rf "$CONVOY_STAGE"' EXIT
CONVOY_APP="$CONVOY_STAGE/Last Convoy.app"
mkdir -p "$CONVOY_APP/Contents/MacOS" "$CONVOY_APP/Contents/Resources"
cp -X macOS/Info.plist "$CONVOY_APP/Contents/Info.plist"
cp -X iOS/Assets.xcassets/AppIcon.appiconset/AppIcon.png "$CONVOY_APP/Contents/Resources/AppIcon.png"
source scripts/toolchain.sh
xcrun swiftc "${CONVOY_SWIFT_FLAGS[@]}" -swift-version 5 -O -parse-as-library \
  Sources/ConvoyCore/*.swift Sources/ConvoyKit/*.swift Sources/ConvoyMac/*.swift \
  -module-name LastConvoy -o "$CONVOY_APP/Contents/MacOS/LastConvoy"
# Finder can attach metadata while the bundle is being built. Clear metadata
# only on this generated app before its ad-hoc development signature.
xattr -cr "$CONVOY_APP"
codesign --force --sign - "$CONVOY_APP"
ditto "$CONVOY_APP" 'build/Last Convoy.app'
if [ "${1:-}" != "--build-only" ]; then
  open 'build/Last Convoy.app'
fi
