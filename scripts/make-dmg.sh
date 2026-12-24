#!/bin/bash
# Packs a build as a DMG in dist/, for a GitHub release.
#   make-dmg.sh            universal (Apple Silicon + Intel): Skyglide-<version>.dmg
#   make-dmg.sh arm64      Apple Silicon only: Skyglide-<version>-macOS-Apple-Silicon.dmg
#   make-dmg.sh x86_64     Intel only:         Skyglide-<version>-macOS-Intel.dmg
# The universal name stays plain because the in-app updater downloads it.
set -euo pipefail
cd "$(dirname "$0")/.."

arch="${1:-universal}"
case "$arch" in
    universal) suffix="" ;;
    arm64) suffix="-macOS-Apple-Silicon" ;;
    x86_64) suffix="-macOS-Intel" ;;
    *) echo "usage: make-dmg.sh [universal|arm64|x86_64]" >&2; exit 1 ;;
esac

scripts/bundle.sh "--$arch"

version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" scripts/Info.plist)
dmg=dist/Skyglide-$version$suffix.dmg
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mv .build/Skyglide.app "$work/"
ln -s /Applications "$work/Applications"
mkdir -p dist
hdiutil create -quiet -ov -volname Skyglide -srcfolder "$work" -fs HFS+ -format UDZO "$dmg"
echo "Wrote $dmg"
shasum -a 256 "$dmg"
