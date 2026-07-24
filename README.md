# TuxBox for macOS

[简体中文](README.zh-CN.md)

A native macOS driver and configuration app for TourBox controllers, written in
Swift and SwiftUI.

TuxBox for macOS connects over USB serial or Bluetooth LE, switches profiles
with the foreground application, and sends keyboard, consumer, mouse, and
scroll reports through Karabiner VirtualHIDDevice.

> [!IMPORTANT]
> This is an independent community project. It is not affiliated with,
> endorsed by, or supported by TourBox Tech Inc. or the Karabiner project.

## Features

- Automatic USB serial and Bluetooth LE connection
- Keyboard shortcuts, held modifiers, mouse buttons, scrolling, and media keys
- Regular, double-press, release, and modifier-combination actions
- Per-application profiles selected by bundle identifier or app name
- Configurable haptics for the knob, scroll wheel, and dial
- Native SwiftUI configuration app with English and Simplified Chinese
- Login-time driver startup through a per-user LaunchAgent
- Compatibility with the upstream TuxBox configuration directory:
  `~/.config/tuxbox`

## Architecture

| Component | Responsibility | Privilege |
| --- | --- | --- |
| `TuxBoxApp` | SwiftUI profile editor and driver controls | Current user |
| `TuxBoxDriver` | Device transport, profiles, haptics, and event state | Current user |
| `TuxBoxVirtualHIDHelper` | Validates fixed-size reports and forwards them to Karabiner | root |
| Karabiner VirtualHIDDevice | Presents virtual keyboard and pointing devices to macOS | External dependency |

The helper accepts local connections only from the user selected at
installation time. It does not accept arbitrary commands: the protocol is
limited to keyboard, consumer, pointing, and readiness reports.

## Requirements

- macOS 13 Ventura or later
- Xcode 16.3 or later, including Command Line Tools
- An installed and activated
  [Karabiner VirtualHIDDevice](https://github.com/pqrs-org/Karabiner-DriverKit-VirtualHIDDevice)
- A compatible TourBox controller

Installing Karabiner-Elements is the easiest way to obtain and activate the
VirtualHIDDevice dependency. TuxBox does **not** download, install, activate, or
update Karabiner.

There are no prebuilt or notarized releases yet. The scripts below build the
apps locally and apply an ad-hoc signature.

## Install

Clone this repository, then install the user applications and LaunchAgent:

```sh
./Scripts/install.sh
```

Install the narrow VirtualHID bridge:

```sh
./Scripts/install-virtualhid-helper.sh
```

The second command explains the privileged component and asks for confirmation
before invoking `sudo`. It installs:

- `TuxBox.app` and `TuxBox Driver.app` under `~/Applications`
- `com.tuxbox.driver.plist` under `~/Library/LaunchAgents`
- `TuxBoxVirtualHIDHelper` under `/Library/Application Support/TuxBox`
- `com.tuxbox.virtualhid.plist` under `/Library/LaunchDaemons`

Allow Bluetooth access for TuxBox Driver when macOS asks. Input mappings are
available when Settings reports **Karabiner VirtualHIDDevice: Ready**.

## Logs and troubleshooting

Driver and helper logs are stored separately:

```sh
tail -f "$HOME/Library/Application Support/TuxBox/driver.log"
sudo tail -f "/Library/Logs/TuxBox/virtualhid.log"
```

If mappings do not produce events:

1. Confirm that Karabiner VirtualHIDDevice is activated.
2. Confirm that both the keyboard and pointing device report ready in the
   helper log.
3. Confirm that the GUI and driver use the expected active profile.
4. Rebuild and reinstall the TuxBox helper after pulling changes that alter its
   protocol.

The bridge currently targets Karabiner client protocol version 7. A future
Karabiner protocol change may require a TuxBox update.

## Configuration

TuxBox reads and writes the upstream-compatible files:

```text
~/.config/tuxbox/config.conf
~/.config/tuxbox/profiles/*.profile
```

Saving in the GUI sends `SIGHUP` to the driver, so configuration changes do not
require a restart.

## Development

```sh
# Validate formatting
xcrun swift-format lint --recursive Sources Tests Scripts/render-app-icon.swift

# Run tests
swift test --disable-sandbox

# Build the app bundles and helper under dist/
./Scripts/build-apps.sh
```

See [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

## Uninstall

```sh
./Scripts/uninstall.sh
```

The uninstall script removes the TuxBox apps, LaunchAgent, LaunchDaemon, helper,
and socket. It intentionally preserves profiles and Karabiner VirtualHIDDevice.

## Known limitations

- This repository only supports macOS; the upstream Linux project remains the
  right choice for uinput, systemd, X11, and Wayland.
- USB discovery currently looks for `/dev/cu.usbmodem*`. A fixed path can be
  configured with `[device] usb_port`.
- Foreground profile matching uses bundle identifier and application name.
  macOS restricts access to window titles from other processes.
- Compatibility across every TourBox model and firmware combination is not yet
  guaranteed.

## Acknowledgements

This project exists because of:

- [TuxBox](https://github.com/AndyCappDev/tuxbox), created by
  [Scott Bowman (AndyCappDev)](https://github.com/AndyCappDev), for the TourBox
  protocol work, configuration model, Linux driver, and community.
- [Karabiner-DriverKit-VirtualHIDDevice](https://github.com/pqrs-org/Karabiner-DriverKit-VirtualHIDDevice)
  and [Karabiner-Elements](https://github.com/pqrs-org/Karabiner-Elements),
  maintained by [Fumihiko Takayama](https://github.com/tekezo) and contributors,
  for the reliable virtual HID foundation on macOS.

Thank you to both projects for making this macOS implementation possible.
Detailed notices are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## License

TuxBox for macOS is released under the [MIT License](LICENSE). The original
TuxBox copyright notice is retained in accordance with its license.

TourBox is a trademark of TourBox Tech Inc. Karabiner is a project of pqrs.org.
Use of their names here identifies compatibility and does not imply endorsement.
