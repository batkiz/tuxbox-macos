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

/// Every physical press owns its release, even if its modifier is lifted
/// first. Rotations are individual ticks and never occupy a held slot.
public final class ButtonEventEngine {
    public private(set) var profile: Profile
    public var defaultModifierDelayMS: Int
    public var controlKey: ControlKey = .left
    public var onMappingTriggered: ((MappingTrigger) -> Void)?

    private enum Release {
        case held([InputAtom])
        case deferred(MappingTrigger)
        case consumed
    }

    private let emitter: InputEmitting
    private var releases: [Control: Release] = [:]
    private var modifiers: [Control] = []
    private var firstPress: [Control: TimeInterval] = [:]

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

    public func reset() {
        emitter.releaseAll()
        modifiers.removeAll()
        releases.removeAll()
        firstPress.removeAll()
    }

    public func handle(control: Control, pressed: Bool, timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime)
    {
        guard pressed else {
            finish(control, at: timestamp)
            return
        }
        guard releases[control] == nil else { return }
        let deferred = !control.isRotary && profile.onReleaseControls.contains(control)
        for modifier in modifiers.reversed() {
            let key = profile.comboKey(modifier: modifier, control: control)
            guard let action = profile.modifierMappings[key], !ActionParser.parse(action).isEmpty else { continue }
            consume(modifier)
            firstPress[control] = nil
            begin(
                MappingTrigger(control: control, action: action, kind: .modifierCombination(modifier: modifier)),
                deferred: deferred)
            return
        }

        let isModifier = !control.isRotary && profile.modifierButtons.contains(control)
        if !control.isRotary, let action = profile.doublePressActions[control], !ActionParser.parse(action).isEmpty {
            if let previous = firstPress.removeValue(forKey: control), timestamp >= previous,
                timestamp - previous < Double(profile.doubleClickTimeoutMS) / 1000
            {
                if isModifier && deferred { modifiers.append(control) }
                begin(MappingTrigger(control: control, action: action, kind: .doublePress), tap: deferred)
                return
            }
            if !deferred { firstPress[control] = timestamp }
        }
        if isModifier { modifiers.append(control) }
        let action = isModifier ? profile.modifierBaseActions[control] : profile.mappings[control]
        let kind: MappingTriggerKind = isModifier ? .modifierBase : (deferred ? .onRelease : .regular)
        begin(MappingTrigger(control: control, action: action ?? "none", kind: kind), deferred: deferred)
    }

    private func begin(_ trigger: MappingTrigger, deferred: Bool = false, tap: Bool = false) {
        let control = trigger.control
        if deferred {
            releases[control] = .deferred(trigger)
            return
        }
        if !control.isRotary { releases[control] = .consumed }
        let atoms = ActionParser.parse(trigger.action, controlKey: controlKey)
        guard !atoms.isEmpty else { return }
        let delay = profile.modifierDelayMS ?? defaultModifierDelayMS
        if control.isRotary || tap {
            emitter.tap(atoms, modifierDelayMS: delay)
        } else {
            if trigger.kind == .regular || trigger.kind == .doublePress {
                for (other, release) in releases where !modifiers.contains(other) {
                    if case .held(let held) = release, !held.allSatisfy(\.isModifier) {
                        emitter.release(held)
                        releases[other] = .consumed
                    }
                }
            }
            emitter.press(atoms, modifierDelayMS: delay)
            releases[control] = .held(atoms)
        }
        onMappingTriggered?(trigger)
    }

    private func consume(_ modifier: Control) {
        if case .held(let atoms) = releases[modifier] { emitter.release(atoms) }
        releases[modifier] = .consumed
        firstPress[modifier] = nil
    }

    private func finish(_ control: Control, at timestamp: TimeInterval) {
        modifiers.removeAll { $0 == control }
        guard let release = releases.removeValue(forKey: control) else { return }
        switch release {
        case .held(let atoms): emitter.release(atoms)
        case .consumed: break
        case .deferred(let trigger):
            if trigger.kind == .onRelease || trigger.kind == .modifierBase {
                firstPress[control] = timestamp
            }
            let atoms = ActionParser.parse(trigger.action, controlKey: controlKey)
            if !atoms.isEmpty {
                emitter.tap(atoms, modifierDelayMS: profile.modifierDelayMS ?? defaultModifierDelayMS)
                onMappingTriggered?(trigger)
            }
        }
    }
}
