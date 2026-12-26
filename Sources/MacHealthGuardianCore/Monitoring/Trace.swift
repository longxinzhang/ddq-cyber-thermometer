import Foundation

public enum Meter: String, Codable, CaseIterable, Sendable, Identifiable {
    case temperature, cpu, memory, pressure, gpu, gpuTemperature, fan, download, upload, read, write, swap,
        power, cpuPower, gpuPower, battery, latency
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .temperature: "核心温度"
        case .cpu: "CPU 占用"
        case .memory: "内存占用"
        case .pressure: "内存压力"
        case .gpu: "GPU 占用"
        case .gpuTemperature: "GPU 温度"
        case .fan: "风扇转速"
        case .download: "下载"
        case .upload: "上传"
        case .read: "磁盘读取"
        case .write: "磁盘写入"
        case .swap: "内存换出"
        case .power: "系统功耗"
        case .cpuPower: "CPU 功耗"
        case .gpuPower: "GPU 功耗"
        case .battery: "电池电量"
        case .latency: "连接耗时"
        }
    }
    public func display(_ value: Double?, short: Bool = false) -> String {
        guard let n = value, n.isFinite else { return "—" }
        switch self {
        case .temperature, .gpuTemperature: return String(format: short ? "%.0f°" : "%.0f°C", n)
        case .fan: return String(format: short ? "%.0f" : "%.0f RPM", n)
        case .power, .cpuPower, .gpuPower: return String(format: short ? "%.1fW" : "%.2f W", n)
        case .pressure: return String(format: short ? "%.0f" : "%.0f / 100", n)
        case .swap: return String(format: short ? "%.0f" : "%.0f 页/秒", n)
        case .latency: return String(format: "%.0f ms", n)
        case .read, .write, .download, .upload:
            return short ? n.compactBytesPerSecondText : n.bytesPerSecondText
        default: return n.percentText
        }
    }
}

public struct SamplePoint: Sendable, Identifiable, Equatable {
    public let time: Date
    public let uptime: Double
    public let gap: Bool
    public let thermalWarning: Bool
    public let values: [Meter: Double]
    public var id: Date { time }
    public subscript(_ key: Meter) -> Double? { values[key] }
    public init(
        time: Date, uptime: Double, gap: Bool = false, thermalWarning: Bool = false, values: [Meter: Double]
    ) {
        self.time = time
        self.uptime = uptime
        self.gap = gap
        self.thermalWarning = thermalWarning
        self.values = values.filter { $0.value.isFinite }
    }
    public init(_ snapshot: SystemSnapshot, latency: Double? = nil) {
        let h = snapshot.hardware
        let v: [Meter: Double?] = [
            .temperature: snapshot.coreTemperatureC, .cpu: h.hasCPUReading ? snapshot.cpuUsage : nil,
            .memory: h.memoryValid ? snapshot.memory.usedPercent : nil,
            .pressure: h.memoryValid ? snapshot.memory.pressure.score : nil,
            .gpu: h.gpu, .gpuTemperature: h.gpuTemperature, .fan: snapshot.fan.speedsRPM.max(),
            .download: h.networkValid ? snapshot.network.downloadBytesPerSecond : nil,
            .upload: h.networkValid ? snapshot.network.uploadBytesPerSecond : nil,
            .read: h.read, .write: h.write,
            .swap: h.memoryValid && !h.gap ? snapshot.memory.pressure.swapOutsPerSecond : nil,
            .power: h.systemWatts, .cpuPower: h.cpuWatts, .gpuPower: h.gpuWatts, .battery: h.battery?.percent,
            .latency: latency,
        ]
        self.init(
            time: snapshot.updatedAt, uptime: h.uptime, gap: h.gap,
            thermalWarning: [.serious, .critical].contains(snapshot.thermalState),
            values: v.compactMapValues { $0 })
    }
}

/// A fixed-capacity queue. Evicted slots cannot keep old snapshots alive.
public struct SampleWindow: Sendable {
    private var storage: [SamplePoint?]
    private var cursor = 0
    public init(capacity: Int = 901) { storage = Array(repeating: nil, count: max(1, capacity)) }
    public mutating func add(_ p: SamplePoint) {
        storage[cursor] = p
        cursor = (cursor + 1) % storage.count
    }
    public func recent(seconds: Int) -> [SamplePoint] {
        guard let last = storage[(cursor + storage.count - 1) % storage.count] else { return [] }
        var points = [SamplePoint]()
        for i in 1...storage.count {
            guard let p = storage[(cursor + storage.count - i) % storage.count],
                last.time.timeIntervalSince(p.time) <= Double(seconds), p.time <= last.time
            else { break }
            points.append(p)
        }
        points.reverse()
        return points
    }
}
