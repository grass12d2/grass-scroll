#!/bin/bash
set -euo pipefail

if [ "$#" -ne 1 ]; then
    printf 'Usage: %s /path/to/Grass Scroll.app\n' "$0" >&2
    exit 1
fi

app="$1"
if [ ! -f "$app/Contents/MacOS/Grass Scroll" ]; then
    printf 'Grass Scroll executable not found in %s\n' "$app" >&2
    exit 1
fi

version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
    printf 'Invalid app version: %s\n' "$version" >&2
    exit 1
fi

filename="GrassScroll-v${version}-Xcode.dmg"
work_dir=$(mktemp -d "$PWD/.grassscroll-dmg.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT
payload="$work_dir/payload"
mkdir "$payload"

staged_app="$payload/Grass Scroll.app"
cp -R "$app" "$staged_app"

# Ad hoc signatures whose designated requirement is the bundle ID rather than the code's hash, so
# macOS keeps the Accessibility permission when a later version replaces this one.
sign() {
    local identifier
    identifier=$(/usr/bin/plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist")
    codesign --force --sign - --timestamp=none -r="designated => identifier \"$identifier\"" "$1"
}
# Sign nested code first so the login helper retains its own bundle identifier.
login_helper="$staged_app/Contents/Library/LoginItems/GrassScrollLoginHelper.app"
if [ -d "$login_helper" ]; then
    sign "$login_helper"
fi
sign "$staged_app"
codesign --verify --strict --deep "$staged_app"
ln -s /Applications "$payload/Applications"

size=$(du -sm "$payload" | cut -f1)
hdiutil create -srcfolder "$payload" -volname "Grass Scroll" -fs HFS+ \
    -fsargs "-c c=64,a=16,e=16" -format UDZO -size "$((size + 20))m" -imagekey zlib-level=9 \
    "$work_dir/$filename"

mv -f "$work_dir/$filename" "$PWD/$filename"
printf 'Created %s\n' "$filename"
