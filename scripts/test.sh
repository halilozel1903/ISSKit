#!/usr/bin/env bash
# Runs the package tests on a simulator.
# Usage: scripts/test.sh iOS|tvOS
set -euo pipefail

# A simulator call can hang on a fresh runner. Every simctl call gets a time limit and is tried again when it runs out,
# and a boot that never finishes is retried once from a clean shutdown.
limit() { perl -e 'alarm shift; exec @ARGV or die "$!"' "$@"; }
xcrun() {
  if [ "${1:-}" != simctl ]; then command xcrun "$@"; return; fi
  if [ "${2:-}" != bootstatus ]; then
    local attempt status=0
    for attempt in 1 2 3; do
      status=0
      limit 180 /usr/bin/xcrun "$@" || status=$?
      [ "$status" -eq 142 ] || return "$status" # 142: stopped by the time limit
      echo "$(date +%T) no answer to: simctl ${*:2}" >&2
    done
    return "$status"
  fi
  echo "$(date +%T) waiting for the simulator to boot" >&2
  limit 420 /usr/bin/xcrun "$@" && return
  echo "$(date +%T) the simulator did not boot in time, starting it again" >&2
  limit 60 /usr/bin/xcrun simctl shutdown "$3" || true
  limit 420 /usr/bin/xcrun "$@"
}

PLATFORM="$1"
case "$PLATFORM" in
  iOS) FAMILY="^iPhone" ;;
  tvOS) FAMILY="^Apple TV" ;;
  *) echo "Unknown platform $PLATFORM (use iOS or tvOS)" >&2; exit 1 ;;
esac

newest_runtime() {
  xcrun simctl list runtimes available -j | jq -r --arg platform "$PLATFORM" '
    [.runtimes[] | select(.identifier | test($platform))]
    | sort_by(.version | split(".") | map(tonumber)) | last | .identifier // empty'
}

if [ -z "$(newest_runtime)" ]; then
  echo "No $PLATFORM simulator runtime installed, downloading one"
  xcodebuild -downloadPlatform "$PLATFORM"
fi

UDID=$(xcrun simctl list devices available -j | jq -r --arg platform "$PLATFORM" --arg family "$FAMILY" '
  [.devices | to_entries | sort_by(.key) | reverse | .[]
   | select(.key | test($platform)) | .value[] | select(.name | test($family))]
  | .[0].udid // empty')
if [ -z "$UDID" ]; then
  RUNTIME=$(newest_runtime)
  TYPE=$(xcrun simctl list devicetypes -j | jq -r --arg family "$FAMILY" '
    [.devicetypes[] | select(.name | test($family))] | last | .identifier // empty')
  echo "Creating a $PLATFORM simulator ($TYPE, $RUNTIME)"
  UDID=$(xcrun simctl create "Tests $PLATFORM" "$TYPE" "$RUNTIME")
fi
echo "Testing on $PLATFORM simulator $UDID"

# A package with one library product gets a scheme named after it; with several, Xcode adds
# ISSKit-Package. Use whichever exists.
SCHEME=$(xcodebuild -list -json 2>/dev/null | jq -r '
  (.workspace.schemes // .project.schemes // [])
  | (map(select(. == "ISSKit-Package")) + map(select(. == "ISSKit"))) | .[0] // "ISSKit"')
echo "Using scheme $SCHEME"

xcodebuild test \
  -scheme "$SCHEME" \
  -destination "id=$UDID" \
  -derivedDataPath build/test-$PLATFORM \
  CODE_SIGNING_ALLOWED=NO
