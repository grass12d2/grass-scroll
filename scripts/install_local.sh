#!/bin/bash
# Builds Grass Scroll, signs it for this Mac and installs it in /Applications.
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
build_dir="$project_dir/build/universal"
app_name="Grass Scroll.app"
destination="/Applications/$app_name"

bash "$project_dir/scripts/build_universal.sh" CODE_SIGNING_ALLOWED=NO >/dev/null
app="$build_dir/$app_name"

# Without a Developer ID, sign ad hoc. The designated requirement names the bundle ID rather than the
# code's hash, so the Accessibility permission stays granted when the app is rebuilt.
sign() {
    local identifier
    identifier=$(/usr/bin/plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist")
    codesign --force --sign - --timestamp=none -r="designated => identifier \"$identifier\"" "$1"
}
sign "$app/Contents/Library/LoginItems/GrassScrollLoginHelper.app"
sign "$app"
codesign --verify --strict --deep "$app"

osascript -e 'tell application id "com.grassscroll.app" to quit' 2>/dev/null || true
while pgrep -xq "Grass Scroll"; do sleep 0.2; done
rm -rf "$destination"
ditto "$app" "$destination"
open "$destination"
printf 'Installed %s\n' "$destination"
