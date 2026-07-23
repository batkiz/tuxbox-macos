import SwiftUI
import TuxBoxCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section(appLocalized("Permissions")) {
                LabeledContent(appLocalized("Accessibility")) {
                    Text(appLocalized(QuartzInputEmitter.isAccessibilityTrusted ? "Granted" : "Required"))
                        .foregroundStyle(QuartzInputEmitter.isAccessibilityTrusted ? .green : .orange)
                }
                Text(appLocalized("TuxBox and the background driver require separate permission entries."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(
                    appLocalized("Request Accessibility for TuxBox and Driver"),
                    action: model.requestAccessibility
                )
            }
            Section(appLocalized("Keyboard Output")) {
                LabeledContent(appLocalized("Karabiner VirtualHIDDevice")) {
                    Text(appLocalized(model.virtualHIDState.description))
                        .foregroundStyle(model.virtualHIDState == .ready ? .green : .orange)
                }
                Text(appLocalized(
                    "Virtual HID is required for a held TourBox modifier to combine with a physical trackpad or mouse click."
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Button(appLocalized("Download VirtualHIDDevice")) {
                        model.openKarabinerVirtualHIDDownload()
                    }
                    Button(appLocalized("Refresh Status")) {
                        model.refreshVirtualHIDStatus()
                    }
                }
            }
            Section(appLocalized("Configuration")) {
                Text(appLocalized("Profiles are shared with the Python driver at ~/.config/tuxbox/profiles."))
                    .foregroundStyle(.secondary)
                Button(appLocalized("Reload Profiles"), action: model.load)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 410)
        .padding()
        .onAppear { model.refreshVirtualHIDStatus() }
    }
}
