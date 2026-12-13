import AppKit
import TuxBoxCore

final class MappingEditor: NSObject, NSTextFieldDelegate {
    enum Slot: Equatable {
        case primary, double, combo(Control)
    }
    var onChange: (() -> Void)?
    var onSelect: ((Control) -> Void)?
    private let combinations = NSPopUpButton()
    private lazy var combinationList = column([divider(), caption(L("Modifier combinations")), combinations])
    private var targets: [Control] { model.controls.filter { $0 != control } }
    private(set) var profile = Profile(name: "default")
    private(set) var control: Control = .side
    private(set) var model: ControllerModel = .elite
    private(set) var slot = Slot.primary
    private var slots = [Slot]()
    private var recording: Any?
    private let heading = label("", size: 23, weight: .semibold)
    private let modifier = NSButton(checkboxWithTitle: L("Use as modifier"), target: nil, action: nil)
    private let onRelease = NSButton(checkboxWithTitle: L("Trigger on release"), target: nil, action: nil)
    private let slotPicker = NSPopUpButton()
    private let action = NSTextField()
    private let note = NSTextField()
    private let preview = label("", size: 16, weight: .medium, color: .controlAccentColor)
    private let keys = NSPopUpButton(frame: .zero, pullsDown: true)
    private let strength = popup(["Inherit", "Off", "Weak", "Strong"])
    private let speed = popup(["Inherit", "Fast", "Medium", "Slow"])
    private lazy var record = button(
        "Record shortcut", symbol: "record.circle", target: self, action: #selector(toggleRecording))
    private lazy var haptics = column([divider(), caption(L("Haptic feedback")), row(strength, speed)])
    private lazy var options = row(modifier, onRelease)
    private let modifiers = ["KEY_LEFTCTRL", "KEY_LEFTALT", "KEY_LEFTSHIFT", "KEY_LEFTMETA"]
    private lazy var toggles: [NSButton] = modifiers.map {
        let toggle = button(actionLabel($0), target: self, action: #selector(changeFlags))
        toggle.setButtonType(.pushOnPushOff)
        toggle.toolTip = $0
        toggle.widthAnchor.constraint(equalToConstant: 42).isActive = true
        return toggle
    }
    private(set) lazy var view = makeView()

    var highlightedModifier: Control? {
        if case .combo(let owner) = slot { return owner }
        return profile.modifierButtons.contains(control) ? control : nil
    }

    private var noteKey: String? {
        if case .combo(let owner) = slot { return profile.comboKey(modifier: owner, control: control) }
        if slot == .primary && modifier.state == .on { return control.rawValue + ".base_action" }
        return nil
    }

    private var hapticKey: String? {
        guard let dial = control.dial else { return nil }
        if case .combo(let owner) = slot { return dial + "." + owner.rawValue }
        return dial
    }

    private func makeView() -> NSStackView {
        modifier.target = self
        modifier.action = #selector(changeModifier)
        onRelease.target = self
        onRelease.action = #selector(changeRelease)
        combinations.target = self
        combinations.action = #selector(selectCombo)
        slotPicker.target = self
        slotPicker.action = #selector(changeSlot)
        keys.addItem(withTitle: L("Insert key"))
        let groups: [(String, [String])] = [
            (
                "Mouse",
                ["BTN_LEFT", "BTN_RIGHT", "BTN_MIDDLE", "REL_WHEEL:1", "REL_WHEEL:-1", "REL_HWHEEL:-1", "REL_HWHEEL:1"]
            ),
            ("Media", MacKeys.media.keys.sorted() + ["KEY_STOPCD"]),
            ("Keyboard", MacKeys.names.filter { MacKeys.media[$0] == nil && $0 != "KEY_STOPCD" })
        ]
        for (group, values) in groups {
            let menu = NSMenu()
            for value in values {
                let item = menu.addItem(
                    withTitle: actionLabel(value), action: #selector(insertKey(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = value
            }
            keys.addItem(withTitle: L(group))
            keys.lastItem?.submenu = menu
        }
        action.delegate = self
        action.placeholderString = "KEY_LEFTMETA+KEY_Z"
        action.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        note.delegate = self
        note.placeholderString = L("Comment")
        note.cell?.wraps = true
        note.cell?.isScrollable = false
        note.heightAnchor.constraint(equalToConstant: 48).isActive = true
        for picker in [strength, speed] {
            picker.target = self
            picker.action = #selector(changeHaptics)
        }
        strength.toolTip = L("Strength")
        speed.toolTip = L("Speed")
        strength.widthAnchor.constraint(equalTo: speed.widthAnchor).isActive = true
        let clear = button("Clear", target: self, action: #selector(clearAction))
        let flags = row(toggles[0], toggles[1], toggles[2], toggles[3], spacer(), keys, spacing: 5)
        let stack = column(
            [
                heading, options, divider(), caption(L("Trigger")), slotPicker,
                row(preview, spacer(), record, clear), flags, action, caption(L("Comment")), note, haptics,
                combinationList
            ], spacing: 12)
        stack.setCustomSpacing(20, after: options)
        return stack
    }

    func load(_ profile: Profile, model: ControllerModel, control: Control) {
        self.profile = profile
        self.model = model
        select(control)
    }

    func select(_ control: Control) {
        stopRecording()
        self.control = control
        slot = .primary
        heading.stringValue = control.title
        options.isHidden = control.isRotary
        modifier.state = profile.modifierButtons.contains(control) ? .on : .off
        onRelease.state = profile.onReleaseControls.contains(control) ? .on : .off
        combinationList.isHidden = modifier.state != .on
        if modifier.state == .on {
            combinations.removeAllItems()
            combinations.addItem(withTitle: L("Select second control…"))
            for target in targets {
                let key = profile.comboKey(modifier: control, control: target)
                let value = profile.modifierMappings[key] ?? "none"
                combinations.addItem(withTitle: control.title + " + " + target.title + "    " + actionLabel(value))
            }
            combinations.selectItem(at: 0)
        }
        slots = [.primary]
        if !control.isRotary { slots.append(.double) }
        slots += model.modifiers(in: profile).filter { $0 != control }.map(Slot.combo)
        slotPicker.removeAllItems()
        for slot in slots {
            switch slot {
            case .primary:
                slotPicker.addItem(withTitle: L(modifier.state == .on ? "Modifier Base Action" : "Primary action"))
            case .double: slotPicker.addItem(withTitle: L("Double press"))
            case .combo(let owner): slotPicker.addItem(withTitle: owner.title + " + " + control.title)
            }
        }
        slotPicker.selectItem(at: 0)
        displayAction()
    }

    private func displayAction() {
        let binding: String?
        switch slot {
        case .primary:
            binding = modifier.state == .on ? profile.modifierBaseActions[control] : profile.mappings[control]
        case .double: binding = profile.doublePressActions[control]
        case .combo(let owner): binding = profile.modifierMappings[profile.comboKey(modifier: owner, control: control)]
        }
        action.stringValue = binding == "none" ? "" : binding ?? ""
        if let key = noteKey {
            note.stringValue = profile.modifierComments[key] ?? ""
        } else {
            note.stringValue =
                (slot == .double ? profile.doublePressComments[control] : profile.comments[control]) ?? ""
        }
        haptics.isHidden = hapticKey == nil
        if let key = hapticKey {
            strength.selectItem(
                at: profile.haptics.strengths[key].map { HapticStrength.allCases.firstIndex(of: $0)! + 1 } ?? 0)
            speed.selectItem(at: profile.haptics.speeds[key].map { HapticSpeed.allCases.firstIndex(of: $0)! + 1 } ?? 0)
        }
        updatePreview()
    }

    private func updatePreview() {
        let value = ActionParser.normalize(action.stringValue)
        let valid = value == "none" || !ActionParser.parse(value).isEmpty
        preview.stringValue = valid ? actionLabel(value) : L("Unknown key")
        preview.toolTip = value
        preview.textColor = valid ? .controlAccentColor : .systemRed
        for (toggle, key) in zip(toggles, modifiers) {
            toggle.state = value.components(separatedBy: "+").contains(key) ? .on : .off
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        if notification.object as? NSTextField === note {
            if let key = noteKey {
                profile.modifierComments[key] = note.stringValue
            } else if slot == .double {
                profile.doublePressComments[control] = note.stringValue
            } else {
                profile.comments[control] = note.stringValue
            }
            onChange?()
        } else {
            updateMapping()
        }
    }

    private func updateMapping() {
        let value = ActionParser.normalize(action.stringValue)
        let optional = value == "none" ? nil : value
        switch slot {
        case .primary:
            if modifier.state == .on {
                profile.modifierBaseActions[control] = optional
            } else {
                profile.mappings[control] = value
            }
        case .double:
            profile.doublePressActions[control] = optional

        case .combo(let owner):
            profile.modifierMappings[profile.comboKey(modifier: owner, control: control)] = optional
            if optional != nil { preferRelease(owner) }
        }
        updatePreview()
        onChange?()
    }

    private func preferRelease(_ button: Control) {
        guard !profile.onReleaseDisabled.contains(button) else { return }
        profile.onReleaseControls.insert(button)
        if button == control { onRelease.state = .on }
    }

    @objc private func changeModifier() {
        let baseKey = control.rawValue + ".base_action"
        if modifier.state == .on {
            profile.modifierButtons.insert(control)
            if let comment = profile.comments.removeValue(forKey: control) {
                profile.modifierComments[baseKey] = comment
            }
            profile.modifierBaseActions[control] = profile.mappings[control]
            profile.mappings[control] = "none"
        } else {
            profile.modifierButtons.remove(control)
            for target in Control.allCases {
                let key = profile.comboKey(modifier: control, control: target)
                profile.modifierMappings.removeValue(forKey: key)
                profile.modifierComments.removeValue(forKey: key)
            }
            if let comment = profile.modifierComments.removeValue(forKey: baseKey) {
                profile.comments[control] = comment
            }
            profile.mappings[control] = profile.modifierBaseActions.removeValue(forKey: control) ?? "none"
        }
        select(control)
        onChange?()
    }

    @objc private func changeRelease() {
        if onRelease.state == .on {
            profile.onReleaseControls.insert(control)
            profile.onReleaseDisabled.remove(control)
        } else {
            profile.onReleaseControls.remove(control)
            profile.onReleaseDisabled.insert(control)
        }
        onChange?()
    }

    @objc private func changeSlot() {
        stopRecording()
        slot = slots[slotPicker.indexOfSelectedItem]
        displayAction()
        onChange?()
    }

    @objc private func selectCombo() {
        let index = combinations.indexOfSelectedItem - 1
        guard targets.indices.contains(index) else { return }
        let owner = control
        onSelect?(targets[index])
        guard let index = slots.firstIndex(of: .combo(owner)) else { return }
        slotPicker.selectItem(at: index)
        changeSlot()
    }

    @objc private func changeHaptics() {
        guard let key = hapticKey else { return }
        let a = strength.indexOfSelectedItem
        let b = speed.indexOfSelectedItem
        profile.haptics.strengths[key] = a == 0 ? nil : HapticStrength.allCases[a - 1]
        profile.haptics.speeds[key] = b == 0 ? nil : HapticSpeed.allCases[b - 1]
        onChange?()
    }

    @objc private func insertKey(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        let flags = zip(toggles, modifiers).compactMap { $0.state == .on && $1 != key ? $1 : nil }
        action.stringValue = (flags + [key]).joined(separator: "+")
        updateMapping()
    }

    @objc private func changeFlags() {
        let keys = ActionParser.normalize(action.stringValue).components(separatedBy: "+")
            .filter { !modifiers.contains($0) && $0 != "none" }
        action.stringValue = (zip(toggles, modifiers).compactMap { $0.state == .on ? $1 : nil } + keys).joined(
            separator: "+")
        updateMapping()
    }

    @objc private func clearAction() {
        action.stringValue = ""
        updateMapping()
    }

    @objc private func toggleRecording() {
        if recording != nil { stopRecording(); return }
        record.title = L("Cancel")
        recording = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            self.stopRecording()
            guard event.keyCode != 53, let key = MacKeys.keyboard.first(where: { $0.value == event.keyCode })?.key
            else { return nil }
            let masks: [NSEvent.ModifierFlags] = [.control, .option, .shift, .command]
            let flags = zip(masks, self.modifiers).compactMap { event.modifierFlags.contains($0) ? $1 : nil }
            self.action.stringValue = (flags + [key]).joined(separator: "+")
            self.updateMapping()
            return nil
        }
    }

    func stopRecording() {
        if let recording {
            NSEvent.removeMonitor(recording)
            self.recording = nil
            record.title = L("Record shortcut")
        }
    }
}
