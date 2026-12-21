#!/bin/zsh
# Package a release: builds the universal app and zips it into dist/.
# At the end it prints the command that publishes the zip as a GitHub release (needs the gh CLI).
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
echo
echo "To publish it:"
echo "  gh release create v$VERSION $ZIP --title \"Margin $VERSION\" --notes \"See CHANGELOG.md\""
