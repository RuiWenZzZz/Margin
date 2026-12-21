#!/bin/zsh
# Build Margin.app (universal: Apple Silicon + Intel).
#   ./build.sh               build and install to ~/Applications (restarts Margin)
#   ./build.sh --no-install  build only, into build/Margin.app
# Needs the Xcode Command Line Tools (xcode-select --install); full Xcode is not required.
set -euo pipefail
cd "$(dirname "$0")"
APP=build/Margin.app
BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" Info.plist)
rm -rf "$APP" build/obj
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/obj
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target $arch-apple-macos13.0 \
    -framework Cocoa -framework WebKit -framework Carbon \
    Sources/main.swift -o build/obj/Margin-$arch
done
lipo -create build/obj/Margin-arm64 build/obj/Margin-x86_64 -output "$APP/Contents/MacOS/Margin"
cp Info.plist "$APP/Contents/"
cp -R web "$APP/Contents/Resources/web"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/" 2>/dev/null || true
# Ad-hoc signature with the designated requirement pinned to the bundle id, so macOS privacy
# permissions (Screen Recording, Automation) survive rebuilds and updates.
codesign --force --deep --sign - --identifier "$BUNDLE_ID" \
  -r="designated => identifier \"$BUNDLE_ID\"" "$APP"
if [[ "${1:-}" != "--no-install" ]]; then
  pkill -x Margin 2>/dev/null || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/Margin.app
  cp -R "$APP" ~/Applications/
  echo "Installed ~/Applications/Margin.app"
fi
