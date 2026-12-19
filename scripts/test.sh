#!/bin/bash
# Runs every test on the iOS simulator (all tests live in the package), then builds the app target.
# Tests run in parallel and (for Swift Testing) in random order, with code coverage on.
#   scripts/test.sh                       # all
#   DESTINATION='platform=iOS Simulator,name=iPhone 17 Pro' scripts/test.sh
set -euo pipefail
cd "$(dirname "$0")/.."

DESTINATION="${DESTINATION:-platform=iOS Simulator,name=iPhone 17}"
SPM_DIR="build/spm"          # resolved packages (cached in CI)
DERIVED="build/dd"           # shared, so the app build reuses the package build
mkdir -p build
status=0
PACKAGE_RESULT="build/PackageTests-$(date +%s).xcresult"

# Prints each failed test with its message, so a CI log says why without downloading the result bundle.
print_failures() {
  xcrun xcresulttool get test-results summary --path "$1" | python3 -c '
import json, sys
failures = json.load(sys.stdin).get("testFailures", [])
print("\n%d failed test(s):" % len(failures))
for f in failures:
    print("\n✘ %s %s\n  %s" % (f.get("targetName", ""), f.get("testName", ""), f.get("failureText", "")))
' || echo "Couldn't read failures from $1"
}

# Early checkpoints have no tests or no app yet; run what exists.
if [ ! -d Tests ]; then
  echo "No test targets yet."
else
# Build the app even if tests fail, so one run reports everything; fail at the end.
# Xcode names the package's scheme GroceryKit-Package when it has several products, GroceryKit when it has one.
SCHEME=GroceryKit-Package
grep -q 'library(name: "FakeGroceryAPI"' Package.swift || SCHEME=GroceryKit
xcodebuild test \
  -scheme "$SCHEME" \
  -destination "$DESTINATION" \
  -derivedDataPath "$DERIVED" \
  -clonedSourcePackagesDirPath "$SPM_DIR" \
  -parallel-testing-enabled YES \
  -enableCodeCoverage YES \
  -resultBundlePath "$PACKAGE_RESULT" || { status=1; print_failures "$PACKAGE_RESULT"; }
fi

if [ ! -d App ]; then
  echo "No app target yet."
else
xcodebuild build \
  -project App/GroceryApp.xcodeproj \
  -scheme GroceryApp \
  -destination "$DESTINATION" \
  -derivedDataPath "$DERIVED" \
  -clonedSourcePackagesDirPath "$SPM_DIR" || status=1
fi

exit $status
