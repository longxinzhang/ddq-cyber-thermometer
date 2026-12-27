import Foundation

/// A reported hardware label identifies a measuring point, not necessarily a CPU core.
public struct TemperatureSensor: Identifiable, Sendable, Equatable {
    public static let validRange = 10.0...130.0
    public let name: String
    public let celsius: Double
    public var id: String { name }

    init?(name: String, celsius: Double) {
        guard !name.isEmpty, TemperatureSensor.validRange.contains(celsius) else { return nil }
        self.name = name
        self.celsius = celsius
    }

    static func hotter(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.celsius == rhs.celsius ? lhs.name < rhs.name : lhs.celsius > rhs.celsius
    }
}

/// Exactly one source per sample. GPU readings and external command results
/// never enter the group of named chip probes.
public struct ChipTemperature: Sendable {
    public enum Source: String, Sendable {
        case hid = "IOHID"
        case smc = "SMC"
        case command = "外部工具"
        case unavailable = "暂无读数"
    }

    public let source: Source
    public let sensors: [TemperatureSensor]
    public let highest: TemperatureSensor?
    public let value: Double?
    public var mean: Double? {
        guard !sensors.isEmpty else { return nil }
        return sensors.reduce(0) { $0 + $1.celsius } / Double(sensors.count)
    }
    public var ranked: [TemperatureSensor] { sensors.sorted(by: TemperatureSensor.hotter) }

    init(source: Source, sensors: [TemperatureSensor]) {
        self.source = sensors.isEmpty ? .unavailable : source
        self.sensors = sensors
        highest = sensors.min(by: TemperatureSensor.hotter)
        value = highest?.celsius
    }

    init(commandReading: Double? = nil) {
        value = commandReading.flatMap { TemperatureSensor.validRange.contains($0) ? $0 : nil }
        source = value == nil ? .unavailable : .command
        sensors = []
        highest = nil
    }
}
