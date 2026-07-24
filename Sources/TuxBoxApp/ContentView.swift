import SwiftUI
import TuxBoxCore

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingNewProfileDialog = false
    @State private var newProfileName = ""
    @State private var profilePendingDeletion: String?

    var body: some View {
        NavigationSplitView {
            List(selection: $model.selectedProfileName) {
                Section(appLocalized("Profiles")) {
                    ForEach(model.profiles) { profile in
                        HStack {
                            Label(
                                profile.name,
                                systemImage: profile.name == "default"
                                    ? "house"
                                    : (profile.enabled ? "app" : "app.dashed")
                            )
                            Spacer()
                            if profile.name != "default", !profile.enabled {
                                Text(appLocalized("Disabled"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(profile.enabled || profile.name == "default" ? .primary : .secondary)
                        .tag(profile.name)
                        .contextMenu {
                            if profile.name != "default" {
                                Button(appLocalized(profile.enabled ? "Disable" : "Enable")) {
                                    model.setProfileEnabled(named: profile.name, enabled: !profile.enabled)
                                }
                                Divider()
                                Button(appLocalized("Delete"), role: .destructive) {
                                    profilePendingDeletion = profile.name
                                }
                            }
                        }
                    }
                }

                Section {
                    HStack(spacing: 8) {
                        Button {
                            newProfileName = model.suggestedProfileName()
                            showingNewProfileDialog = true
                        } label: {
                            Label(appLocalized("Add"), systemImage: "plus")
                        }
                        Button {
                            profilePendingDeletion = model.selectedProfileName
                        } label: {
                            Label(appLocalized("Delete"), systemImage: "trash")
                        }
                        .disabled(model.selectedProfileName == "default")
                        Spacer()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 8))
                    .listRowSeparator(.hidden)
                }
            }
            .navigationTitle("TuxBox")
            .frame(minWidth: 190)
        } content: {
            List(Control.allCases, selection: $model.selectedControl) { control in
                HStack {
                    Image(systemName: icon(for: control))
                        .foregroundStyle(.secondary)
                        .frame(width: 22)
                    Text(appLocalized(control.displayName))
                    Spacer()
                    if let action = model.selectedProfile?.mappings[control], action != "none" {
                        Text(action.replacingOccurrences(of: "KEY_", with: ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .tag(control)
            }
            .navigationTitle(appLocalized("Controls"))
            .frame(minWidth: 280)
        } detail: {
            editor
                .navigationTitle(appLocalized(model.selectedControl.displayName))
                .toolbar {
                    ToolbarItemGroup {
                        Button(appLocalized("Save"), action: model.save)
                        Menu {
                            Button(appLocalized("Start"), action: model.startDriver)
                                .disabled(model.driverRunning)
                            Button(appLocalized("Restart"), action: model.restartDriver)
                            Button(appLocalized("Stop"), action: model.stopDriver)
                                .disabled(!model.driverRunning)
                        } label: {
                            Label(
                                appLocalized(model.driverRunning ? "Driver Running" : "Driver Stopped"),
                                systemImage: model.driverRunning ? "circle.fill" : "circle"
                            )
                        }
                    }
                }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Circle()
                    .fill(model.driverRunning ? .green : .secondary)
                    .frame(width: 8, height: 8)
                Text(model.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal)
            .padding(.vertical, 7)
            .background(.bar)
        }
        .alert(appLocalized("New Profile"), isPresented: $showingNewProfileDialog) {
            TextField(appLocalized("Profile name"), text: $newProfileName)
            Button(appLocalized("Cancel"), role: .cancel) {}
            Button(appLocalized("Create")) {
                model.addProfile(named: newProfileName)
            }
            .disabled(!model.canAddProfile(named: newProfileName))
        } message: {
            Text(appLocalized("Create an application-specific set of TourBox mappings."))
        }
        .confirmationDialog(
            appLocalized("Delete Profile?"),
            isPresented: Binding(
                get: { profilePendingDeletion != nil },
                set: { if !$0 { profilePendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let name = profilePendingDeletion {
                Button(
                    String(format: appLocalized("Delete %@"), locale: .current, name),
                    role: .destructive
                ) {
                    model.deleteProfile(named: name)
                    profilePendingDeletion = nil
                }
            }
            Button(appLocalized("Cancel"), role: .cancel) {
                profilePendingDeletion = nil
            }
        } message: {
            Text(appLocalized("This removes the profile file. The default profile cannot be deleted."))
        }
    }

    private var editor: some View {
        Form {
            if let profile = model.selectedProfile {
                Section(appLocalized("Profile")) {
                    LabeledContent(appLocalized("Name"), value: profile.name)
                    TextField(appLocalized("Application bundle ID"), text: model.binding(\.appID, default: ""))
                        .help(appLocalized("Example: com.apple.FinalCut"))
                    TextField(appLocalized("Application name"), text: model.binding(\.windowClass, default: ""))
                    Button(appLocalized("Use Frontmost Application"), action: model.useFrontmostApplication)
                    Toggle(
                        appLocalized("Enabled"),
                        isOn: Binding(
                            get: { profile.enabled || profile.name == "default" },
                            set: { model.setProfileEnabled(named: profile.name, enabled: $0) }
                        )
                    )
                    .disabled(profile.name == "default")
                }

                Section(appLocalized("Action")) {
                    ActionMappingEditor(
                        title: appLocalized("Primary action"),
                        action: Binding(
                            get: { profile.mappings[model.selectedControl] ?? "none" },
                            set: model.setMapping
                        )
                    )
                    .id("primary-\(profile.name)-\(model.selectedControl.rawValue)")

                    ActionMappingEditor(
                        title: appLocalized("Double press"),
                        action: Binding(
                            get: { profile.doublePressActions[model.selectedControl] ?? "" },
                            set: model.setDoubleAction
                        ),
                        emptyValue: ""
                    )
                    .id("double-\(profile.name)-\(model.selectedControl.rawValue)")

                    Toggle(
                        appLocalized("Trigger on release"),
                        isOn: Binding(
                            get: { profile.onReleaseControls.contains(model.selectedControl) },
                            set: model.toggleOnRelease
                        )
                    )
                    Toggle(
                        appLocalized("Use as modifier"),
                        isOn: Binding(
                            get: { profile.modifierButtons.contains(model.selectedControl) },
                            set: model.toggleModifier
                        )
                    )
                    TextField(
                        appLocalized("Comment"),
                        text: Binding(
                            get: { profile.comments[model.selectedControl] ?? "" },
                            set: model.setComment
                        )
                    )
                }

                if profile.modifierButtons.contains(model.selectedControl) {
                    Section(appLocalized("Modifier Base Action")) {
                        ActionMappingEditor(
                            title: appLocalized("Action while held"),
                            action: Binding(
                                get: { profile.modifierBaseActions[model.selectedControl] ?? "" },
                                set: model.setModifierBaseAction
                            ),
                            emptyValue: ""
                        )
                        .id("base-\(profile.name)-\(model.selectedControl.rawValue)")
                    }
                } else if !profile.modifierButtons.isEmpty {
                    Section(appLocalized("Modifier Combination")) {
                        Picker(appLocalized("Modifier"), selection: $model.selectedComboModifier) {
                            ForEach(
                                profile.modifierButtons.sorted { $0.rawValue < $1.rawValue },
                                id: \.self
                            ) { modifier in
                                Text(appLocalized(modifier.displayName)).tag(modifier)
                            }
                        }
                        ActionMappingEditor(
                            title: appLocalized("Combination action"),
                            action: Binding(
                                get: {
                                    let modifier =
                                        profile.modifierButtons.contains(model.selectedComboModifier)
                                        ? model.selectedComboModifier
                                        : profile.modifierButtons.sorted { $0.rawValue < $1.rawValue }[0]
                                    let key = profile.comboKey(modifier: modifier, control: model.selectedControl)
                                    return profile.modifierMappings[key] ?? ""
                                },
                                set: model.setComboAction
                            ),
                            emptyValue: ""
                        )
                        .id(
                            "combo-\(profile.name)-\(model.selectedComboModifier.rawValue)-\(model.selectedControl.rawValue)"
                        )
                    }
                }

                Section(appLocalized("Timing")) {
                    Stepper(
                        String(
                            format: appLocalized("Double press window: %d ms"),
                            locale: .current,
                            profile.doubleClickTimeoutMS
                        ),
                        value: model.binding(\.doubleClickTimeoutMS, default: 300),
                        in: 100...1000,
                        step: 25
                    )
                }

                Section(appLocalized("Haptic feedback")) {
                    Picker(
                        appLocalized("Strength"),
                        selection: model.binding(\.haptics.globalStrength, default: .off)
                    ) {
                        ForEach(HapticStrength.allCases, id: \.self) {
                            Text(appLocalized($0.rawValue.capitalized)).tag($0)
                        }
                    }
                    Picker(
                        appLocalized("Speed"),
                        selection: model.binding(\.haptics.globalSpeed, default: .fast)
                    ) {
                        ForEach(HapticSpeed.allCases, id: \.self) {
                            Text(appLocalized($0.rawValue.capitalized)).tag($0)
                        }
                    }
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.largeTitle)
                    Text(appLocalized("No Profile"))
                        .font(.headline)
                }
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private func icon(for control: Control) -> String {
        if control.isRotary { return "arrow.triangle.2.circlepath" }
        if control.rawValue.hasPrefix("dpad") { return "dpad" }
        return "button.programmable"
    }
}
