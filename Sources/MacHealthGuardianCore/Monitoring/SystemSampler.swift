import Darwin
import Foundation

public final class SystemSampler: @unchecked Sendable {
    private let memorySampler: MemorySampler
    private let networkSampler: NetworkSampler
    private let temperatureReader: TemperatureReader
    private let fanSpeedReader: FanSpeedReader
    private var cpu = ProcessorReader()
    private var reader = HardwareReader()
    private var last: (Date, Double)?
    private let isolation = NSLock()

    public init() {
        let shell = Shell()
        memorySampler = MemorySampler()
        networkSampler = NetworkSampler()
        temperatureReader = TemperatureReader(shell: shell)
        fanSpeedReader = FanSpeedReader(shell: shell)
    }

    // All mutable counters and sensor handles are serialized by isolation.
    public func sample() -> SystemSnapshot {
        isolation.lock()
        defer { isolation.unlock() }
        let date = Date()
        let time = ProcessInfo.processInfo.systemUptime
        var extra = HardwareSnapshot()
        extra.uptime = time
        let dt = last.map { time - $0.1 }
        extra.gap = last.map { date.timeIntervalSince($0.0) > 5 || time - $0.1 > 5 || time <= $0.1 } ?? true
        last = (date, time)
        cpu.read(reset: extra.gap, into: &extra)
        reader.read(elapsed: extra.gap ? nil : dt, into: &extra)
        extra.chipTemperature = temperatureReader.read(refresh: extra.gap)
        var snapshot = SystemSnapshot(
            memory: memorySampler.sample(at: time, reset: extra.gap),
            network: networkSampler.sample(at: Date(timeIntervalSinceReferenceDate: time), reset: extra.gap),
            cpuUsage: extra.cpu?.total ?? 0, coreTemperatureC: extra.chipTemperature.value,
            fan: fanSpeedReader.read(), thermalState: ProcessInfo.processInfo.thermalState, updatedAt: date
        )
        extra.networkValid = networkSampler.valid
        extra.memoryValid = memorySampler.valid
        extra.swapValid = memorySampler.swapValid
        extra.gpuTemperature = temperatureReader.gpuTemperature ?? extra.gpuTemperature
        snapshot.hardware = extra
        return snapshot
    }
}
