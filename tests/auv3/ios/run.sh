#!/bin/sh
# Run each UIKit test in its own application on a booted iOS simulator.
set -eu
source_dir=$(cd "$(dirname "$0")" && pwd)
build=${BUILD_DIR:-build/auv3-simulator}
device=${1:-booted}
cmake -S "$source_dir" -B "$build" -G Xcode -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_OSX_SYSROOT=iphonesimulator -DCMAKE_OSX_ARCHITECTURES="$(uname -m)" -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
    -DCLAP_SDK_ROOT="${CLAP_SDK_ROOT:?Set CLAP_SDK_ROOT to a CLAP SDK checkout}"
for source in "$source_dir"/*.mm; do
    name=$(basename "$source" .mm)
    id="org.clap-wrapper.tests.$name"
    cmake --build "$build" --config Release --target "$name"
    xcrun simctl install "$device" "$build/Release-iphonesimulator/$name.app"
    xcrun simctl launch --console "$device" "$id" >"$build/$name.log" 2>&1 || {
        cat "$build/$name.log"
        exit 1
    }
    cat "$build/$name.log"
    grep -q '^PASS' "$build/$name.log"
    xcrun simctl uninstall "$device" "$id"
done
