#!/bin/zsh
set -euo pipefail

LABEL="com.tuxbox.driver"
VIRTUAL_HID_LABEL="com.tuxbox.virtualhid"
/bin/launchctl bootout "gui/$(id -u)/${LABEL}" 2>/dev/null || true
sudo /bin/launchctl bootout "system/${VIRTUAL_HID_LABEL}" 2>/dev/null || true
rm -f "${HOME}/Library/LaunchAgents/${LABEL}.plist"
rm -rf "${HOME}/Applications/TuxBox.app" "${HOME}/Applications/TuxBox Driver.app"
sudo rm -f "/Library/LaunchDaemons/${VIRTUAL_HID_LABEL}.plist"
sudo rm -f "/Library/Application Support/TuxBox/TuxBoxVirtualHIDHelper"
sudo rm -f "/Library/Application Support/TuxBox/virtualhid.sock"
echo "Removed the apps, LaunchAgent, and TuxBox VirtualHID helper. Profiles and Karabiner VirtualHIDDevice were preserved."
