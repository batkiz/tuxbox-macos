import Foundation
import IOKit

struct USBSerialDevice: Equatable {
    var path: String
    var vendorID: Int
    var productID: Int
    var manufacturer: String

    var isTourBoxCandidate: Bool {
        // Match upstream's final allowlist. cafe:4001 is a shared TinyUSB ID,
        // so that firmware must identify TourBox in its manufacturer string.
        (vendorID == 0xc251 && productID == 0x2005)
            || (vendorID == 0x2e3c && productID == 0x5740)
            || manufacturer.localizedCaseInsensitiveContains("tourbox")
    }
}

/// Enumerate callout ports and read IDs from their nearest USB ancestor.
/// Never fall back to opening arbitrary /dev/cu.usbmodem* devices.
enum USBDeviceDiscovery {
    static func candidatePaths(in devices: [USBSerialDevice]) -> [String] {
        Array(Set(devices.filter(\.isTourBoxCandidate).map(\.path))).sorted()
    }

    static func serialDevices() -> [USBSerialDevice] {
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(
                kIOMainPortDefault, IOServiceMatching("IOSerialBSDClient"), &iterator
            ) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var devices: [USBSerialDevice] = []
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }
            guard let path = property("IOCalloutDevice", on: service) as? String,
                let device = usbAncestor(of: service, path: path)
            else { continue }
            devices.append(device)
        }
        return devices
    }

    private static func property(_ key: String, on entry: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func usbAncestor(of service: io_registry_entry_t, path: String) -> USBSerialDevice? {
        var entry = service
        IOObjectRetain(entry)
        while entry != 0 {
            if let vendor = property("idVendor", on: entry) as? NSNumber,
                let product = property("idProduct", on: entry) as? NSNumber
            {
                let manufacturer = property("USB Vendor Name", on: entry) as? String ?? ""
                IOObjectRelease(entry)
                return USBSerialDevice(
                    path: path, vendorID: vendor.intValue,
                    productID: product.intValue, manufacturer: manufacturer)
            }
            var parent: io_registry_entry_t = 0
            let result = IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent)
            IOObjectRelease(entry)
            guard result == KERN_SUCCESS else { return nil }
            entry = parent
        }
        return nil
    }
}
