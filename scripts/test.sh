#!/bin/bash
# Runs every test on the iOS simulator in one xcodebuild run: package suites, app acceptance and screen snapshots.
# Tests run in parallel and (for Swift Testing) in random order, with code coverage on.
#   scripts/test.sh                       # all
#   DESTINATION='platform=iOS Simulator,name=iPhone 17 Pro' scripts/test.sh
set -euo pipefail
cd "$(dirname "$0")/.."

DESTINATION="${DESTINATION:-platform=iOS Simulator,name=iPhone 17}"
SPM_DIR="build/spm"          # resolved packages (cached in CI)
mkdir -p build

# One run builds the package for iOS once: the app's scheme also lists the package's test targets.
xcodebuild test \
  -project App/GroceryApp.xcodeproj \
  -scheme GroceryApp \
  -destination "$DESTINATION" \
  -derivedDataPath build/app \
  -clonedSourcePackagesDirPath "$SPM_DIR" \
  -parallel-testing-enabled YES \
  -enableCodeCoverage YES \
  -resultBundlePath "build/Tests-$(date +%s).xcresult"
