import Foundation

public struct ProcessorBreakdown: Sendable, Equatable {
    public let user: Double
    public let system: Double
    public var total: Double { min(100, user + system) }
}

public struct DiskReading: Sendable, Identifiable {
    public let id: UInt64
    public let name: String
    public let read: Double?
    public let write: Double?
}

public struct VolumeReading: Sendable, Identifiable {
    public let id: String
    public let name: String
    public let capacity: Int64
    public let free: Int64
    public let isExternal: Bool
}

public struct BatteryReading: Sendable {
    public let percent: Double?
    public let charging: Bool
    public let plugged: Bool
    public let cycles: Int?
    public let health: Double?
    public let watts: Double?
}

public struct HardwareSnapshot: Sendable {
    public internal(set) var cpu: ProcessorBreakdown?
    public internal(set) var cores: [Double] = []
    public internal(set) var gpu: Double?
    public internal(set) var chipTemperature = ChipTemperature()
    public internal(set) var gpuTemperature: Double?
    public internal(set) var gpuCores: Int?
    public internal(set) var cpuWatts: Double?
    public internal(set) var gpuWatts: Double?
    public internal(set) var systemWatts: Double?
    public internal(set) var battery: BatteryReading?
    public internal(set) var disks: [DiskReading] = []
    public internal(set) var volumes: [VolumeReading] = []
    public internal(set) var sleepBlockers: [String] = []
    public internal(set) var uptime: Double = 0
    public internal(set) var gap = false
    public internal(set) var memoryValid = true
    public internal(set) var swapValid = true
    public internal(set) var networkValid = false
    public internal(set) var hasCPUReading = true
    public init() {}

    public var read: Double? { sum(disks.compactMap(\.read)) }
    public var write: Double? { sum(disks.compactMap(\.write)) }
    private func sum(_ rates: [Double]) -> Double? { rates.isEmpty ? nil : rates.reduce(0, +) }
}

public enum Machine {
    public static func value(_ key: String) -> String? {
        var length = 0
        guard sysctlbyname(key, nil, &length, nil, 0) == 0, length > 0, length <= 256 else { return nil }
        var raw = [UInt8](repeating: 0, count: length)
        guard sysctlbyname(key, &raw, &length, nil, 0) == 0 else { return nil }
        return String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
    }
    public static let chip = value("machdep.cpu.brand_string") ?? "Mac"
    public static let model = value("hw.model") ?? "Mac"
    public static let processors = ProcessInfo.processInfo.processorCount
    public static let physicalMemory = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
}
