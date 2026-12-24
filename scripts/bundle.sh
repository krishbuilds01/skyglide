#!/bin/bash
# Builds .build/Skyglide.app and signs it, without installing it.
# --universal: Apple Silicon + Intel in one app. --arm64 / --x86_64: one
# chip only, a smaller download. No flag: this Mac's chip.
set -euo pipefail
cd "$(dirname "$0")/.."

name="Skyglide Signing"
app=.build/Skyglide.app

case "${1:-}" in
    --universal) archs="arm64 x86_64" ;;
    --arm64) archs="arm64" ;;
    --x86_64) archs="x86_64" ;;
    "") archs=$(uname -m) ;;
    *) echo "usage: bundle.sh [--universal|--arm64|--x86_64]" >&2; exit 1 ;;
esac
binaries=()
for arch in $archs; do
    swift build -c release --arch "$arch"
    binaries+=("$(swift build -c release --arch "$arch" --show-bin-path)/Skyglide")
done

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/Skyglide"
cp scripts/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp scripts/Info.plist "$app/Contents/Info.plist"

if security find-identity -p codesigning | grep -q "$name"; then identity="$name"; else identity=-; fi
codesign --force --options runtime --entitlements scripts/Skyglide.entitlements --sign "$identity" "$app"
