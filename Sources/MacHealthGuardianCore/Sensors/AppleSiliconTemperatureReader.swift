import Darwin
import Foundation

/// Some IOKit entry points are not guaranteed to exist on all versions of
/// macOS. Resolve them once so an absent symbol can fall back to SMC.
private struct HIDFunctions {
    typealias CreateClient = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    typealias Match = @convention(c) (CFTypeRef, CFDictionary) -> Int32
    typealias Services = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    typealias Property = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    typealias Event = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    typealias Value = @convention(c) (CFTypeRef, Int32) -> Double

    let create: CreateClient
    let match: Match
    let services: Services
    let property: Property
    let event: Event
    let value: Value

    static let shared: Self? = {
        guard let library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LOCAL | RTLD_LAZY)
        else { return nil }
        guard let create = dlsym(library, "IOHIDEventSystemClientCreate"),
            let match = dlsym(library, "IOHIDEventSystemClientSetMatching"),
            let services = dlsym(library, "IOHIDEventSystemClientCopyServices"),
            let property = dlsym(library, "IOHIDServiceClientCopyProperty"),
            let event = dlsym(library, "IOHIDServiceClientCopyEvent"),
            let value = dlsym(library, "IOHIDEventGetFloatValue")
        else {
            dlclose(library)
            return nil
        }
        // Keep IOKit loaded for the process lifetime of the shared function table.
        return Self(
            create: unsafeBitCast(create, to: CreateClient.self),
            match: unsafeBitCast(match, to: Match.self),
            services: unsafeBitCast(services, to: Services.self),
            property: unsafeBitCast(property, to: Property.self),
            event: unsafeBitCast(event, to: Event.self),
            value: unsafeBitCast(value, to: Value.self))
    }()
}

/// Keep the primary, alternate and GPU groups separate. A missing measurement
/// in one frame must not change the identity of the remaining probes.
struct HIDTemperatureChannels {
    private typealias Channel = (index: Int, name: String)
    private var die = [Channel]()
    private var cluster = [Channel]()
    private var graphics = [Int]()

    init(products: [String] = []) {
        var assigned = Set<String>()
        for (index, product) in products.enumerated() {
            let name = product.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = name.lowercased()
            if label.contains("gpu") {
                graphics.append(index)
                continue
            }
            let primary = label.contains("tdie")
            guard
                primary || label.hasPrefix("pacc mtr temp sensor") || label.hasPrefix("eacc mtr temp sensor")
            else { continue }
            var unique = name
            var ordinal = 1
            while !assigned.insert(unique).inserted {
                ordinal += 1
                unique = "\(name) (\(ordinal))"
            }
            if primary { die.append((index, unique)) } else { cluster.append((index, unique)) }
        }
    }

    func read(_ temperature: (Int) -> Double?) -> (chip: [TemperatureSensor], gpu: Double?) {
        func readings(_ channels: [Channel]) -> [TemperatureSensor] {
            var result = [TemperatureSensor]()
            result.reserveCapacity(channels.count)
            for channel in channels {
                if let t = temperature(channel.index),
                    let sensor = TemperatureSensor(name: channel.name, celsius: t)
                {
                    result.append(sensor)
                }
            }
            return result
        }
        let primary = readings(die)
        let chip = primary.isEmpty ? readings(cluster) : primary
        var gpu: Double?
        for index in graphics {
            if let t = temperature(index), TemperatureSensor.validRange.contains(t) {
                gpu = max(gpu ?? t, t)
            }
        }
        return (chip, gpu)
    }
}

final class AppleSiliconTemperatureReader: @unchecked Sendable {
    private let client: CFTypeRef?
    private(set) var gpuTemperature: Double?
    private var services: CFArray?
    private var channels = HIDTemperatureChannels()
    private var refreshed = Date.distantPast

    init() {
        guard let api = HIDFunctions.shared, let client = api.create(kCFAllocatorDefault)?.takeRetainedValue()
        else {
            self.client = nil
            return
        }
        let matching = ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary
        _ = api.match(client, matching)
        self.client = client
    }

    func readSensors(refresh: Bool) -> [TemperatureSensor] {
        gpuTemperature = nil
        guard let api = HIDFunctions.shared, let client else { return [] }
        if refresh || abs(refreshed.timeIntervalSinceNow) >= 60 {
            refreshed = Date()
            services = api.services(client)?.takeRetainedValue()
            guard let services else { return [] }
            let names = (0..<CFArrayGetCount(services)).map { index in
                let service = unsafeBitCast(CFArrayGetValueAtIndex(services, index), to: CFTypeRef.self)
                return api.property(service, "Product" as CFString)?.takeRetainedValue() as? String ?? ""
            }
            channels = HIDTemperatureChannels(products: names)
        }
        guard let services else { return [] }
        let result = channels.read { index in
            let service = unsafeBitCast(CFArrayGetValueAtIndex(services, index), to: CFTypeRef.self)
            guard let event = api.event(service, 15, 0, 0)?.takeRetainedValue() else { return nil }
            return api.value(event, 15 << 16)
        }
        gpuTemperature = result.gpu
        return result.chip
    }
}
