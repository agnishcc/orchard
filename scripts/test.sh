#!/usr/bin/env bash
# Run the unit tests on a simulator. Set DESTINATION to use a different one.

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
rm -rf build/Test.xcresult

xcodebuild test \
  -project Orchard.xcodeproj \
  -scheme Orchard \
  -destination "${DESTINATION:-platform=iOS Simulator,name=iPhone 17}" \
  -derivedDataPath DerivedData \
  -resultBundlePath build/Test.xcresult
