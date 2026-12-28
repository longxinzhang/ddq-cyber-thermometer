import Foundation

public struct HistoryOptions: Equatable, Sendable {
    public static let range = 16...1000
    public static let presets = [16, 32, 64, 128, 256, 512, 1000]
    public static func dayChoices(for limit: Int) -> [Int] {
        [1, 7, 14, 30, 60, 90, 180, 365, 730].filter { $0 <= limit - 2 }
    }
    public let enabled: Bool
    public let days: Int
    public let limitMB: Int
    public let events: Bool
    public let names: Bool
    public init(
        enabled: Bool = true, days: Int = 30, limitMB: Int = 32, events: Bool = true, names: Bool = false
    ) {
        self.enabled = enabled
        self.limitMB = min(Self.range.upperBound, max(Self.range.lowerBound, limitMB))
        self.days = max(1, min(Self.dayChoices(for: self.limitMB).last ?? 14, days))
        self.events = events
        self.names = names
    }
    public var limit: Int { limitMB * 1_000_000 }
}

public struct Report: Sendable {
    // Stable, versioned fields. Each entry stores 30 little-endian doubles (240 B).
    enum Field: Int {
        case version, start, seconds, cpuSum, cpuTime, peakCPU, tempSum, tempTime, peakTemp, peakMemory,
            peakPressure, peakSwap,
            gpuSum, gpuTime, peakGPU, powerSum, powerTime, highSeconds, hotSeconds, download, upload,
            networkTime,
            read, write, diskTime, peakFan, peakWatts, peakGPUTemperature, battery, peakLatency
    }
    private var v = [Double](repeating: 0, count: 30)
    private subscript(_ f: Field) -> Double {
        get { v[f.rawValue] }
        set { v[f.rawValue] = newValue }
    }
    public init(start: Date) {
        self[.version] = 1
        self[.start] = start.timeIntervalSince1970
        for f in [
            Field.peakCPU, .peakGPU, .peakTemp, .peakMemory, .peakPressure, .peakSwap, .peakFan, .peakWatts,
            .peakGPUTemperature, .battery, .peakLatency,
        ] { self[f] = -1 }
    }
    public var start: Date { Date(timeIntervalSince1970: self[.start]) }
    public var seconds: Double { self[.seconds] }
    public var highSeconds: Double { self[.highSeconds] }
    public var hotSeconds: Double { self[.hotSeconds] }
    public var networkSeconds: Double { self[.networkTime] }
    public var diskSeconds: Double { self[.diskTime] }
    public var meanCPU: Double? { average(.cpuSum, .cpuTime) }
    public var meanTemperature: Double? { average(.tempSum, .tempTime) }
    public var meanGPU: Double? { average(.gpuSum, .gpuTime) }
    public var meanPower: Double? { average(.powerSum, .powerTime) }
    public var temperature: Double? { optional(.peakTemp) }
    public var peakCPU: Double? { optional(.peakCPU) }
    public var peakGPU: Double? { optional(.peakGPU) }
    public var peakMemory: Double? { optional(.peakMemory) }
    public var pressure: Double? { optional(.peakPressure) }
    public var swap: Double? { optional(.peakSwap) }
    public var downloaded: Double { self[.download] }
    public var uploaded: Double { self[.upload] }
    public var read: Double { self[.read] }
    public var written: Double { self[.write] }
    public var wattHours: Double? { self[.powerTime] > 0 ? self[.powerSum] / 3600 : nil }
    private func average(_ sum: Field, _ weight: Field) -> Double? {
        self[weight] > 0 ? self[sum] / self[weight] : nil
    }
    private func optional(_ key: Field) -> Double? { self[key] >= 0 ? self[key] : nil }

