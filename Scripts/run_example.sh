#!/bin/zsh
# Builds the example app, installs it on a simulator and takes a screenshot.
# Usage: Scripts/run_example.sh [--no-build] <screenshot-name> [app launch arguments...]
#   e.g. Scripts/run_example.sh epub -AppAutoOpen classical_chinese.epub
set -e
cd "${0:A:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
SIM=${SIM:-BF151BF5-C4FE-4DAC-B620-77890DDB39EE}
BUNDLE=org.readium.oc.example
APP=build/DerivedData/Build/Products/Debug-iphonesimulator/ReadiumOCExample.app

if [[ "$1" != "--no-build" ]]; then
  xcodebuild -workspace Example/ReadiumOCExample.xcworkspace -scheme ReadiumOCExample -configuration Debug \
    -sdk iphonesimulator -destination id=$SIM -derivedDataPath build/DerivedData build 2>&1 \
    | grep -E "error:|warning:|BUILD (SUCCEEDED|FAILED)" | sort -u
else
  shift
fi
NAME=${1:-shot}; shift || true

xcrun simctl boot $SIM 2>/dev/null || true
xcrun simctl bootstatus $SIM -b >/dev/null
xcrun simctl terminate $SIM $BUNDLE 2>/dev/null || true
xcrun simctl install $SIM $APP
xcrun simctl launch $SIM $BUNDLE "$@"
sleep ${WAIT:-5}
mkdir -p build/shots
xcrun simctl io $SIM screenshot build/shots/$NAME.png >/dev/null 2>&1
echo "build/shots/$NAME.png"
