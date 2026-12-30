#!/usr/bin/env bash
# Run the unit tests on an iPhone simulator.
#
#   scripts/test.sh          build, then test
#   scripts/test.sh build    build only, and start booting the simulator
#   scripts/test.sh test     test the last build
#
# SIMULATOR picks the device (default "iPhone 17"). SIMULATOR_OS picks the iOS
# version, such as 27.2 (default: the newest installed).

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
phase="${1:-all}"
case "$phase" in
  all|build|test) ;;
  *) echo "usage: scripts/test.sh [build|test]" >&2; exit 2 ;;
esac

udid="$(xcrun simctl list devices available --json | python3 -c '
import json, sys
name, version = sys.argv[1], sys.argv[2]
prefix = "com.apple.CoreSimulator.SimRuntime.iOS-"
found = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if not runtime.startswith(prefix):
        continue
    numbers = runtime[len(prefix):].split("-")
    if version and numbers != version.split("."):
        continue
    found += [([int(n) for n in numbers], d["udid"]) for d in devices if d["name"] == name]
if not found:
    sys.exit(f"No available simulator: {name} {version}".rstrip())
print(max(found)[1])
' "${SIMULATOR:-iPhone 17}" "${SIMULATOR_OS:-}")"

run() {
  xcodebuild "$@" \
    -project Orchard.xcodeproj \
    -scheme Orchard \
    -destination "platform=iOS Simulator,id=$udid" \
    -derivedDataPath DerivedData
}

if [[ "$phase" != test ]]; then
  # Boots while the build runs. It may already be booted.
  xcrun simctl boot "$udid" 2>/dev/null || true
  run build-for-testing
fi

if [[ "$phase" != build ]]; then
  # Launching the app before the simulator is ready fails with "No such process".
  xcrun simctl bootstatus "$udid" -b
  mkdir -p build
  rm -rf build/Test.xcresult
  # One simulator: parallel clones would each have to boot first.
  run test-without-building -parallel-testing-enabled NO -resultBundlePath build/Test.xcresult
  # xcodebuild can report success when the app never launched, so count the tests.
  xcrun xcresulttool get test-results summary --path build/Test.xcresult --compact | python3 -c '
import json, sys
summary = json.load(sys.stdin)
passed, failed, skipped = (summary.get(k, 0) for k in ("passedTests", "failedTests", "skippedTests"))
print(f"Tests: {passed} passed, {failed} failed, {skipped} skipped")
if failed or not passed:
    sys.exit("No tests passed" if not passed else "Some tests failed")
'
fi
