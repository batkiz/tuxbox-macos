#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
LABEL="com.tuxbox.virtualhid"
SUPPORT_DIR="/Library/Application Support/TuxBox"
PLIST="/Library/LaunchDaemons/${LABEL}.plist"
INSTALL_UID="$(id -u)"

if [[ "${1:-}" != "--yes" ]]; then
    echo "This installs a persistent root LaunchDaemon."
    echo "It accepts keyboard HID reports only from uid ${INSTALL_UID} and forwards them"
    echo "to Karabiner VirtualHIDDevice's root-only service."
    read "REPLY?Continue? [y/N] "
    [[ "${REPLY:l}" == "y" ]] || exit 1
fi

if [[ ! -x "${PROJECT_DIR}/dist/TuxBoxVirtualHIDHelper" ]]; then
    "${PROJECT_DIR}/Scripts/build-apps.sh"
fi

PLIST_TEMP="$(mktemp /private/tmp/tuxbox-virtualhid.XXXXXX.plist)"
trap 'rm -f "${PLIST_TEMP}"' EXIT
sed "s/__TUXBOX_UID__/${INSTALL_UID}/g" \
    "${PROJECT_DIR}/Resources/com.tuxbox.virtualhid.plist.template" \
    > "${PLIST_TEMP}"

sudo install -d -o root -g wheel -m 755 "${SUPPORT_DIR}" "/Library/Logs/TuxBox"
sudo /bin/launchctl bootout "system/${LABEL}" 2>/dev/null || true
sudo install -o root -g wheel -m 755 \
    "${PROJECT_DIR}/dist/TuxBoxVirtualHIDHelper" \
    "${SUPPORT_DIR}/TuxBoxVirtualHIDHelper"
sudo install -o root -g wheel -m 644 "${PLIST_TEMP}" "${PLIST}"
sudo /bin/launchctl bootstrap system "${PLIST}"

echo "Installed TuxBox VirtualHID helper for uid ${INSTALL_UID}."
if [[ -x "/Applications/.Karabiner-VirtualHIDDevice-Manager.app/Contents/MacOS/Karabiner-VirtualHIDDevice-Manager" ]]; then
    "/Applications/.Karabiner-VirtualHIDDevice-Manager.app/Contents/MacOS/Karabiner-VirtualHIDDevice-Manager" activate || true
else
    echo "Karabiner VirtualHIDDevice is still required:"
    echo "https://github.com/pqrs-org/Karabiner-DriverKit-VirtualHIDDevice/releases/latest"
fi