    mutating func add(_ p: SamplePoint, _ level: LoadLevel, _ dt: Double) {
        guard dt > 0, dt <= 5, !p.gap else { return }
        self[.seconds] += dt
        if level == .heavy || level == .hot { self[.highSeconds] += dt }
        if level == .hot { self[.hotSeconds] += dt }
        for (k, sum, weight) in [
            (Meter.cpu, Field.cpuSum, Field.cpuTime), (.temperature, .tempSum, .tempTime),
            (.gpu, .gpuSum, .gpuTime), (.power, .powerSum, .powerTime),
        ] {
            if let n = p[k] {
                self[sum] += n * dt
                self[weight] += dt
            }
        }
        for (k, peak) in [
            (Meter.cpu, Field.peakCPU), (.temperature, .peakTemp), (.memory, .peakMemory),
            (.pressure, .peakPressure), (.swap, .peakSwap), (.fan, .peakFan), (.power, .peakWatts),
            (.gpu, .peakGPU), (.gpuTemperature, .peakGPUTemperature), (.latency, .peakLatency),
        ] {
            if let n = p[k] { self[peak] = max(self[peak], n) }
        }
        if let n = p[.battery] { self[.battery] = n }
        if let a = p[.download], let b = p[.upload] {
            self[.download] += a * dt
            self[.upload] += b * dt
            self[.networkTime] += dt
        }
        if let a = p[.read], let b = p[.write] {
            self[.read] += a * dt
            self[.write] += b * dt
            self[.diskTime] += dt
        }
    }
    var encoded: Data { v.map { $0.bitPattern.littleEndian }.withUnsafeBytes { Data($0) } }
    init?(data: Data) {
        guard data.count == 240 else { return nil }
        v = data.withUnsafeBytes { bytes in
            (0..<30).map {
                Double(
                    bitPattern: UInt64(
                        littleEndian: bytes.loadUnaligned(fromByteOffset: $0 * 8, as: UInt64.self)))
            }
        }
        guard self[.version] == 1, v.allSatisfy(\.isFinite), self[.seconds] >= 0 else { return nil }
    }
    public static func csv(_ rows: [Report], includeHeader: Bool = true) -> String {
        let fmt = ISO8601DateFormatter()
        let header =
            "start_utc,seconds,cpu_avg_pct,cpu_peak_pct,temp_avg_c,temp_peak_c,mem_peak_pct,pressure_peak,swap_peak_pages_s,gpu_avg_pct,gpu_peak_pct,avg_watts,energy_wh,high_s,hot_s,rx_bytes,tx_bytes,net_s,read_bytes,written_bytes,io_s"
        let lines = rows.map { r in
            let values: [Double?] = [
                r.seconds, r.meanCPU, r.peakCPU, r.meanTemperature, r.temperature, r.peakMemory, r.pressure,
                r.swap, r.meanGPU, r.peakGPU, r.meanPower, r.wattHours, r.highSeconds, r.hotSeconds,
                r.networkSeconds > 0 ? r.downloaded : nil, r.networkSeconds > 0 ? r.uploaded : nil,
                r.networkSeconds, r.diskSeconds > 0 ? r.read : nil, r.diskSeconds > 0 ? r.written : nil,
                r.diskSeconds,
            ]
            return
                ([fmt.string(from: r.start)]
                + values.map {
                    $0.map { String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? ""
                }).joined(separator: ",")
        }
        return ((includeHeader ? [header] : []) + lines).joined(separator: "\n") + "\n"
    }
}

public struct MonitorEvent: Codable, Identifiable, Sendable {
    public var id = UUID()
    public let time: Date
    public let reason: String
    public let cpu: Double?
    public let temperature: Double?
    public let pressure: Double?
    public let write: Double?
    public let swap: Double?
    public var process: String?
    public var processes: EventProcesses?
    public init(_ p: SamplePoint, reason: String, process: String? = nil) {
        time = p.time
        self.reason = String(reason.unicodeScalars.prefix(64))
        cpu = p[.cpu]
        temperature = p[.temperature]
        pressure = p[.pressure]
        write = p[.write]
        swap = p[.swap]
        self.process = process.map { String($0.unicodeScalars.prefix(60)) }
    }
}
public struct ArchiveInfo: Sendable {
    public var bytes = 0
    public var problem: String?
    public var today: Report?
    public var events: [MonitorEvent] = []
    public init() {}
}
