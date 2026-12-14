# TuxBox for macOS

[简体中文](README.zh-CN.md)

Control Mac applications with a TourBox. This native port of
[TuxBox](https://github.com/AndyCappDev/tuxbox) runs as a single AppKit menu bar
app. Closing its configuration window keeps the service running. Core Graphics
and AppKit post input in the signed-in user's session. No privileged helper or
third-party driver is required.

## Install

Requires macOS 13 or later and Xcode 16.3 or later to build.

1. Quit other TourBox drivers. If upgrading from the older multi-process
   macOS port, use its uninstall script first to retire the old background services.
2. Download the universal ZIP from [GitHub Releases](https://github.com/batkiz/tuxbox-macos/releases),
   extract it and move `TuxBox.app` to Applications. To build from source,
   run `./Scripts/install.sh` to build and open `~/Applications/TuxBox.app`.
   To build only, run `./Scripts/build-apps.sh`. The result is `dist/TuxBox.app`.
3. Select **Allow Accessibility** and enable TuxBox under **System Settings →
   Privacy & Security → Accessibility**. Allow Bluetooth if using wireless mode.
   A rebuild may require granting access again.
4. Use **Launch at login** in the menu bar for automatic startup. The same
   menu offers Start, Stop, Restart, Reload Profiles and Quit. Quitting
   releases held inputs and stops the service.

Release and local builds are ad-hoc signed and have not been notarized.
To uninstall, disable Launch at login, quit TuxBox and remove the app.
For script installations, run `./Scripts/uninstall.sh`.
Profiles and backups remain on disk.

## Map controls

- Choose the 20-control Elite / Elite Plus / Neo layout or the 12-control Lite
  layout in **Device settings**. Hidden bindings survive layout changes.
- Select a control in the sidebar, click the device diagram or operate your
  TourBox while the window is focused. Click the left or right edge of a
  knob or dial to choose a direction. On the scroll wheel, use the top or
  bottom. Click the center for a press.
- Record a shortcut, insert a mouse or media action, or expand **Raw mapping**
  to edit the binding. Save with ⌘S and switch apps to test.
- Select **Use as modifier**, set a base action and pick a second control
  under **Modifier combinations**. The second control's trigger menu also
  lists the available combinations. Each rotary tick fires once.
- A first press fires immediately. With **Trigger on release**, the first
  release fires the action and starts the double-press window. A second press
  within that window fires the double action. Using a modifier in a chord
  cancels its pending base action.
- **Profile settings** controls the double-press window, modifier delay and
  haptic defaults. Rotary controls and their modifier combinations can each
  override strength and speed. Lite and USB devices identified as Neo receive
  the controller configuration packet with haptics disabled unless forced in
  device settings.

## Profiles

The always-enabled `default` profile handles unmatched applications. To set
up app switching, create or duplicate a profile, click **Capture window in 3 s**
and switch to the target app. Bundle ID and app name match exactly. Window
title matches a substring. All comparisons ignore case. **Any matching field
activates a profile.** Clear the app fields for title-only matching. The first
enabled match in alphabetical order wins. Title polling runs only when a
title rule is enabled. Some applications do not expose their window titles.

Click the profile name above the device to switch profiles. Use **+** to create
a profile and **…** to duplicate, delete, import or export it. Import and export
use individual `.profile` files. Rename or replace conflicting
imports. [Examples](Examples/) contains starter profiles adapted for VS Code,
Firefox, GIMP and Krita. Check application names and shortcuts on your Mac.
Imported Control bindings stay Control. Use `KEY_LEFTMETA` for Command.

TuxBox creates `~/.config/tuxbox/profiles/default.profile` on first use.
Writes are atomic. The last five versions of each overwritten or deleted file
are retained under `~/.config/tuxbox/backups/`. This version uses upstream's
individual profile format. There is no migration of legacy combined files
or private fields from the previous macOS implementation.

## Connection and settings

Edit `~/.config/tuxbox/config.conf` or use Device settings.

```ini
[device]
controller_model = elite
connection = auto
# usb_port = /dev/cu.usbmodem1234
ctrl_key = left
modifier_delay = 0
window_poll_interval = 0.2
force_haptics = false
```

- `auto` prefers USB, falls back to Bluetooth LE and switches back when a
  cable appears. `usb` never scans Bluetooth. `ble` skips serial discovery.
  BLE scans last 10 seconds. Failed attempts back off from 5 to 60 seconds.
- IOKit filters USB devices by `c251:2005`, `2e3c:5740` or a manufacturer
  containing TourBox. The shared ID `cafe:4001` requires that manufacturer.
  Auto-discovered ports must respond with at least 20 bytes to the unlock
  command. An explicit port bypasses those checks.
- `ctrl_key` accepts `left`, `right` and `capslock`. Modifier delay is in
  milliseconds. Mouse chords have a minimum delay of 15 ms.
- `REL_DIAL` uses horizontal scrolling. `KEY_STOPCD` sends ⌘. where the
  receiving application supports Stop. Some system shortcuts, media keys
  and apps requiring hardware input may not respond to synthetic events.

To run from Terminal, choose one of the following commands. The mutually
exclusive `--usb` and `--ble` flags override the configured mode. Profiles
are read from a `profiles/` directory next to the specified configuration.
Verbose mode logs triggered mappings.

```sh
dist/TuxBox.app/Contents/MacOS/TuxBoxApp --background --usb -v
dist/TuxBox.app/Contents/MacOS/TuxBoxApp --ble --config /path/to/config.conf
```

After manual edits, use **Reload Profiles** or send `SIGHUP` to the app.
The editor prompts before discarding unsaved changes.

## Development

```sh
swift test --disable-sandbox
xcrun swift-format lint --recursive Sources Tests Scripts/render-app-icon.swift
./Scripts/build-apps.sh
```

`TuxBoxCore` owns USB, CoreBluetooth, window monitoring, the input state
machine and ordered event delivery. `TuxBoxApp` owns the menu bar, lifecycle
and AppKit editor. Tests use temporary files, simulated controllers and
offscreen windows. Verify hardware behavior separately for each model and
firmware. See [CONTRIBUTING.md](CONTRIBUTING.md) for local checks.

## Release

Push a stable version tag from the commit to publish. Replace the example
version with the next release number.

```sh
git tag v1.2.3
git push origin v1.2.3
```

The [release workflow](.github/workflows/release.yml) runs CI, sets the app
version from the tag, and publishes generated release notes, a universal ZIP
for Apple Silicon and Intel, and its SHA-256 checksum. To test packaging
locally without publishing, run `./Scripts/build-apps.sh v1.2.3`.

Independent of TourBox Tech Inc. Distributed under the [MIT license](LICENSE).
Thanks to Scott Bowman and the TuxBox contributors for the protocol and
controller artwork. See [third-party notices](THIRD_PARTY_NOTICES.md).
