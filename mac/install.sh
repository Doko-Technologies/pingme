#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")/.." && pwd)"
source_app="$project/dist/PingMe.app"
applications="/Applications"
destination="$applications/PingMe.app"

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

require_quit() {
    local status
    if /usr/bin/pgrep -x PingMe >/dev/null; then
        fail "PingMe is running. Quit it with Command+Q or Quit PingMe in the menu bar, then rerun the installer."
    else
        status=$?
        [[ "$status" -eq 1 ]] || fail "Could not check whether PingMe is running."
    fi
}

[[ -d "$source_app" ]] || fail "Build PingMe first with ./mac/build.sh."
require_quit

replace=false
if [[ -e "$destination" || -L "$destination" ]]; then
    [[ -d "$destination" && ! -L "$destination" ]] || fail "Unexpected item at $destination. Move it before installing."
    existing_id="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$destination/Contents/Info.plist" 2>/dev/null)" ||
        fail "Could not identify the application at $destination."
    [[ "$existing_id" == com.pingme.mac ]] || fail "The application at $destination has a different bundle identifier."
    printf 'Replace %s? [y/N] ' "$destination"
    if ! read -r answer || [[ "$answer" != [yY] && "$answer" != [yY][eE][sS] ]]; then
        printf 'Installation canceled.\n'
        exit 0
    fi
    replace=true
fi

if ! staging="$(mktemp -d "$applications/.pingme-install.XXXXXXXX")"; then
    fail "Cannot write to $applications. Ask an administrator or drag the built PingMe.app into Applications in Finder."
fi
backup="$staging/previous.app"
cleanup() {
    if [[ -e "$backup" && ! -e "$destination" && ! -L "$destination" ]]; then
        if ! mv "$backup" "$destination"; then
            printf 'Previous PingMe installation preserved at %s\n' "$backup" >&2
            return
        fi
    fi
    rm -rf "$staging"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

/usr/bin/ditto "$source_app" "$staging/PingMe.app"
/usr/bin/codesign --verify --strict "$staging/PingMe.app"
require_quit
if "$replace"; then
    mv "$destination" "$backup"
else
    [[ ! -e "$destination" && ! -L "$destination" ]] ||
        fail "An installation appeared at $destination. Rerun the installer to confirm replacement."
fi
mv "$staging/PingMe.app" "$destination"

printf 'Installed %s\n' "$destination"
printf 'Launch from Finder → Applications or run: open "%s"\n' "$destination"
