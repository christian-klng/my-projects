#!/bin/bash
# Builds the app and packs it into build/My-Projects-<version>.dmg.
# Usage: scripts/package.sh [version]
#
# Without a version it uses the one from the Xcode project.
#
# Signs ad hoc by default. Set SIGNING_IDENTITY to sign with a Developer ID certificate, and also
# APPLE_ID, APPLE_TEAM_ID and APPLE_APP_PASSWORD to notarize the DMG.
set -euo pipefail

cd "$(dirname "$0")/.."
version="${1:-$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' MyProjects.xcodeproj/project.pbxproj | head -1)}"
identity="${SIGNING_IDENTITY:-}"
# The Command Line Tools alone cannot build the app.
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == */CommandLineTools ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

build="$PWD/build"
app="$build/DerivedData/Build/Products/Release/My Projects.app"
dmg="$build/My-Projects-$version.dmg"

xcodebuild -quiet \
  -project MyProjects.xcodeproj -scheme MyProjects -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$build/DerivedData" \
  MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$(git rev-list --count HEAD)" \
  build

if [[ -n "$identity" ]]; then
  codesign --force --options runtime --timestamp --sign "$identity" "$app"
fi
codesign --verify --strict "$app"

staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
ditto "$app" "$staging/My Projects.app"
# macOS would list this copy next to the installed app.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$app" || true
rm -rf "$app"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -ov -volname "My Projects" -srcfolder "$staging" -format UDZO "$dmg"

if [[ -n "$identity" ]]; then
  codesign --timestamp --sign "$identity" "$dmg"
  if [[ -n "${APPLE_ID:-}" ]]; then
    xcrun notarytool submit "$dmg" --wait \
      --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD"
    xcrun stapler staple "$dmg"
  fi
fi

echo "$dmg"
