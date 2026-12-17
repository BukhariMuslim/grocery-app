#!/bin/bash
# Runs every test: the package suites, then the app's acceptance and screen snapshot tests.
# Tests run in parallel and (for Swift Testing) in random order, with code coverage on.
#   scripts/test.sh                       # all
#   DESTINATION='platform=iOS Simulator,name=iPhone 17 Pro' scripts/test.sh
set -euo pipefail
cd "$(dirname "$0")/.."

DESTINATION="${DESTINATION:-platform=iOS Simulator,name=iPhone 17}"
SPM_DIR="build/spm"          # resolved packages, shared by both runs (and cached in CI)
mkdir -p build
status=0

# Run both suites even if the first fails, so one run reports everything; fail at the end.
xcodebuild test \
  -scheme GroceryKit-Package \
  -destination "$DESTINATION" \
  -derivedDataPath build/dd \
  -clonedSourcePackagesDirPath "$SPM_DIR" \
  -parallel-testing-enabled YES \
  -enableCodeCoverage YES \
  -resultBundlePath "build/PackageTests-$(date +%s).xcresult" || status=1

xcodebuild test \
  -project App/GroceryApp.xcodeproj \
  -scheme GroceryApp \
  -destination "$DESTINATION" \
  -derivedDataPath build/app \
  -clonedSourcePackagesDirPath "$SPM_DIR" \
  -parallel-testing-enabled YES \
  -enableCodeCoverage YES \
  -resultBundlePath "build/AppTests-$(date +%s).xcresult" || status=1

exit $status
