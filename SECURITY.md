# Security policy

Report sensitive issues privately through GitHub's **Report a vulnerability**
feature. Include the affected revision, macOS version, device model and a
minimal reproduction. Remove personal window titles and profile data.
Security fixes target the latest revision on the default branch.

## Permissions and data

TuxBox runs in the signed-in user's graphical session. Accessibility allows
it to post keyboard and pointer events and read the focused window title.
It reads the title only for a capture request or when a title rule is active.
The shortcut recorder listens to key events delivered to the configuration
app while recording. Bluetooth is used in Bluetooth and automatic modes.

Mappings are data. They can trigger real shortcuts in other apps, so review
profiles before importing them. The driver accepts a fixed vocabulary of
input actions. It does not execute commands from profiles. Configuration
files and rotating backups live under the selected configuration directory.
Verbose mode prints triggered mappings to the system log.

Checking for updates sends an HTTPS request to the project's GitHub releases
endpoint when selected from the menu. Updates are installed manually.
