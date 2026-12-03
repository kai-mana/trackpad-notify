#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="build/Trackpad Notify.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers"
cp Info.plist "$app/Contents/"
mkdir -p "$app/Contents/Resources"
cp LICENSE "$app/Contents/Resources/LICENSE"
for arch in arm64 x86_64; do
    mkdir -p "build/$arch"
    swiftc -O -target "$arch-apple-macos26.0" -parse-as-library Sources/CodexHook.swift -o "build/$arch/CodexHook"
    swiftc -O -target "$arch-apple-macos26.0" -parse-as-library Sources/HapticPattern.swift Sources/Tap.swift Sources/WatchContact.swift Sources/ContactFrames.swift -o "build/$arch/TrackpadTap"
    swiftc -O -target "$arch-apple-macos26.0" Sources/HapticPattern.swift Sources/PatternPicker.swift Sources/HapticsExplorer.swift Sources/StatusIcon.swift Sources/ContactMonitor.swift Sources/TapQueue.swift Sources/DeliveryStore.swift Sources/CodexEvents.swift Sources/Zulip.swift Sources/main.swift -o "build/$arch/TrackpadNotify"
done
lipo -create build/{arm64,x86_64}/CodexHook -output "$app/Contents/Helpers/CodexHook"
lipo -create build/{arm64,x86_64}/TrackpadTap -output "$app/Contents/Helpers/TrackpadTap"
lipo -create build/{arm64,x86_64}/TrackpadNotify -output "$app/Contents/MacOS/TrackpadNotify"
identity="${SIGN_IDENTITY:--}"
sign_args=(--force --options runtime --sign "$identity")
if [[ "$identity" != "-" ]]; then sign_args+=(--timestamp); fi
for target in "$app/Contents/Helpers/CodexHook" "$app/Contents/Helpers/TrackpadTap" "$app"; do
    codesign "${sign_args[@]}" "$target"
done
codesign --verify --strict --deep "$app"
ditto -c -k --keepParent --sequesterRsrc "$app" "build/Trackpad-Notify.zip"
