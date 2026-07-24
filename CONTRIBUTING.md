# Contributing

Thanks for helping improve TuxBox for macOS.

## Before you start

- Use macOS 13 or later with Xcode 16.3 or later.
- Install and activate Karabiner VirtualHIDDevice for end-to-end input testing.
- Keep changes focused. Root-helper and input-state changes need extra care
  because a defect can leave keys or mouse buttons held.
- Do not commit local profiles, logs, `.build/`, or `dist/`.

## Validate a change

```sh
xcrun swift-format format --in-place --recursive \
  Sources Tests Scripts/render-app-icon.swift
xcrun swift-format lint --recursive \
  Sources Tests Scripts/render-app-icon.swift
swift test --disable-sandbox
./Scripts/build-apps.sh
```

Add regression tests for changes to event ordering, modifiers, profile parsing,
HID reports, or connection recovery.

## Pull requests

Describe:

1. The user-visible problem.
2. The event or connection sequence that reproduces it.
3. The tests and physical-device checks you performed.
4. Any root-helper or Karabiner protocol impact.

Avoid unrelated formatting or generated files in a behavioral pull request.

## Reporting security issues

Please follow [SECURITY.md](SECURITY.md) rather than opening a public issue for
a vulnerability involving the root helper, local socket, or input injection.
