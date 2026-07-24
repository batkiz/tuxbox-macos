import Foundation

public enum MappingTriggerKind: Equatable, Sendable {
    case regular
    case onRelease
    case doublePress
    case modifierBase
    case modifierCombination(modifier: Control)
}

public struct MappingTrigger: Equatable, Sendable {
    public var control: Control
    public var action: String
    public var kind: MappingTriggerKind

    public init(control: Control, action: String, kind: MappingTriggerKind) {
        self.control = control
        self.action = action
        self.kind = kind
    }

    public var inputDescription: String {
        switch kind {
        case .regular:
            return control.rawValue
        case .onRelease:
            return "\(control.rawValue) (on release)"
        case .doublePress:
            return "\(control.rawValue) (double press)"
        case .modifierBase:
            return "\(control.rawValue) (modifier base)"
        case .modifierCombination(let modifier):
            return "\(modifier.rawValue)+\(control.rawValue) (combo)"
        }
    }
}

public final class ButtonEventEngine {
    public private(set) var profile: Profile
    public var defaultModifierDelayMS: Int
    public var onMappingTriggered: ((MappingTrigger) -> Void)?

    private let emitter: InputEmitting
    private let lock = NSLock()

    private var activeModifiers: Set<Control> = []
    private var activeActions: [Control: [InputAtom]] = [:]
    /// Combo keyed by the non-modifier control; tracks which modifier owns it.
    private var activeCombos: [Control: (modifier: Control, atoms: [InputAtom])] = [:]
    private var activeModifierBases: [Control: [InputAtom]] = [:]
    private var lastPress: [Control: TimeInterval] = [:]
    /// Controls currently participating in an active combo — used to
    /// suppress spurious on‑release when the modifier is released first.
    private var controlsInCombo: Set<Control> = []

    public init(profile: Profile, emitter: InputEmitting, defaultModifierDelayMS: Int = 0) {
        self.profile = profile
        self.emitter = emitter
        self.defaultModifierDelayMS = defaultModifierDelayMS
    }

    // MARK: - Public API (thread-safe)

    public func setProfile(_ profile: Profile) {
        lock.lock()
        defer { lock.unlock() }
        resetLocked()
        self.profile = profile
    }

    public func handle(byte: UInt8, timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let event = TourBoxProtocol.decode(byte) else { return }
        handle(control: event.control, pressed: event.pressed, timestamp: timestamp)
    }

    public func handle(control: Control, pressed: Bool, timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime)
    {
        lock.lock()
        defer { lock.unlock() }
        if profile.modifierButtons.contains(control) {
            handleModifierLocked(control, pressed: pressed)
        } else {
            handleRegularLocked(control, pressed: pressed, timestamp: timestamp)
        }
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        resetLocked()
    }

    // MARK: - Internal (caller must hold `lock`)

    private func resetLocked() {
        emitter.releaseAll()
        activeModifiers.removeAll()
        activeActions.removeAll()
        activeCombos.removeAll()
        activeModifierBases.removeAll()
        lastPress.removeAll()
        controlsInCombo.removeAll()
    }

    private var delay: Int { profile.modifierDelayMS ?? defaultModifierDelayMS }

    private func handleModifierLocked(_ control: Control, pressed: Bool) {
        if pressed {
            guard !activeModifiers.contains(control) else { return }
            activeModifiers.insert(control)
            let atoms = ActionParser.parse(profile.modifierBaseActions[control] ?? "none")
            guard !atoms.isEmpty else { return }
            activeModifierBases[control] = atoms
            emitter.press(atoms, modifierDelayMS: delay)
            report(
                control: control,
                action: profile.modifierBaseActions[control] ?? "none",
                kind: .modifierBase
            )
        } else {
            guard activeModifiers.remove(control) != nil else { return }
            // Only release combos that belong to *this* modifier.
            for (comboControl, entry) in activeCombos where entry.modifier == control {
                emitter.release(entry.atoms)
                activeCombos.removeValue(forKey: comboControl)
                // Keep the marker until the combo control itself is released,
                // otherwise its normal on-release action would fire.
            }
            if let atoms = activeModifierBases.removeValue(forKey: control) {
                emitter.release(atoms)
            }
        }
    }

