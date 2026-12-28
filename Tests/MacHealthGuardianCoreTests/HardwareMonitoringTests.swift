import XCTest
@testable import MacHealthGuardianCore

final class HardwareMonitoringTests: XCTestCase {
    private func point(
        _ t: Int, _ load: Double = 0, pressure: Double = 0, temp: Double? = 60, thermal: Bool = false,
        gap: Bool = false
    ) -> SamplePoint {
        var values: [Meter: Double] = [.cpu: load, .pressure: pressure]
        values[.temperature] = temp
        return SamplePoint(
            time: Date(timeIntervalSince1970: Double(t)), uptime: Double(t), gap: gap,
            thermalWarning: thermal, values: values)
    }
    func testLoadDurationsAndCooldown() {
        var indicator = LoadIndicator()
        for i in 0..<5 { XCTAssertEqual(indicator.update(point(i, 85)), .normal) }
        for i in 5..<10 { XCTAssertEqual(indicator.update(point(i, 85)), .busy) }
        XCTAssertEqual(indicator.update(point(10, 85)), .heavy)
        for i in 11...20 { XCTAssertEqual(indicator.update(point(i, 72)), .heavy) }
        XCTAssertEqual(indicator.update(point(21, 72)), .busy)
        for i in 22...31 { XCTAssertEqual(indicator.update(point(i, 30)), .busy) }
        XCTAssertEqual(indicator.update(point(32, 30)), .normal)
    }
    func testPriorityAndGaps() {
        var indicator = LoadIndicator()
        XCTAssertEqual(indicator.update(point(0, 95)), .normal)
        XCTAssertEqual(indicator.update(point(1, 20, temp: nil)), .offline)
        XCTAssertEqual(indicator.update(point(2, pressure: 80, temp: nil)), .heavy)
        XCTAssertEqual(indicator.update(point(3, pressure: 85, temp: nil, thermal: true)), .hot)
        XCTAssertEqual(indicator.update(point(33, 99)), .normal)
        XCTAssertEqual(indicator.update(point(34, 99, gap: true)), .normal)
    }
    func testBatteryAndDesktop() {
        let desktop: [String: NSNumber] = ["BatteryInstalled": false, "CurrentCapacity": 0]
        XCTAssertNil(HardwareReader.battery(desktop))
        let notebook: [String: NSNumber] = [
            "BatteryInstalled": true, "MaxCapacity": 100, "CurrentCapacity": 67, "AppleRawMaxCapacity": 4560,
            "DesignCapacity": 5000, "ExternalConnected": false, "CycleCount": 254, "Voltage": 12000,
            "Amperage": -700,
        ]
        let b = HardwareReader.battery(notebook)
        XCTAssertEqual(b?.percent, 67)
        XCTAssertEqual(b?.cycles, 254)
        XCTAssertEqual(b?.health ?? 0, 91.2, accuracy: 0.01)
        XCTAssertEqual(b?.watts, -8.4)
        XCTAssertFalse(b?.plugged ?? true)
        XCTAssertNil(HardwareReader.battery(["BatteryInstalled": true, "MaxCapacity": 0])?.percent)
        XCTAssertTrue(FanSpeedSnapshot.fanless.isFanless)
        XCTAssertFalse(FanSpeedSnapshot.unknown.isFanless)
    }
    func testCountersAndUnits() {
        let earlier = CPUTicks(user: 4, nice: 1, system: 8, idle: 7)
        let sample = CPUTicks(user: 7, nice: 2, system: 9, idle: 12)
        XCTAssertEqual(sample.change(from: earlier)?.user, 40)
        XCTAssertEqual(sample.change(from: earlier)?.system, 10)
        XCTAssertNil(earlier.change(from: sample))
        XCTAssertNil(sample.change(from: sample))
        XCTAssertNil(HardwareReader.rate(8, 9, 1))
        XCTAssertNil(HardwareReader.rate(8, nil, 1))
        XCTAssertNil(HardwareReader.rate(15, 8, 8))
        XCTAssertEqual(HardwareReader.rate(15, 7, 2), 4)
        XCTAssertEqual(EnergyReader.joules(2500, unit: "mJ"), 2.5)
        XCTAssertEqual(EnergyReader.joules(10_000_000, unit: "nJ") ?? 0, 0.01, accuracy: 1e-6)
        XCTAssertNil(EnergyReader.joules(9, unit: "?"))
        XCTAssertNil(EnergyReader.joules(-1, unit: "mJ"))
    }
    func testSampleWindowOverwritesOldData() {
        var window = SampleWindow()
        for i in 0...5000 { window.add(point(i)) }
        XCTAssertEqual(window.recent(seconds: 10000).count, 901)
        XCTAssertEqual(window.recent(seconds: 60).first?.uptime, 4940)
        XCTAssertEqual(window.recent(seconds: 3600).last?.uptime, 5000)
    }
    func testProcessRankings() {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        let second = UInt64(1_000_000_000) * UInt64(tb.denom) / UInt64(tb.numer)
        func process(_ time: UInt64, _ bytes: UInt64) -> ProcessCPUReading {
            .init(
                name: "test", startedAt: time, userTicks: 0, systemTicks: 0, footprint: bytes, read: bytes,
                write: bytes)
        }
        let base = ProcessCPUSample(uptimeTicks: 0, processes: [1: process(1, 100), 2: process(2, 300)])
        let fresh = ProcessCPUSample(
            uptimeTicks: second, processes: [1: process(1, 500), 2: process(8, 1000)])
        let long = ProcessCPUSample(uptimeTicks: second * 61, processes: fresh.processes)
        XCTAssertEqual(fresh.ranking(.read, since: base).map(\.id), [1])
        XCTAssertEqual(fresh.ranking(.memory, since: base).map(\.id), [2, 1])
        XCTAssertEqual(fresh.ranking(.write, since: base).first?.value ?? 0, 400, accuracy: 0.1)
        XCTAssertTrue(fresh.ranking(.growth, since: base).isEmpty)
        XCTAssertEqual(long.ranking(.growth, since: base).map(\.value), [400])
    }
}
