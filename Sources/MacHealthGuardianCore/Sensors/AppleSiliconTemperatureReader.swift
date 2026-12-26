import Foundation

private typealias HIDClient = CFTypeRef
private typealias HIDService = CFTypeRef

@_silgen_name("IOHIDEventSystemClientCreate")
private func IOHIDEventSystemClientCreate(_ allocator: CFAllocator?) -> Unmanaged<CFTypeRef>?

@_silgen_name("IOHIDEventSystemClientSetMatching")
private func IOHIDEventSystemClientSetMatching(_ client: HIDClient, _ matching: CFDictionary?)

@_silgen_name("IOHIDEventSystemClientCopyServices")
private func IOHIDEventSystemClientCopyServices(_ client: HIDClient) -> Unmanaged<CFArray>?

@_silgen_name("IOHIDServiceClientCopyProperty")
private func IOHIDServiceClientCopyProperty(_ service: HIDService, _ key: CFString) -> Unmanaged<CFTypeRef>?

@_silgen_name("IOHIDServiceClientCopyEvent")
private func IOHIDServiceClientCopyEvent(
    _ service: HIDService, _ type: Int64, _ options: Int32, _ timeout: Int64
) -> Unmanaged<CFTypeRef>?

@_silgen_name("IOHIDEventGetFloatValue")
private func IOHIDEventGetFloatValue(_ event: CFTypeRef, _ field: Int32) -> Double

final class AppleSiliconTemperatureReader: @unchecked Sendable {
    private let temperatureEventType: Int64 = 15
    private let temperatureEventField: Int32 = 15 << 16
    private let client: HIDClient?

    init() {
        client = IOHIDEventSystemClientCreate(kCFAllocatorDefault)?.takeRetainedValue()

        if let client {
            let matching: CFDictionary =
                [
                    "PrimaryUsagePage" as CFString: 0xFF00 as CFNumber,
                    "PrimaryUsage" as CFString: 5 as CFNumber,
                ] as CFDictionary
            IOHIDEventSystemClientSetMatching(client, matching)
        }
    }

    private(set) var gpuTemperature: Double?

    // Retain the CFArray owning these service pointers for a bounded interval. Product
    // names do not change between samples, but the device list may change after sleep.
    private var services: CFArray?
    private var indexes = [(Int, Bool)]()
    private var refreshed = Date.distantPast
    private func discover(_ client: HIDClient) {
        refreshed = Date()
        indexes.removeAll()
        services = IOHIDEventSystemClientCopyServices(client)?.takeRetainedValue()
        guard let services else { return }
        for index in 0..<CFArrayGetCount(services) {
            let service = unsafeBitCast(CFArrayGetValueAtIndex(services, index), to: HIDService.self)
            let name =
                (IOHIDServiceClientCopyProperty(service, "Product" as CFString)?.takeRetainedValue()
                as? String ?? "").lowercased()
            if name.contains("tdie") || name.contains("gpu") { indexes.append((index, name.contains("gpu"))) }
        }
    }

    func readCoreTemperature() -> Double? {
        gpuTemperature = nil
        guard let client else { return nil }
        if abs(refreshed.timeIntervalSinceNow) >= 60 || services == nil { discover(client) }
        guard let services else { return nil }
        var maxCPU: Double?
        for (index, gpu) in indexes {
            let service = unsafeBitCast(CFArrayGetValueAtIndex(services, index), to: HIDService.self)
            guard
                let event = IOHIDServiceClientCopyEvent(service, temperatureEventType, 0, 0)?
                    .takeRetainedValue()
            else { continue }
            let t = IOHIDEventGetFloatValue(event, temperatureEventField)
            guard (10...130).contains(t) else { continue }
            if gpu { gpuTemperature = max(gpuTemperature ?? 0, t) } else { maxCPU = max(maxCPU ?? 0, t) }
        }
        return maxCPU
    }
}
