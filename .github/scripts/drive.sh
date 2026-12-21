#!/usr/bin/env bash
# drive.sh <device id> <command that writes a screenshot to the path it is given>
# Runs the device test and photographs the device each time the test says SHOT.
set -uo pipefail
device=$1
shift
mkdir -p shots
flutter drive -d "$device" --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart 2>&1 |
  while IFS= read -r line; do
    printf '%s\n' "$line"
    if [[ $line =~ SHOT\ ([a-z]+) ]]; then "$@" "shots/${BASH_REMATCH[1]}.png" </dev/null || true; fi
  done
result=${PIPESTATUS[0]}
"$@" shots/end.png </dev/null || true

# A small copy of each picture in the log, for readers who can't download files.
for png in shots/*.png; do
  jpg=$(mktemp).jpg
  if command -v sips > /dev/null; then
    sips -Z 1100 -s format jpeg -s formatOptions 70 "$png" --out "$jpg" > /dev/null
  else
    convert "$png" -resize 1100x1100 -quality 70 "$jpg"
  fi
  echo "::group::picture $(basename "$png" .png)"
  base64 < "$jpg" | tr -d '\n' | fold -w 4000
  echo
  echo "::endgroup::"
done
exit "$result"
