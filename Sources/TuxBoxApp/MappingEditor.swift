import AppKit
import TuxBoxCore

final class MappingEditor: NSObject, NSTextFieldDelegate {
    enum Slot: Equatable {
        case primary, double, combo(Control)
    }
    var onChange: (() -> Void)?
    var onSelect: ((Control) -> Void)?
    private let combinations = NSPopUpButton()
    private lazy var combinationList = section("Modifier combinations", combinations)
    private var targets: [Control] { model.controls.filter { $0 != control } }
    private(set) var profile = Profile(name: "default")
    private(set) var control: Control = .side
    private(set) var model: ControllerModel = .elite
    private(set) var slot = Slot.primary
    private var slots = [Slot]()
    private var recording: Any?
    private let heading = label("", size: 20, weight: .semibold)
    private let glyph = NSImageView()
    private let modifier = NSSwitch()
    private let onRelease = NSSwitch()
    private let rawToggle = NSButton()
    private lazy var clear = iconButton(
        "xmark.circle.fill", title: "Clear", target: self, action: #selector(clearAction))
    private let slotPicker = NSPopUpButton()
    private let action = NSTextField()
    private let note = NSTextField()
    private let preview = ShortcutPreview()
    private let keys = NSPopUpButton(frame: .zero, pullsDown: true)
    private let strength = popup(["Inherit", "Off", "Weak", "Strong"])
    private let speed = popup(["Inherit", "Fast", "Medium", "Slow"])
    private lazy var record = button(
        "Record shortcut", symbol: "record.circle", target: self, action: #selector(toggleRecording))
    private lazy var haptics = section(
        "Haptic feedback",
        group([
            settingRow("Strength", strength), divider(), settingRow("Speed", speed)
        ]))
    private lazy var options = section(
        "Behavior",
        group([
            settingRow("Use as modifier", modifier), divider(), settingRow("Trigger on release", onRelease)
        ]))
    private let modifiers = ["KEY_LEFTCTRL", "KEY_LEFTALT", "KEY_LEFTSHIFT", "KEY_LEFTMETA"]
    private lazy var toggles = NSSegmentedControl(
        labels: modifiers.map(actionLabel), trackingMode: .selectAny,
        target: self, action: #selector(changeFlags))

    private var selectedFlags: [String] {
        modifiers.indices.filter { toggles.isSelected(forSegment: $0) }.map { modifiers[$0] }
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
        modifier.identifier = .init("modifier")
        onRelease.identifier = .init("onRelease")
        modifier.controlSize = .small
        onRelease.controlSize = .small
        modifier.target = self
        modifier.action = #selector(changeModifier)
        onRelease.target = self
        onRelease.action = #selector(changeRelease)
        combinations.target = self
        combinations.action = #selector(selectCombo)
        slotPicker.setAccessibilityLabel(L("Trigger"))
        slotPicker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        combinations.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        combinations.setAccessibilityLabel(L("Modifier combinations"))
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
        action.setAccessibilityLabel(L("Raw mapping"))
        action.isHidden = true
        action.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        action.placeholderString = "KEY_LEFTMETA+KEY_Z"
        action.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        note.delegate = self
        note.isBordered = false
        note.drawsBackground = false
        note.focusRingType = .none
        note.setAccessibilityLabel(L("Comment"))
        note.placeholderString = L("Add a note…")
        note.cell?.wraps = true
        note.cell?.isScrollable = false
        note.heightAnchor.constraint(equalToConstant: 42).isActive = true
        for picker in [strength, speed] {
            picker.target = self
            picker.action = #selector(changeHaptics)
        }
        glyph.symbolConfiguration = .init(pointSize: 21, weight: .medium)
        glyph.contentTintColor = .controlAccentColor
        glyph.widthAnchor.constraint(equalToConstant: 25).isActive = true
        heading.maximumNumberOfLines = 2
        heading.lineBreakMode = .byWordWrapping
        let title = row(glyph, heading)
        title.heightAnchor.constraint(greaterThanOrEqualToConstant: 30).isActive = true
        record.bezelColor = .controlAccentColor
        record.identifier = .init("record")
        keys.setAccessibilityLabel(L("Insert key"))
        record.setContentHuggingPriority(.init(200), for: .horizontal)
        let actions = row(record, keys)
        toggles.segmentDistribution = .fillEqually
        toggles.segmentStyle = .rounded
        toggles.setAccessibilityLabel(L("Modifier keys"))
        for (index, name) in ["Control", "Option", "Shift", "Command"].enumerated() {
            toggles.setToolTip(name, forSegment: index)
        }
        rawToggle.title = L("Raw mapping")
        rawToggle.identifier = .init("rawToggle")
        rawToggle.target = self
        rawToggle.action = #selector(toggleRaw)
        rawToggle.isBordered = false
        rawToggle.imagePosition = .imageLeading
        rawToggle.font = .systemFont(ofSize: 12, weight: .medium)
        rawToggle.contentTintColor = .secondaryLabelColor
        updateDisclosure()
        let well = Surface(.labelColor.withAlphaComponent(0.065), radius: 10)
        well.embed(preview, x: 26, y: 4)
        well.addSubview(clear)
        clear.translatesAutoresizingMaskIntoConstraints = false
        clear.centerYAnchor.constraint(equalTo: well.centerYAnchor).isActive = true
        clear.trailingAnchor.constraint(equalTo: well.trailingAnchor, constant: -7).isActive = true
        let shortcut = group(
            [
                settingRow("Trigger", slotPicker), well, actions, toggles,
                row(rawToggle, spacer()), action
            ], spacing: 11)
        let stack = column(
            [
                title, shortcut, options, combinationList, haptics,
                section("Comment", group([note]))
            ], spacing: 20)
        return stack
    }

    @objc private func toggleRaw() {
        if !action.isHidden { action.window?.makeFirstResponder(nil) }
        action.isHidden.toggle()
        updateDisclosure()
        if !action.isHidden { action.window?.makeFirstResponder(action) }
    }

    private func updateDisclosure() {
        let symbol = action.isHidden ? "chevron.right" : "chevron.down"
        rawToggle.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        rawToggle.setAccessibilityExpanded(!action.isHidden)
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
        glyph.image = NSImage(systemSymbolName: control.symbol, accessibilityDescription: nil)
        view.scrollToVisible(NSRect(x: 0, y: view.bounds.maxY - 1, width: 1, height: 1))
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
        preview.show(value, recording: recording != nil)
        clear.isHidden = value == "none" || recording != nil
        for (index, key) in modifiers.enumerated() {
            toggles.setSelected(value.components(separatedBy: "+").contains(key), forSegment: index)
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
        let flags = selectedFlags.filter { $0 != key }
        action.stringValue = (flags + [key]).joined(separator: "+")
        updateMapping()
    }

    @objc private func changeFlags() {
        let keys = ActionParser.normalize(action.stringValue).components(separatedBy: "+")
            .filter { !modifiers.contains($0) && $0 != "none" }
        action.stringValue = (selectedFlags + keys).joined(separator: "+")
        updateMapping()
    }

    @objc private func clearAction() {
        action.stringValue = ""
        updateMapping()
    }

    @objc private func toggleRecording() {
        if recording != nil { stopRecording(); return }
        record.title = L("Cancel")
        record.bezelColor = .systemRed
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
        updatePreview()
    }

    func stopRecording() {
        if let recording {
            NSEvent.removeMonitor(recording)
            self.recording = nil
            record.title = L("Record shortcut")
            record.bezelColor = .controlAccentColor
            updatePreview()
        }
    }
}
