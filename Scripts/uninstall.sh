#!/bin/zsh
set -euo pipefail

app="$HOME/Applications/TuxBox.app"
if [[ -d "$app" ]]; then
    if [[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" != com.tuxbox.macos ]]; then
        echo "Unrecognized application at $app" >&2
        exit 1
    fi
    if pgrep -x TuxBoxApp >/dev/null; then
        echo "Disable Launch at login and quit TuxBox from the menu bar first." >&2
        exit 1
    fi
    rm -rf "$app"
fi
echo "Removed TuxBox. Profiles and backups are preserved in ~/.config/tuxbox."
