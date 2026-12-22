#!/bin/zsh
# Build Margin.app (universal: Apple Silicon + Intel).
#   ./build.sh               build and install to ~/Applications, or to /Applications if Margin is there
#   ./build.sh --no-install  build only, into build/Margin.app
#   ./build.sh --preview     install as "Margin Preview", next to the Margin you use and apart from it
# Needs the Xcode Command Line Tools (xcode-select --install); full Xcode is not required.
set -euo pipefail
cd "$(dirname "$0")"
APP=build/Margin.app
BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" Info.plist)
PREVIEW=0
if [[ "${1:-}" == "--preview" ]]; then PREVIEW=1; APP="build/Margin Preview.app"; BUNDLE_ID=local.margin.preview; fi
rm -rf "$APP" build/obj
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/obj
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target $arch-apple-macos13.0 \
    -framework Cocoa -framework WebKit -framework Carbon \
    Sources/*.swift -o build/obj/Margin-$arch
done
lipo -create build/obj/Margin-arm64 build/obj/Margin-x86_64 -output "$APP/Contents/MacOS/Margin"
cp Info.plist "$APP/Contents/"
if (( PREVIEW )); then
  for key in CFBundleName CFBundleDisplayName; do
    /usr/libexec/PlistBuddy -c "Set :$key Margin Preview" "$APP/Contents/Info.plist"
  done
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP/Contents/Info.plist"
fi
cp Margin.icns "$APP/Contents/Resources/"
cp -R web "$APP/Contents/Resources/web"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/" 2>/dev/null || true
# Ad-hoc signature with the designated requirement pinned to the bundle id, so macOS privacy
# permissions (Screen Recording, Automation) survive rebuilds and updates.
codesign --force --deep --sign - --identifier "$BUNDLE_ID" \
  -r="designated => identifier \"$BUNDLE_ID\"" "$APP"
if (( PREVIEW )); then
  pkill -f "Margin Preview.app/Contents/MacOS/Margin" 2>/dev/null || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/"Margin Preview.app"
  cp -R "$APP" ~/Applications/
  echo "Installed ~/Applications/Margin Preview.app"
elif [[ "${1:-}" != "--no-install" ]]; then
  pkill -x Margin 2>/dev/null || true
  # Update Margin where it already is, so there is never a second copy.
  DEST=~/Applications
  if [[ -d /Applications/Margin.app ]]; then DEST=/Applications; fi
  mkdir -p "$DEST"
  rm -rf "$DEST/Margin.app"
  cp -R "$APP" "$DEST/"
  touch "$DEST/Margin.app"   # makes Finder notice a changed icon
  echo "Installed $DEST/Margin.app"
fi
