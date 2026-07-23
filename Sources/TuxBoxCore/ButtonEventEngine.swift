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
    private var activeModifiers: Set<Control> = []
    private var modifierWasUsed: Set<Control> = []
    private var activeActions: [Control: [InputAtom]] = [:]
    private var activeCombos: [Control: [InputAtom]] = [:]
    private var activeModifierBases: [Control: [InputAtom]] = [:]
    private var lastPress: [Control: TimeInterval] = [:]

    public init(profile: Profile, emitter: InputEmitting, defaultModifierDelayMS: Int = 0) {
        self.profile = profile
        self.emitter = emitter
        self.defaultModifierDelayMS = defaultModifierDelayMS
    }

    public func setProfile(_ profile: Profile) {
        reset()
        self.profile = profile
    }

    public func handle(byte: UInt8, timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let event = TourBoxProtocol.decode(byte) else { return }
        handle(control: event.control, pressed: event.pressed, timestamp: timestamp)
    }

    public func handle(control: Control, pressed: Bool, timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        if profile.modifierButtons.contains(control) {
            handleModifier(control, pressed: pressed)
        } else {
            handleRegular(control, pressed: pressed, timestamp: timestamp)
        }
    }

    public func reset() {
        emitter.releaseAll()
        activeModifiers.removeAll()
        modifierWasUsed.removeAll()
        activeActions.removeAll()
        activeCombos.removeAll()
        activeModifierBases.removeAll()
        lastPress.removeAll()
    }

    private var delay: Int { profile.modifierDelayMS ?? defaultModifierDelayMS }

    private func handleModifier(_ control: Control, pressed: Bool) {
        if pressed {
            guard !activeModifiers.contains(control) else { return }
            activeModifiers.insert(control)
            modifierWasUsed.remove(control)
            let atoms = ActionParser.parse(profile.modifierBaseActions[control] ?? "none")
            guard !atoms.isEmpty else { return }
            activeModifierBases[control] = atoms
            emitter.press(atoms, modifierDelayMS: delay)
            report(control: control, action: profile.modifierBaseActions[control] ?? "none", kind: .modifierBase)
        } else {
            guard activeModifiers.remove(control) != nil else { return }
            for (_, atoms) in activeCombos { emitter.release(atoms) }
            activeCombos.removeAll()
            if let atoms = activeModifierBases.removeValue(forKey: control) {
                emitter.release(atoms)
            }
            modifierWasUsed.remove(control)
        }
    }

    private func handleRegular(_ control: Control, pressed: Bool, timestamp: TimeInterval) {
        if let modifier = activeModifiers.first {
            let comboKey = profile.comboKey(modifier: modifier, control: control)
            if let action = profile.modifierMappings[comboKey],
               !ActionParser.parse(action).isEmpty {
                handleCombo(control, modifier: modifier, action: action, pressed: pressed)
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
               let doubleAction, !ActionParser.parse(doubleAction).isEmpty {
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
            releaseOtherButtons(except: control)
            let atoms = ActionParser.parse(profile.mappings[control] ?? "none")
            guard !atoms.isEmpty else { return }
            emitter.press(atoms, modifierDelayMS: delay)
            report(control: control, action: profile.mappings[control] ?? "none", kind: .regular)
            activeActions[control] = atoms
        } else {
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

    private func handleCombo(_ control: Control, modifier: Control, action: String, pressed: Bool) {
        if pressed {
            modifierWasUsed.insert(modifier)
            if let base = activeModifierBases.removeValue(forKey: modifier) { emitter.release(base) }
            let atoms = ActionParser.parse(action)
            if control.isRotary {
                emitter.tap(atoms, modifierDelayMS: delay)
            } else {
                emitter.press(atoms, modifierDelayMS: delay)
                activeCombos[control] = atoms
            }
            report(
                control: control,
                action: action,
                kind: .modifierCombination(modifier: modifier)
            )
        } else if let atoms = activeCombos.removeValue(forKey: control) {
            emitter.release(atoms)
        }
    }

    private func releaseOtherButtons(except control: Control) {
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