    private func handleRegularLocked(_ control: Control, pressed: Bool, timestamp: TimeInterval) {
        // Look for a matching combo across all active modifiers (deterministic order).
        let sortedModifiers = activeModifiers.sorted(by: { $0.rawValue < $1.rawValue })
        for modifier in sortedModifiers {
            let comboKey = profile.comboKey(modifier: modifier, control: control)
            if let action = profile.modifierMappings[comboKey],
                !ActionParser.parse(action).isEmpty
            {
                handleComboLocked(control, modifier: modifier, action: action, pressed: pressed)
                return
            }
        }

        if control.isRotary {
            guard pressed else { return }
            let atoms = ActionParser.parse(profile.mappings[control] ?? "none")
            if !atoms.isEmpty {
                let action = profile.mappings[control] ?? "none"
                emitter.tap(atoms, modifierDelayMS: delay)
                report(control: control, action: action, kind: .regular)
            }
            return
        }

        if pressed {
            let doubleAction = profile.doublePressActions[control]
            let threshold = Double(profile.doubleClickTimeoutMS) / 1_000
            if let previous = lastPress[control], timestamp - previous <= threshold,
                let doubleAction, !ActionParser.parse(doubleAction).isEmpty
            {
                if let atoms = activeActions.removeValue(forKey: control) { emitter.release(atoms) }
                let atoms = ActionParser.parse(doubleAction)
                emitter.press(atoms, modifierDelayMS: delay)
                report(control: control, action: doubleAction, kind: .doublePress)
                activeActions[control] = atoms
                lastPress[control] = nil
                return
            }
            lastPress[control] = timestamp
            if profile.onReleaseControls.contains(control) { return }
            releaseOtherButtonsLocked(except: control)
            let atoms = ActionParser.parse(profile.mappings[control] ?? "none")
            guard !atoms.isEmpty else { return }
            emitter.press(atoms, modifierDelayMS: delay)
            report(control: control, action: profile.mappings[control] ?? "none", kind: .regular)
            activeActions[control] = atoms
        } else {
            // If this control was part of a combo whose modifier was already
            // released, skip on‑release to avoid double‑firing.
            if controlsInCombo.contains(control) {
                controlsInCombo.remove(control)
                return
            }
            if profile.onReleaseControls.contains(control) {
                let action = profile.mappings[control] ?? "none"
                let atoms = ActionParser.parse(action)
                if !atoms.isEmpty {
                    emitter.tap(atoms, modifierDelayMS: delay)
                    report(control: control, action: action, kind: .onRelease)
                }
            } else if let atoms = activeActions.removeValue(forKey: control) {
                emitter.release(atoms)
            }
        }
    }

    private func handleComboLocked(_ control: Control, modifier: Control, action: String, pressed: Bool) {
        if pressed {
            if let base = activeModifierBases.removeValue(forKey: modifier) { emitter.release(base) }
            let atoms = ActionParser.parse(action)
            if control.isRotary {
                emitter.tap(atoms, modifierDelayMS: delay)
            } else {
                emitter.press(atoms, modifierDelayMS: delay)
                activeCombos[control] = (modifier, atoms)
                controlsInCombo.insert(control)
            }
            report(
                control: control,
                action: action,
                kind: .modifierCombination(modifier: modifier)
            )
        } else if let entry = activeCombos.removeValue(forKey: control) {
            emitter.release(entry.atoms)
            controlsInCombo.remove(control)
            // Restore the modifier base action when the combo button is released
            // while the modifier is still being held.
            let comboModifier = entry.modifier
            if activeModifiers.contains(comboModifier) {
                let baseAtoms = ActionParser.parse(
                    profile.modifierBaseActions[comboModifier] ?? "none"
                )
                if !baseAtoms.isEmpty {
                    activeModifierBases[comboModifier] = baseAtoms
                    emitter.press(baseAtoms, modifierDelayMS: delay)
                }
            }
        }
    }

    private func releaseOtherButtonsLocked(except control: Control) {
        for (other, atoms) in activeActions
        where other != control && !atoms.allSatisfy(\.isModifier) {
            emitter.release(atoms)
            activeActions.removeValue(forKey: other)
        }
    }

    private func report(control: Control, action: String, kind: MappingTriggerKind) {
        onMappingTriggered?(MappingTrigger(control: control, action: action, kind: kind))
    }
}
