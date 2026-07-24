# Security policy

## Supported versions

Security fixes are applied to the latest revision on the default branch while
the project is in early development.

## Reporting a vulnerability

Please use GitHub's private **Report a vulnerability** feature for this
repository. Do not open a public issue for vulnerabilities involving:

- the root `TuxBoxVirtualHIDHelper`
- authorization of the local UNIX socket
- malformed HID report handling
- privilege escalation or arbitrary input injection

Include the affected revision, macOS version, Karabiner version, reproduction
steps, and expected impact. Please allow maintainers time to investigate before
public disclosure.

## Security model

The GUI and driver run as the current user. The root helper exists only because
Karabiner VirtualHIDDevice's service accepts root clients. The helper limits
access to one configured UID and accepts a small, fixed command set.
