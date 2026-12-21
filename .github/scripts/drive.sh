#!/usr/bin/env bash
# drive.sh <device id> <command that writes a screenshot to the path it is given>
# Runs the device test and photographs the device each time the test says SHOT.
set -uo pipefail
device=$1
shift
mkdir -p shots
timeout 1500 flutter drive -d "$device" --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart 2>&1 |
  while IFS= read -r line; do
    printf '%s\n' "$line"
    if [[ $line =~ SHOT\ ([a-z]+) ]]; then "$@" "shots/${BASH_REMATCH[1]}.png" </dev/null || true; fi
  done
exit "${PIPESTATUS[0]}"
