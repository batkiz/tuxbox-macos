import Foundation

public enum HapticMessageBuilder {
    private static let template = Data(hex:
        "b5005d04" +
        "00050006000700080009000b000c000d" +
        "000e000f0026002700280029003b003c003d003e" +
        "003f004000410042004300440045004600470048" +
        "0049004a004b004c004d004e004f005000510052" +
        "0053005400a800a900aa00ab00fe"
    )

    private static let offsets: [(dial: String, modifier: Control?, offset: Int)] = [
        ("knob", nil, 4), ("knob", .tall, 6), ("knob", .short, 8),
        ("knob", .top, 10), ("knob", .side, 12),
        ("scroll", nil, 14), ("scroll", .tall, 16), ("scroll", .short, 18),
        ("scroll", .top, 20), ("scroll", .side, 22), ("dial", nil, 24),
        ("scroll", .dpadUp, 26), ("scroll", .dpadDown, 28),
        ("scroll", .dpadLeft, 30), ("scroll", .dpadRight, 32),
        ("knob", .knobClick, 34), ("knob", .scrollClick, 36),
        ("knob", .dialClick, 38), ("knob", .tour, 40),
        ("knob", .dpadUp, 42), ("knob", .dpadDown, 44),
        ("knob", .dpadLeft, 46), ("knob", .dpadRight, 48),
        ("knob", .c1, 50), ("knob", .c2, 52),
        ("scroll", .scrollClick, 54), ("scroll", .knobClick, 56),
        ("scroll", .dialClick, 58), ("scroll", .tour, 60),
        ("scroll", .c1, 62), ("scroll", .c2, 64),
        ("dial", .dialClick, 66), ("dial", .knobClick, 68),
        ("dial", .scrollClick, 70), ("dial", .tour, 72),
        ("dial", .dpadUp, 74), ("dial", .dpadDown, 76),
        ("dial", .dpadLeft, 78), ("dial", .dpadRight, 80),
        ("dial", .c1, 82), ("dial", .c2, 84),
        ("dial", .tall, 86), ("dial", .short, 88),
        ("dial", .top, 90), ("dial", .side, 92),
    ]

    public static func message(for config: HapticConfig) -> Data {
        var bytes = [UInt8](template)
        for item in offsets where item.offset < bytes.count {
            bytes[item.offset] =
                config.strength(dial: item.dial, modifier: item.modifier).byte |
                config.speed(dial: item.dial, modifier: item.modifier).byte
        }
        return Data(bytes)
    }

    public static func BLEPackets(for config: HapticConfig) -> [Data] {
        let message = message(for: config)
        return stride(from: 0, to: message.count, by: 20).map {
            message.subdata(in: $0..<min($0 + 20, message.count))
        }
    }
}

extension Data {
    init(hex: String) {
        var result = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            if let byte = UInt8(hex[index..<next], radix: 16) {
                result.append(byte)
            }
            index = next
        }
        self = result
    }
}
