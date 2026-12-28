#!/usr/bin/env bash
# The iOS 16.4 simulator, the closest one to the phone's iOS 16.0.
set -uo pipefail
xcodebuild -version; xcrun simctl list runtimes | tail -n +2
if ! xcrun simctl list runtimes | grep -q 'iOS 16.4'; then
  mkdir -p "$RUNNER_TEMP/rt"; time xcodebuild -downloadPlatform iOS -exportPath "$RUNNER_TEMP/rt" -buildVersion 20E247 2>&1 | tail -3
  ls -la "$RUNNER_TEMP/rt" || true; D="$(find "$RUNNER_TEMP/rt" -name '*.dmg' | head -1)"
  if xcrun simctl list runtimes | grep -q "iOS 16.4"; then :; elif [ -n "$D" ]; then time xcrun simctl runtime add "$D"; else which xcodes && sudo xcodes runtimes install 'iOS 16.4' 2>&1 | tail -5; fi
fi
for i in $(seq 1 30); do xcrun simctl list runtimes | grep -q 'iOS 16.4' && break; sleep 5; done; xcrun simctl list runtimes | tail -n +2
