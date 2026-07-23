#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
APPLICATIONS_DIR="${HOME}/Applications"
SUPPORT_DIR="${HOME}/Library/Application Support/TuxBox"
LAUNCH_AGENTS_DIR="${HOME}/Library/LaunchAgents"
LABEL="com.tuxbox.driver"
PLIST="${LAUNCH_AGENTS_DIR}/${LABEL}.plist"
DRIVER_APP="${APPLICATIONS_DIR}/TuxBox Driver.app"
GUI_APP="${APPLICATIONS_DIR}/TuxBox.app"

"${PROJECT_DIR}/Scripts/build-apps.sh"
mkdir -p "${APPLICATIONS_DIR}" "${SUPPORT_DIR}" "${LAUNCH_AGENTS_DIR}"
ditto "${PROJECT_DIR}/dist/TuxBox.app" "${GUI_APP}"
ditto "${PROJECT_DIR}/dist/TuxBox Driver.app" "${DRIVER_APP}"

/usr/bin/plutil -create xml1 "${PLIST}"
/usr/bin/plutil -insert Label -string "${LABEL}" "${PLIST}"
/usr/bin/plutil -insert ProgramArguments -json \
    "[\"${DRIVER_APP}/Contents/MacOS/TuxBoxDriver\"]" "${PLIST}"
/usr/bin/plutil -insert RunAtLoad -bool true "${PLIST}"
/usr/bin/plutil -insert KeepAlive -bool true "${PLIST}"
/usr/bin/plutil -insert ProcessType -string Interactive "${PLIST}"
/usr/bin/plutil -insert StandardOutPath -string "${SUPPORT_DIR}/driver.log" "${PLIST}"
/usr/bin/plutil -insert StandardErrorPath -string "${SUPPORT_DIR}/driver.log" "${PLIST}"

/bin/launchctl bootout "gui/$(id -u)/${LABEL}" 2>/dev/null || true
/bin/launchctl bootstrap "gui/$(id -u)" "${PLIST}"

echo "Installed ${GUI_APP}"
if [[ -x "/Applications/.Karabiner-VirtualHIDDevice-Manager.app/Contents/MacOS/Karabiner-VirtualHIDDevice-Manager" ]]; then
    "/Applications/.Karabiner-VirtualHIDDevice-Manager.app/Contents/MacOS/Karabiner-VirtualHIDDevice-Manager" activate || true
else
    echo "Karabiner VirtualHIDDevice is not installed."
    echo "Download it from https://github.com/pqrs-org/Karabiner-DriverKit-VirtualHIDDevice/releases/latest"
fi
echo "To enable physical modifier behavior, explicitly run:"
echo "  ./Scripts/install-virtualhid-helper.sh"
echo "Grant Bluetooth and Accessibility permission when macOS prompts."
open "${GUI_APP}"
