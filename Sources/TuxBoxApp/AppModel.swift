import AppKit
import Foundation
import SwiftUI
import TuxBoxCore

final class AppModel: ObservableObject {
    @Published var profiles: [Profile] = []
    @Published var selectedProfileName = "default"
    @Published var selectedControl: Control = .side
    @Published var selectedComboModifier: Control = .top
    @Published var status = ""
    @Published var driverRunning = false
    @Published var virtualHIDState: VirtualHIDState = .unavailable

    private let store = ConfigStore()
    private let service = DriverService()

    init() {
        load()
        refreshDriverStatus()
        refreshVirtualHIDStatus()
    }

    var selectedProfileIndex: Int? {
        profiles.firstIndex { $0.name == selectedProfileName }
    }

    var selectedProfile: Profile? {
        get { selectedProfileIndex.map { profiles[$0] } }
        set {
            guard let index = selectedProfileIndex, let newValue else { return }
            profiles[index] = newValue
        }
    }

    func binding<Value>(_ keyPath: WritableKeyPath<Profile, Value>, default defaultValue: Value) -> Binding<Value> {
        Binding {
            self.selectedProfile?[keyPath: keyPath] ?? defaultValue
        } set: { value in
            guard var profile = self.selectedProfile else { return }
            profile[keyPath: keyPath] = value
            self.selectedProfile = profile
        }
    }

    func load() {
        do {
            profiles = try store.load().profiles
            if !profiles.contains(where: { $0.name == selectedProfileName }) {
                selectedProfileName = profiles.first?.name ?? "default"
            }
            status = String(
                format: appLocalized("Loaded %d profiles"),
                locale: .current,
                profiles.count
            )
        } catch {
            status = error.localizedDescription
        }
    }

    func save() {
        guard let profile = selectedProfile else { return }
        do {
            try store.save(profile)
            try? service.reload()
            refreshDriverStatus()
            status = String(format: appLocalized("Saved %@"), locale: .current, profile.name)
        } catch {
            status = error.localizedDescription
        }
    }

    func addProfile() {
        let base = "New Profile"
        var name = base
        var number = 2
        while profiles.contains(where: { $0.name == name }) {
            name = "\(base) \(number)"
            number += 1
        }
        profiles.append(Profile(name: name))
        selectedProfileName = name
    }

