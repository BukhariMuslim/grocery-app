#!/bin/bash
# Prints line coverage per module from the newest package test run (run scripts/test.sh first).
# Read it to find important code with no test at all, not to chase a number.
set -euo pipefail
cd "$(dirname "$0")/.."

RESULT=$(ls -td build/PackageTests-*.xcresult 2>/dev/null | head -1)
if [ -z "$RESULT" ]; then
  echo "No test results yet: run scripts/test.sh first." >&2
  exit 1
fi
xcrun xccov view --report --only-targets "$RESULT"
