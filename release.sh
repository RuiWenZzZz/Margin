#!/bin/zsh
# Package a release: builds the universal app and zips it into dist/.
# Then upload the zip to a new GitHub release, e.g. with the gh CLI:
#   gh release create v0.1.0 dist/Margin-0.1.0.zip --title "Margin 0.1.0" --notes-file CHANGELOG.md
set -euo pipefail
cd "$(dirname "$0")"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)
./build.sh --no-install
mkdir -p dist
ZIP="dist/Margin-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent build/Margin.app "$ZIP"
echo "Built $ZIP"
shasum -a 256 "$ZIP"
