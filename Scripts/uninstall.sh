#!/bin/zsh
set -euo pipefail

LABEL="com.tuxbox.driver"
/bin/launchctl bootout "gui/$(id -u)/${LABEL}" 2>/dev/null || true
rm -f "${HOME}/Library/LaunchAgents/${LABEL}.plist"
rm -rf "${HOME}/Applications/TuxBox.app" "${HOME}/Applications/TuxBox Driver.app"
echo "Removed the apps and LaunchAgent. Profiles in ~/.config/tuxbox were preserved."
