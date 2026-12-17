#!/bin/bash
# Repeats one test (or suite) until it fails, to flush out flakiness before merging.
#   scripts/flaky.sh FeatureTests/SearchModelTests
#   scripts/flaky.sh FeatureTests/SearchModelTests 100
set -euo pipefail
cd "$(dirname "$0")/.."

TEST="${1:?usage: scripts/flaky.sh <Target/Suite[/test]> [iterations]}"
ITERATIONS="${2:-50}"

xcodebuild test \
  -scheme GroceryKit-Package \
  -destination "${DESTINATION:-platform=iOS Simulator,name=iPhone 17}" \
  -derivedDataPath build/dd \
  -only-testing:"$TEST" \
  -test-iterations "$ITERATIONS" \
  -run-tests-until-failure
