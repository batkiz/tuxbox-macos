#!/bin/zsh
set -euo pipefail

cd "$(dirname "$0")/.."
./Scripts/build-apps.sh
mkdir -p "$HOME/Applications"
app="$HOME/Applications/TuxBox.app"
ditto "dist/TuxBox.app" "$app"
codesign --verify --strict --deep "$app"
echo "Installed $app. Enable Accessibility and select Launch at login from the TuxBox menu."
open "$app"
