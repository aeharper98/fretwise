#!/bin/bash
# Takes the App Store screenshots in an iPhone simulator. Builds the app for the simulator, then
# launches it once per screen with launch arguments (see AppModel.readScreenshotArguments): a fixed
# place, a fixed saying for the hour and the screen to open, so the shots come out the same each time.
#   porchtalk/tools/screenshots.sh OUTDIR      (run on macOS from the repo root, after xcodegen)
set -euo pipefail
OUT="$1"; mkdir -p "$OUT"
WORK="${RUNNER_TEMP:-/tmp}/porchtalk-sim"
DEVTYPE=$(xcrun simctl list devicetypes | grep -oE "iPhone [0-9]+ Pro Max" | sort -t' ' -k2 -n | tail -1)
RUNTIME=$(xcrun simctl list runtimes available | grep -oE "com\.apple\.CoreSimulator\.SimRuntime\.iOS-[0-9-]+" | sort -V | tail -1)
[ -n "$DEVTYPE" ] && [ -n "$RUNTIME" ] || { echo "::error::No iPhone Pro Max simulator"; xcrun simctl list devicetypes; exit 1; }
echo "Simulator: $DEVTYPE on $RUNTIME"
UDID=$(xcrun simctl create porchtalk-shots "$DEVTYPE" "$RUNTIME")
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcodebuild -project porchtalk/PorchTalk.xcodeproj -scheme PorchTalk -configuration Release \
  -destination "id=$UDID" -derivedDataPath "$WORK" CODE_SIGNING_ALLOWED=NO build -quiet
APP=$(find "$WORK/Build/Products" -maxdepth 2 -name PorchTalk.app | head -1)
xcrun simctl install "$UDID" "$APP"
xcrun simctl ui "$UDID" appearance light
xcrun simctl status_bar "$UDID" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
ID=com.aeharper98.porchtalk
PLACE="Knoxville, Tennessee|appalachia,south"
shot() {   # file name, then launch arguments
  local name="$1"; shift
  xcrun simctl terminate "$UDID" "$ID" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$ID" "$@" >/dev/null
  sleep 5
  xcrun simctl io "$UDID" screenshot --type=png "$OUT/$name.png" >/dev/null
  echo "took $name"
}
WORD="${PORCHTALK_SHOT_WORD:-w-holler}"
shot 1-lock-screen -place "$PLACE" -lock creek-dont-rise
shot 2-here -place "$PLACE" -now creek-dont-rise -saved "creek-dont-rise,above-your-raisin"
shot 3-saying -place "$PLACE" -open creek-dont-rise
shot 4-word -place "$PLACE" -open "$WORD"
shot 5-explore -place "$PLACE" -tab explore
shot 6-region -place "$PLACE" -region louisiana
xcrun simctl shutdown "$UDID" || true
xcrun simctl delete "$UDID" || true
ls -la "$OUT"
