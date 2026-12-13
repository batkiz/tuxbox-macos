import AppKit

/// Runs on the same main queue as the transports. Only the output stream
/// waits for modifier delays. A reset invalidates every queued edge at once.
public final class NativeInputEmitter: InputEmitting {
    typealias Sink = (InputAtom, Bool, CGEventFlags) -> Void
    private let send: Sink
    private var held: [InputAtom: Int] = [:]
    private var order: [InputAtom] = []
    private struct Batch {
        let atoms: [InputAtom]
        let down: Bool
        let delay: Int
    }

    private var pending: [Batch] = []
    private var timer: DispatchWorkItem?

    public convenience init() {
        self.init(send: Self.post)
    }

    init(send: @escaping Sink) { self.send = send }

    public func press(_ atoms: [InputAtom], modifierDelayMS: Int) {
        let modifiers = atoms.filter(\.isModifier)
        let rest = atoms.filter { !$0.isModifier }
        enqueue(modifiers, down: true)
        var delay = 0
        if !modifiers.isEmpty && !rest.isEmpty {
            let mouse = rest.contains {
                if case .key = $0 { return false }
                return true
            }
            delay = min(1000, max(mouse ? 15 : 0, modifierDelayMS))
        }
        enqueue(rest, down: true, delay: delay)
    }

    public func release(_ atoms: [InputAtom]) {
        enqueue(atoms.reversed().filter { !$0.isModifier }, down: false)
        enqueue(atoms.reversed().filter(\.isModifier), down: false)
    }

    public func tap(_ atoms: [InputAtom], modifierDelayMS: Int) {
        press(atoms, modifierDelayMS: modifierDelayMS)
        release(atoms)
    }

    public func releaseAll() {
        timer?.cancel()
        timer = nil
        pending.removeAll()
        for atom in order.reversed() {
            held[atom] = nil
            send(atom, false, flags)
        }
        order.removeAll()
    }

    private func enqueue(_ atoms: [InputAtom], down: Bool, delay: Int = 0) {
        guard !atoms.isEmpty else { return }
        pending.append(Batch(atoms: atoms, down: down, delay: delay))
        drain()
    }

    // Only one outstanding timer. Separate asyncAfter calls sharing a deadline
    // do not guarantee that a release precedes the next chord's press.
    private func drain() {
        guard timer == nil else { return }
        while !pending.isEmpty {
            let batch = pending.removeFirst()
            if batch.delay > 0 {
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.timer = nil
                    self.emit(batch.atoms, down: batch.down)
                    self.drain()
                }
                timer = work
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(batch.delay), execute: work)
                return
            }
            emit(batch.atoms, down: batch.down)
        }
    }

    private var flags: CGEventFlags {
        held.keys.reduce(into: CGEventFlags()) { flags, atom in
            if case .key(let name) = atom, let mask = MacKeys.flags[name] { flags.formUnion(mask) }
        }
    }

    private func emit(_ atoms: [InputAtom], down: Bool) {
        for atom in atoms {
            if case .scroll = atom {
                if down { send(atom, true, flags) }
                continue
            }
            let count = held[atom, default: 0]
            if down {
                held[atom] = count + 1
                guard count == 0 else { continue }
                order.append(atom)
            } else {
                guard count > 0 else { continue }
                if count > 1 {
                    held[atom] = count - 1
                    continue
                }
                held[atom] = nil
                order.removeAll { $0 == atom }
            }
            send(atom, down, flags)
        }
    }

    private static func post(_ atom: InputAtom, down: Bool, flags: CGEventFlags) {
        guard AXIsProcessTrusted() else { return }
        let event: CGEvent?
        switch atom {
        case .key(let name):
            if let code = MacKeys.keyboard[name] {
                event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            } else if let code = MacKeys.media[name] {
                let state = down ? 0x0a00 : 0x0b00
                event =
                    NSEvent.otherEvent(
                        with: .systemDefined, location: .zero,
                        modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state) | UInt(flags.rawValue)),
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                        subtype: 8, data1: (code << 16) | state, data2: -1
                    )?.cgEvent
                event?.post(tap: .cghidEventTap)
                return
            } else {
                return
            }
        case .mouseButton(let button):
            let pair: (CGMouseButton, CGEventType)
            switch button {
            case .left: pair = (.left, down ? .leftMouseDown : .leftMouseUp)
            case .right: pair = (.right, down ? .rightMouseDown : .rightMouseUp)
            case .middle: pair = (.center, down ? .otherMouseDown : .otherMouseUp)
            }
            guard let point = CGEvent(source: nil)?.location else { return }
            event = CGEvent(mouseEventSource: nil, mouseType: pair.1, mouseCursorPosition: point, mouseButton: pair.0)
            event?.setIntegerValueField(.mouseEventClickState, value: 1)
        case .scroll(let vertical, let horizontal):
            event = CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                wheel1: vertical, wheel2: Int32(clamping: -Int64(horizontal)), wheel3: 0)
        }
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }
}
