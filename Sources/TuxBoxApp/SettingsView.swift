import SwiftUI
import TuxBoxCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section(appLocalized("Virtual HID Output")) {
                LabeledContent(appLocalized("Karabiner VirtualHIDDevice")) {
                    Text(appLocalized(model.virtualHIDState.description))
                        .foregroundStyle(model.virtualHIDState == .ready ? .green : .orange)
                }
                Text(
                    appLocalized(
                        "All keyboard, mouse, scroll, and media actions use Karabiner VirtualHIDDevice."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                HStack {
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
        .frame(width: 520, height: 300)
        .padding()
        .onAppear { model.refreshVirtualHIDStatus() }
    }
}
