import Foundation

public enum TourBoxProtocol {
    public static let bleServiceUUID = "0000fff0-0000-1000-8000-00805f9b34fb"
    public static let bleNotifyUUID = "0000fff1-0000-1000-8000-00805f9b34fb"
    public static let bleWriteUUID = "0000fff2-0000-1000-8000-00805f9b34fb"
    public static let deviceNamePrefix = "TourBox"

    public static let unlockCommand = Data([0x55, 0x00, 0x07, 0x88, 0x94, 0x00, 0x1a, 0xfe])

    public static let buttonCodes: [Control: (press: UInt8, release: UInt8)] = [
        .side: (0x01, 0x81),
        .top: (0x02, 0x82),
        .scrollClick: (0x0a, 0x8a),
        .c1: (0x22, 0xa2),
        .c2: (0x23, 0xa3),
        .tall: (0x00, 0x80),
        .short: (0x03, 0x83),
        .dpadUp: (0x10, 0x90),
        .dpadDown: (0x11, 0x91),
        .dpadLeft: (0x12, 0x92),
        .dpadRight: (0x13, 0x93),
        .knobClick: (0x37, 0xb7),
        .tour: (0x2a, 0xaa),
        .dialClick: (0x38, 0xb8),
        .scrollUp: (0x49, 0xc9),
        .scrollDown: (0x09, 0x89),
        .knobCW: (0x44, 0xc4),
        .knobCCW: (0x04, 0x84),
        .dialCW: (0x4f, 0xcf),
        .dialCCW: (0x0f, 0x8f),
    ]

    public static func decode(_ byte: UInt8) -> (control: Control, pressed: Bool)? {
        for (control, codes) in buttonCodes {
            if byte == codes.press { return (control, true) }
            if byte == codes.release { return (control, false) }
        }
        return nil
    }
}
