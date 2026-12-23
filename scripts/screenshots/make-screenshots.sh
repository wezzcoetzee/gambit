#!/bin/zsh
# Takes the App Store screenshots into docs/screenshots/{iphone,ipad}.
#
# It builds the app with a UI test (StoreShots.swift) in a throwaway Xcode project, runs it on two
# simulators it creates for the purpose (iPhone 6.9" and iPad 13", the sizes App Store Connect
# asks for), with the status bar set to 9:41, full signal and a full battery, then deletes the
# simulators.
set -eu
HERE=${0:A:h}
ROOT=${HERE:h:h}
OUT=$ROOT/docs/screenshots
WORK=$(mktemp -d -t openings-shots)
RUNTIME=$(xcrun simctl list runtimes | grep -o 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9-]*' | tail -1)

IPHONE=$(xcrun simctl create "Openings Shots iPhone" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max $RUNTIME)
IPAD=$(xcrun simctl create "Openings Shots iPad" com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB $RUNTIME)
cleanup() {
  xcrun simctl shutdown $IPHONE $IPAD 2>/dev/null || true
  xcrun simctl delete $IPHONE $IPAD
  rm -rf $WORK
}
trap cleanup EXIT

cat > $WORK/project.yml <<EOF
name: Shots
include:
  - path: $ROOT/project.yml
    relativePaths: true
targets:
  StoreShots:
    type: bundle.ui-testing
    platform: iOS
    deploymentTarget: "17.0"
    sources: [$HERE/StoreShots.swift]
    dependencies:
      - target: Openings
      - package: OpeningKit
    settings:
      base:
        GENERATE_INFOPLIST_FILE: YES
        SWIFT_VERSION: "6.0"
        PRODUCT_BUNDLE_IDENTIFIER: app.openings.storeshots
schemes:
  Shots:
    build:
      targets:
        Openings: all
        StoreShots: [test]
    test:
      targets: [StoreShots]
EOF
(cd $WORK && xcodegen generate --quiet)

# A new simulator takes minutes to boot the first time, so it does that during the build.
xcrun simctl boot $IPHONE
xcrun simctl boot $IPAD

echo "Building…"
xcodebuild build-for-testing -project $WORK/Shots.xcodeproj -scheme Shots -destination "id=$IPHONE" \
  -derivedDataPath $WORK/dd -quiet

capture() {
  local SIM=$1 DEVICE=$2
  xcrun simctl bootstatus $SIM >/dev/null
  xcrun simctl status_bar $SIM override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
  rm -rf $OUT/$DEVICE
  TEST_RUNNER_SHOTS_DIR=$OUT/$DEVICE xcodebuild test-without-building -project $WORK/Shots.xcodeproj \
    -scheme Shots -destination "id=$SIM" -derivedDataPath $WORK/dd -resultBundlePath $WORK/$DEVICE.xcresult -quiet
}
echo "Capturing iPhone and iPad…"
capture $IPHONE iphone & PHONE_JOB=$!
capture $IPAD ipad & PAD_JOB=$!
wait $PHONE_JOB
wait $PAD_JOB

# The screen is captured in the iPad's native portrait orientation; turn the landscape shots upright.
for f in $OUT/ipad/*.png; do sips -r 270 $f >/dev/null; done
ls $OUT/*/*.png
