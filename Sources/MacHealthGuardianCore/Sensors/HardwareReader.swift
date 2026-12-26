import Foundation
import IOKit
import IOKit.pwr_mgt

private enum Registry {
    static func objects<T>(_ kind: String, _ read: (io_object_t) -> T?) -> [T] {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kind), &it) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(it) }
        var result: [T] = []
        while true {
            let obj = IOIteratorNext(it)
            guard obj != 0 else { break }
            defer { IOObjectRelease(obj) }
            if let value = read(obj) { result.append(value) }
        }
        return result
    }
    static func property<T>(_ obj: io_object_t, _ key: String) -> T? {
        IORegistryEntryCreateCFProperty(obj, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            as? T
    }
}

struct HardwareReader {
    private let smc = AppleSMCReader()
    private let energy = EnergyReader()
    private var counters = [UInt64: (UInt64, UInt64)]()
    private var sensorTime = -Double.infinity
    private var slowTime = -Double.infinity
    private var diskNames = [UInt64: String]()
    private var gpuKeys: [String]?
    private var cached = HardwareSnapshot()

    mutating func read(elapsed: Double?, into result: inout HardwareSnapshot) {
        let time = result.uptime
        if time - slowTime >= 15 || result.gap {
            cached.volumes = Self.volumes()
            cached.sleepBlockers = Self.sleepBlockers()
            cached.battery =
                Registry.objects("AppleSmartBattery") { device -> BatteryReading? in
                    let keys = [
                        "BatteryInstalled", "CurrentCapacity", "MaxCapacity", "IsCharging",
                        "ExternalConnected", "CycleCount", "DesignCapacity", "NominalChargeCapacity",
                        "AppleRawMaxCapacity", "Amperage", "Voltage",
                    ]
                    var properties: [String: NSNumber] = [:]
                    for key in keys { properties[key] = Registry.property(device, key) }
                    return Self.battery(properties)
                }.first
            slowTime = time
        }
        result.volumes = cached.volumes
        result.sleepBlockers = cached.sleepBlockers
        result.battery = cached.battery
        result.gpu = Registry.objects("IOAccelerator") { device -> Double? in
            let stats: [String: Any]? = Registry.property(device, "PerformanceStatistics")
            let cores: NSNumber? = Registry.property(device, "gpu-core-count")
            if let n = cores?.intValue, n > 0 { result.gpuCores = n }
            guard let p = (stats?["Device Utilization %"] as? NSNumber)?.doubleValue, (0...100).contains(p)
            else { return nil }
            return p
        }.max()
        if time - sensorTime >= 1.85 || result.gap || (cached.gpuWatts == nil && cached.cpuWatts == nil) {
            sensorTime = time
            if gpuKeys == nil {
                let probes = [
                    "TG0D", "TG0P", "TG0H", "Tg05", "Tg0C", "Tg0D", "Tg0L", "Tg0P", "Tg0d", "Tg0U", "Tg0X",
                    "Tg0g", "Tg0j", "Tg1Y", "Tg1c", "Tg1g",
                ]
                gpuKeys = probes.filter { smc?.readNumeric($0) != nil }
            }
            cached.gpuTemperature = (gpuKeys ?? []).compactMap { smc?.readNumeric($0) }.filter {
                (10...130).contains($0)
            }.max()
            let watts = energy?.read(at: time, reset: result.gap)
            cached.cpuWatts = watts?.cpu
            // A frozen Energy Model counter is common on base M4 / macOS 27.
            // PZC0 has only been validated on this specific chip and OS family.
            if ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27, Machine.chip == "Apple M4",
                let estimate = smc?.readNumeric("PZC0"), estimate > 0, estimate < 150
            {
                cached.cpuWatts = estimate
            }
            cached.gpuWatts = watts?.gpu
            cached.systemWatts = nil
            if let w = smc?.readNumeric("PSTR"), w > 0 && w < 2000 { cached.systemWatts = w }
        }
        result.cpuWatts = cached.cpuWatts
        result.gpuWatts = cached.gpuWatts
        result.systemWatts = cached.systemWatts
        result.gpuTemperature = cached.gpuTemperature
        result.disks = disks(elapsed)
    }

