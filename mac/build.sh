#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")/.." && pwd)"
build_dir="$project/dist"
mkdir -p "$build_dir"

staging="$(mktemp -d "$build_dir/.pingme.XXXXXXXX")"
trap 'rm -rf "$staging"' EXIT

app="$staging/PingMe.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$project/mac/Info.plist" "$app/Contents/Info.plist"
cp "$project/rules.json" "$app/Contents/Resources/rules.json"
for asset in PingMe.icns pingme-logo.png pingme-menu.png pingme-menu-paused.png; do
    cp "$project/branding/$asset" "$app/Contents/Resources/$asset"
done

swift_build=(xcrun swift build --build-system native --package-path "$project" --scratch-path "$build_dir/swift-build" -c release --product PingMe)
"${swift_build[@]}"
bin_dir="$("${swift_build[@]}" --show-bin-path)"
cp "$bin_dir/PingMe" "$app/Contents/MacOS/PingMe"

codesign --force --sign "${PINGME_CODESIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"

if [[ -e "$build_dir/PingMe.app" ]]; then
    mv "$build_dir/PingMe.app" "$staging/previous.app"
fi
if ! mv "$app" "$build_dir/PingMe.app"; then
    if [[ -e "$staging/previous.app" ]] && ! mv "$staging/previous.app" "$build_dir/PingMe.app"; then
        trap - EXIT
        printf 'Previous app preserved at %s\n' "$staging/previous.app" >&2
    fi
    exit 1
fi
printf 'Built %s\n' "$build_dir/PingMe.app"
