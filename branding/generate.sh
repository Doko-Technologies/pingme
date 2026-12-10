#!/bin/bash
set -euo pipefail

brand="$(cd "$(dirname "$0")" && pwd)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/pingme-brand.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT

master="$brand/pingme-logo.svg"
sed '/<rect /d' "$master" > "$scratch/pingme-mark.svg"

for variant in light dark; do
    case "$variant" in
        light) ink='#231936' ;;
        dark) ink='#F5F3FF' ;;
    esac
    {
        printf '%s\n' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 288 100" role="img" aria-label="PingMe">'
        sed '1d;$d' "$master"
        printf '  <text x="107" y="66" font-family="-apple-system, Helvetica Neue, sans-serif" font-size="48" font-weight="600" fill="%s">PingMe</text>\n' "$ink"
        printf '%s\n' '</svg>'
    } > "$scratch/pingme-wordmark-$variant.svg"
done

{
    printf '%s\n' '<svg xmlns="http://www.w3.org/2000/svg" viewBox="23 12 62 62">'
    sed -n '/<path /,/stroke-linejoin/p' "$master" | sed 's/#FFFFFF/#000000/'
    printf '%s\n' '  <circle cx="75" cy="22" r="7" fill="#000000"/>' '</svg>'
} > "$scratch/pingme-menu.svg"
sed '/<circle /s/fill="#000000"/fill="none" stroke="#000000" stroke-width="3"/' \
    "$scratch/pingme-menu.svg" > "$scratch/pingme-menu-paused.svg"

xcrun --sdk macosx swiftc -module-cache-path "$scratch/module-cache" "$brand/render-svg.swift" -o "$scratch/render-svg"
"$scratch/render-svg" "$master" "$scratch/pingme-logo.png" 1024
"$scratch/render-svg" "$master" "$scratch/PingMe.icns" icns
"$scratch/render-svg" "$scratch/pingme-menu.svg" "$scratch/pingme-menu.png" 36
"$scratch/render-svg" "$scratch/pingme-menu-paused.svg" "$scratch/pingme-menu-paused.png" 36

for asset in pingme-mark.svg pingme-wordmark-{light,dark}.svg pingme-menu{,-paused}.{svg,png} pingme-logo.png PingMe.icns; do
    cp "$scratch/$asset" "$brand/$asset"
done