    static func battery(_ props: [String: NSNumber]) -> BatteryReading? {
        guard props["BatteryInstalled"]?.boolValue == true else { return nil }
        func ratio(_ current: NSNumber?, _ total: NSNumber?) -> Double? {
            guard let n = current?.doubleValue, let d = total?.doubleValue, d > 0, n >= 0 else { return nil }
            return min(100, n / d * 100)
        }
        var watts: Double?
        if let volts = props["Voltage"]?.doubleValue, let amps = props["Amperage"]?.int32Value {
            let product = volts * Double(amps) / 1e6
            if product.isFinite && abs(product) < 500 { watts = product }
        }
        return BatteryReading(
            percent: ratio(props["CurrentCapacity"], props["MaxCapacity"]),
            charging: props["IsCharging"]?.boolValue == true,
            plugged: props["ExternalConnected"]?.boolValue == true, cycles: props["CycleCount"]?.intValue,
            health: ratio(
                props["NominalChargeCapacity"] ?? props["AppleRawMaxCapacity"], props["DesignCapacity"]),
            watts: watts)
    }

    private mutating func disks(_ dt: Double?) -> [DiskReading] {
        var next = [UInt64: (UInt64, UInt64)]()
        let rows = Registry.objects("IOBlockStorageDriver") { device -> DiskReading? in
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(device, &id) == KERN_SUCCESS,
                let stats: [String: NSNumber] = Registry.property(device, "Statistics"),
                let read = stats["Bytes (Read)"]?.uint64Value,
                let write = stats["Bytes (Write)"]?.uint64Value
            else { return nil }
            next[id] = (read, write)
            if diskNames[id] == nil {
                var child: io_registry_entry_t = 0
                if IORegistryEntryGetChildEntry(device, kIOServicePlane, &child) == KERN_SUCCESS {
                    defer { IOObjectRelease(child) }
                    var name = [CChar](repeating: 0, count: 128)
                    if IORegistryEntryGetName(child, &name) == KERN_SUCCESS {
                        diskNames[id] = String(
                            decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                    }
                }
            }
            let old = counters[id]
            return DiskReading(
                id: id, name: diskNames[id] ?? "磁盘 \(id)",
                read: Self.rate(read, old?.0, dt), write: Self.rate(write, old?.1, dt))
        }
        diskNames = diskNames.filter { next[$0.key] != nil }
        counters = next
        return rows.sorted { $0.id < $1.id }
    }

    static func rate(_ count: UInt64, _ previous: UInt64?, _ dt: Double?) -> Double? {
        guard let previous, count >= previous, let dt, dt > 0, dt <= 5 else { return nil }
        return Double(count - previous) / dt
    }

    private static func volumes() -> [VolumeReading] {
        let keys: Set<URLResourceKey> = [
            .volumeIsInternalKey, .volumeIsLocalKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
            .volumeNameKey,
        ]
        let home = URL(fileURLWithPath: "/")
        let urls =
            FileManager.default.mountedVolumeURLs(
                includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? []
        return ([home] + urls.filter { $0.path.hasPrefix("/Volumes/") }).compactMap { url -> VolumeReading? in
            guard let v = try? url.resourceValues(forKeys: keys), v.volumeIsLocal == true,
                let total = v.volumeTotalCapacity, total > 0, let free = v.volumeAvailableCapacity
            else { return nil }
            return VolumeReading(
                id: url.path, name: v.volumeName ?? url.lastPathComponent, capacity: Int64(total),
                free: Int64(free), isExternal: v.volumeIsInternal == false)
        }
    }

    private static func sleepBlockers() -> [String] {
        var raw: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess,
            let assertions = raw?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
        else { return [] }
        var names = Set<String>()
        for (pid, entries) in assertions {
            let types = ["PreventUserIdleSystemSleep", "PreventSystemSleep", "PreventUserIdleDisplaySleep"]
            guard
                entries.contains(where: {
                    types.contains($0["AssertType"] as? String ?? "")
                        && ($0["AssertLevel"] as? NSNumber)?.intValue != 0
                })
            else { continue }
            var buf = [CChar](repeating: 0, count: 256)
            if proc_name(pid.int32Value, &buf, UInt32(buf.count)) > 0 {
                names.insert(
                    String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
            }
        }
        return names.sorted()
    }
}
