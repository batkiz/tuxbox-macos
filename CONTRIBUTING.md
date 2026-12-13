# Contributing

Use macOS 13 or later and Xcode 16.3 or later. Keep profiles, logs, local
builds and signing material out of source control.

## Local checks

```sh
xcrun swift-format format --in-place --recursive Sources Tests
xcrun swift-format lint --recursive Sources Tests Scripts/render-app-icon.swift
swift test --disable-sandbox
./Scripts/build-apps.sh
```

Run tests with a writable temporary directory. The suite uses fake transports,
pseudo-terminals and an input recorder. AppKit tests build the configuration
window offscreen. Set TUXBOX_PREVIEWS to an existing directory to save PNGs
from the layout test.

## Reviewing changes

Keep transport callbacks, application state and input scheduling on the main
queue. Test both release orders for chords, pending output during reload and
disconnect, and the profile format after two saves. Verify a new mapping in
the editor and in the native output path. Compare protocol changes with the
upstream TuxBox driver.

For hardware testing, quit any other driver, start the packaged application
and use a disposable profile. Report the model, firmware, transport, macOS
version, trigger sequence, expected result and checks performed. Separate
simulated coverage from physical device observations.

For security issues see [SECURITY.md](SECURITY.md).