    func suggestedProfileName() -> String {
        let base = "New Profile"
        var name = base
        var number = 2
        while profiles.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            name = "\(base) \(number)"
            number += 1
        }
        return name
    }

    func canAddProfile(named proposedName: String) -> Bool {
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        return ConfigStore.isValidProfileName(name)
            && !profiles.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    func addProfile(named proposedName: String) {
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canAddProfile(named: name) else {
            status = appLocalized("Choose a unique profile name")
            return
        }
        let profile = Profile(name: name)
        do {
            try store.save(profile)
            profiles.append(profile)
            sortProfiles()
            selectedProfileName = name
            try? service.reload()
            status = String(format: appLocalized("Created %@"), locale: .current, name)
        } catch {
            status = error.localizedDescription
        }
    }

    func deleteSelectedProfile() {
        deleteProfile(named: selectedProfileName)
    }

    func deleteProfile(named name: String) {
        guard name != "default" else { return }
        do {
            try store.deleteProfile(named: name)
            profiles.removeAll { $0.name == name }
            selectedProfileName = "default"
            try? service.reload()
            status = String(format: appLocalized("Deleted %@"), locale: .current, name)
        } catch {
            status = error.localizedDescription
        }
    }

    func setProfileEnabled(named name: String, enabled: Bool) {
        guard name != "default", let index = profiles.firstIndex(where: { $0.name == name }) else { return }
        let previous = profiles[index].enabled
        profiles[index].enabled = enabled
        do {
            try store.save(profiles[index])
            try? service.reload()
            status = String(
                format: appLocalized(enabled ? "%@ enabled" : "%@ disabled"),
                locale: .current,
                name
            )
        } catch {
            profiles[index].enabled = previous
            status = error.localizedDescription
        }
    }

    func renameSelectedProfile(to name: String) {
        guard let index = selectedProfileIndex,
              profiles[index].name != "default",
              ConfigStore.isValidProfileName(name),
              !profiles.contains(where: { $0.name == name }) else { return }
        let oldName = profiles[index].name
        do {
            try store.deleteProfile(named: oldName)
            profiles[index].name = name
            selectedProfileName = name
            try store.save(profiles[index])
            status = appLocalized("Renamed profile")
        } catch {
            status = error.localizedDescription
        }
    }

    func toggleModifier(_ enabled: Bool) {
        guard var profile = selectedProfile else { return }
        if enabled {
            profile.modifierButtons.insert(selectedControl)
        } else {
            profile.modifierButtons.remove(selectedControl)
        }
        selectedProfile = profile
    }

    func toggleOnRelease(_ enabled: Bool) {
        guard var profile = selectedProfile else { return }
        if enabled {
            profile.onReleaseControls.insert(selectedControl)
        } else {
            profile.onReleaseControls.remove(selectedControl)
        }
        selectedProfile = profile
    }

    func setMapping(_ value: String) {
        guard var profile = selectedProfile else { return }
        profile.mappings[selectedControl] = value
        selectedProfile = profile
    }

    func setDoubleAction(_ value: String) {
        guard var profile = selectedProfile else { return }
        profile.doublePressActions[selectedControl] = value
        selectedProfile = profile
    }

    func setComment(_ value: String) {
        guard var profile = selectedProfile else { return }
        profile.comments[selectedControl] = value
        selectedProfile = profile
    }

    func setModifierBaseAction(_ value: String) {
        guard var profile = selectedProfile else { return }
        profile.modifierBaseActions[selectedControl] = value
        selectedProfile = profile
    }

    func setComboAction(_ value: String) {
        guard var profile = selectedProfile else { return }
        let modifier = profile.modifierButtons.contains(selectedComboModifier)
            ? selectedComboModifier
            : profile.modifierButtons.sorted { $0.rawValue < $1.rawValue }.first
        guard let modifier else { return }
        selectedComboModifier = modifier
        let key = profile.comboKey(modifier: modifier, control: selectedControl)
        profile.modifierMappings[key] = value
        selectedProfile = profile
    }

    func useFrontmostApplication() {
        guard var profile = selectedProfile,
              let app = NSWorkspace.shared.frontmostApplication else { return }
        profile.appID = app.bundleIdentifier ?? ""
        profile.windowClass = app.localizedName ?? ""
        selectedProfile = profile
    }

    func requestAccessibility() {
        do {
            try service.requestAccessibilityPermission()
            status = appLocalized("Accessibility permission requested for TuxBox and TuxBox Driver")
        } catch {
            status = error.localizedDescription
        }
    }

    func startDriver() { performService { try service.start() } }
    func stopDriver() { performService { try service.stop() } }
    func restartDriver() { performService { try service.restart() } }

    func refreshDriverStatus() {
        driverRunning = service.isRunning
    }

    func refreshVirtualHIDStatus() {
        virtualHIDState = VirtualHIDHelperClient().state
    }

    func openKarabinerVirtualHIDDownload() {
        guard let url = URL(
            string: "https://github.com/pqrs-org/Karabiner-DriverKit-VirtualHIDDevice/releases/latest"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    private func sortProfiles() {
        profiles.sort {
            if $0.name == "default" { return true }
            if $1.name == "default" { return false }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private func performService(_ action: () throws -> Void) {
        do {
            try action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                self.refreshDriverStatus()
                self.refreshVirtualHIDStatus()
            }
            status = appLocalized("Driver command completed")
        } catch {
            status = error.localizedDescription
            refreshDriverStatus()
        }
    }
}
