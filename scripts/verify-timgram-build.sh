#!/bin/bash
set -euo pipefail

# TIMGRAM: Xcode strips signed Swift modules when embedding helpers a second time.
products="${1:?Pass the Xcode build products directory}"
app="$products/Timgram.app"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = me.scvairy.Timgram.macos
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/XPCServices/CallsMediaHelper.xpc/Contents/Info.plist")" = me.scvairy.Timgram.macos.RemoteVideo
while IFS= read -r -d '' helper; do
    for framework in "$helper"/Contents/Frameworks/*.framework; do
        original="$products/$(basename "$helper")/Contents/Frameworks/$(basename "$framework")"
        if [[ -d "$framework" && ! -e "$framework/Modules" && -d "$original/Modules" ]]; then
            codesign --verify --strict "$original"
            ditto "$original" "$framework"
        fi
    done
done < <(find "$app/Contents" -type d \( -name '*.xpc' -o -name '*.app' \) -print0)
codesign --verify --deep --strict --verbose=1 "$app"
