#!/usr/bin/env bash
# Archive Orchard and package it as build/Orchard-<version>.ipa.
#
#   scripts/build-ipa.sh <version> [build-number]
#
# The IPA has no Apple signature. It is ad-hoc signed only to embed the
# entitlements (HealthKit, app group) for the tool that signs it to install.

set -euo pipefail

version="${1:?usage: scripts/build-ipa.sh <version> [build-number]}"
build="${2:-1}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "version must look like 1.2.3: $version" >&2; exit 2; }
[[ "$build" =~ ^[0-9]+$ ]] || { echo "build number must be an integer: $build" >&2; exit 2; }

cd "$(dirname "${BASH_SOURCE[0]}")/.."
archive="build/Orchard.xcarchive"
ipa="build/Orchard-$version.ipa"
rm -rf "$archive" build/Payload "$ipa"
mkdir -p build/Payload

xcodebuild archive \
  -project Orchard.xcodeproj \
  -scheme Orchard \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath DerivedData \
  -archivePath "$archive" \
  MARKETING_VERSION="$version" \
  CURRENT_PROJECT_VERSION="$build" \
  CODE_SIGNING_ALLOWED=NO

cp -R "$archive/Products/Applications/Orchard.app" build/Payload/
app="build/Payload/Orchard.app"
if [[ -d "$app/Frameworks" ]]; then
  find "$app/Frameworks" -mindepth 1 -maxdepth 1 -exec codesign --force --sign - {} \;
fi
codesign --force --sign - --entitlements Orchard/Orchard.entitlements "$app"

actual="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Info.plist")"
[[ "$actual" == "$version" ]] || { echo "built version $actual, expected $version" >&2; exit 1; }

(cd build && zip -qry "Orchard-$version.ipa" Payload)
rm -rf build/Payload
echo "$ipa"
