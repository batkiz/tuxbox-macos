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

    struct USBProperties: Equatable {
        var vendorID: Int?
        var productID: Int?
        var manufacturer: String?
        var isUSBDevice = false
    }

    static func resolveUSBDevice(path: String, ancestors: [USBProperties]) -> USBSerialDevice? {
        var vendorID: Int?
        var productID: Int?
        var manufacturer = ""
        for ancestor in ancestors {
            if let vendor = ancestor.vendorID, let product = ancestor.productID {
                if let existingVendor = vendorID, let existingProduct = productID,
                    existingVendor != vendor || existingProduct != product
                {
                    break
                }
                vendorID = vendor
                productID = product
            }
            if manufacturer.isEmpty, let name = ancestor.manufacturer, !name.isEmpty {
                manufacturer = name
            }
            if vendorID != nil, productID != nil, !manufacturer.isEmpty || ancestor.isUSBDevice {
                break
            }
        }
        guard let vendorID, let productID else { return nil }
        return USBSerialDevice(
            path: path, vendorID: vendorID, productID: productID, manufacturer: manufacturer)
    }

    private static func property(_ key: String, on entry: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func usbAncestor(of service: io_registry_entry_t, path: String) -> USBSerialDevice? {
        var ancestors: [USBProperties] = []
        var entry = service
        IOObjectRetain(entry)
        while entry != 0 {
            let vendor = (property("idVendor", on: entry) as? NSNumber)?.intValue
            let product = (property("idProduct", on: entry) as? NSNumber)?.intValue
            let manufacturer = [
                property("USB Vendor Name", on: entry) as? String,
                property("kUSBVendorString", on: entry) as? String
            ].compactMap { $0 }.first { !$0.isEmpty }
            let isUSBDevice =
                IOObjectConformsTo(entry, "IOUSBHostDevice") != 0
                || IOObjectConformsTo(entry, "IOUSBDevice") != 0
            ancestors.append(
                USBProperties(
                    vendorID: vendor, productID: product,
                    manufacturer: manufacturer, isUSBDevice: isUSBDevice))
            if isUSBDevice {
                IOObjectRelease(entry)
                break
            }
            var parent: io_registry_entry_t = 0
            let result = IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent)
            IOObjectRelease(entry)
            guard result == KERN_SUCCESS else { break }
            entry = parent
        }
        return resolveUSBDevice(path: path, ancestors: ancestors)
    }
}
