import XCTest
@testable import MacHealthGuardianCore

final class ChipTemperatureTests: XCTestCase {
    func testPrimarySensorsMatchPreviousMaximumWithoutMixingOtherGroups() throws {
        let products = [
            "PMU tdie1", "PMU2 TDIE2", "GPU tdie", "GPU MTR Temp Sensor1",
            "pACC MTR Temp Sensor0", "PMU tdev1", "NAND CH0 temp", "PMU tcal",
        ]
        let channels = HIDTemperatureChannels(products: products)
        var queried = [Int]()
        let sample = channels.read { i in
            queried.append(i)
            return [39.25, 46.75, 51, 62, 70, 90, 95, 110][i]
        }
        XCTAssertEqual(sample.gpu, 62)
        XCTAssertEqual(queried.sorted(), [0, 1, 2, 3])
        let chip = ChipTemperature(source: .hid, sensors: sample.chip)
        XCTAssertEqual(chip.value, 46.75)
        XCTAssertEqual(chip.mean, 43)
        XCTAssertEqual(chip.highest?.name, "PMU2 TDIE2")
        XCTAssertEqual(chip.ranked.map(\.name), ["PMU2 TDIE2", "PMU tdie1"])
    }

    func testOlderAppleSiliconClusterFallbackAndGPUIsolation() {
        let names = [
            "pACC MTR Temp Sensor0", "eACC MTR Temp Sensor1", "GPU MTR Temp Sensor2",
            "PMU tdie2", "Battery", "PMU tdev2",
        ]
        let channels = HIDTemperatureChannels(products: names)
        let sample = channels.read { [45, 47, 66, 0, 55, 60][$0] }
        XCTAssertEqual(sample.chip.map(\.name), Array(names.prefix(2)))
        XCTAssertEqual(sample.gpu, 66)
        XCTAssertTrue(channels.read { $0 == 2 ? 62 : nil }.chip.isEmpty)
        XCTAssertTrue(channels.read { _ in nil }.chip.isEmpty)
    }

    func testInvalidValuesAndDynamicProbeCounts() {
        for count in [0, 1, 8, 24, 48] {
            let channels = HIDTemperatureChannels(products: (0..<count).map { "PMU tdie\($0)" })
            let group = ChipTemperature(source: .hid, sensors: channels.read { Double(20 + $0) }.chip)
            XCTAssertEqual(group.sensors.count, count)
            XCTAssertEqual(group.value, count == 0 ? nil : Double(count + 19))
        }
        for invalid: Double in [.nan, .infinity, -.infinity, 0, 9.99, 130.01] {
            XCTAssertNil(TemperatureSensor(name: "test", celsius: invalid))
        }
        let channels = HIDTemperatureChannels(products: ["PMU tdie2", "PMU tdie1", "PMU tdie1"])
        let complete = channels.read { _ in 55 }.chip
        let partial = channels.read { $0 == 1 ? nil : 55 }.chip
        XCTAssertEqual(Set(complete.map(\.id)).count, 3)
        XCTAssertEqual(complete.last?.id, partial.last?.id)
        let sample = ChipTemperature(source: .hid, sensors: complete)
        XCTAssertEqual(sample.highest, sample.ranked.first)
    }

    func testFallbackIsLazyAndDoesNotInventSensorDetails() throws {
        let sensor = try XCTUnwrap(TemperatureSensor(name: "PMU tdie1", celsius: 33))
        let hid = TemperatureReader.resolve(
            hid: [sensor],
            smc: { _ in
                XCTFail()
                return nil
            },
            command: {
                XCTFail()
                return nil
            })
        XCTAssertEqual(hid.source, .hid)
        let intel = TemperatureReader.resolve(
            hid: [], smc: { ["TC0P": 47, "TC0D": 52, "TC0F": 190][$0] },
            command: {
                XCTFail()
                return nil
            })
        XCTAssertEqual(intel.source, .smc)
        XCTAssertEqual(intel.value, 52)
        XCTAssertEqual(intel.sensors.count, 2)
        XCTAssertEqual(intel.highest?.name, "TC0D")
        let fallback = TemperatureReader.resolve(hid: [], smc: { _ in nil }, command: { 36 })
        XCTAssertTrue(fallback.sensors.isEmpty)
        XCTAssertEqual(fallback.value, 36)
        XCTAssertEqual(fallback.source, .command)
        XCTAssertNil(fallback.mean)
        XCTAssertNil(fallback.highest)
        let missing = TemperatureReader.resolve(hid: [], smc: { _ in nil }, command: { nil })
        XCTAssertEqual(missing.source, .unavailable)
        XCTAssertNil(missing.value)
    }

    func testSensorTraceKeepsIdentityWhenOrderChangesReadingsDisappearAndRingWraps() {
        let start = Date(timeIntervalSince1970: 123)
        var ring = SampleWindow(capacity: 4)
        func add(_ t: Int, _ values: [(String, Double)], gap: Bool = false) {
            let readings = values.compactMap { TemperatureSensor(name: $0.0, celsius: $0.1) }
            let point = SamplePoint(
                time: start.addingTimeInterval(Double(t)), uptime: Double(t), gap: gap,
                values: [.temperature: readings.map(\.celsius).max() ?? 36, .cpu: 25])
            ring.add(point, sensors: readings)
        }
        add(0, [("A", 30)])
        add(1, [("A", 36), ("B", 51)])
        add(2, [("B", 49), ("A", 39)])
        add(3, [("B", 47)])
        add(12, [("A", 52)], gap: true)
        let a = ring.recent(seconds: 60, sensor: "A")
        XCTAssertEqual(a.map { $0[.temperature] }, [36, 39, nil, 52])
        XCTAssertEqual(a.last?.gap, true)
        XCTAssertEqual(ring.recent(seconds: 60).map { $0[.temperature] }, [51, 49, 47, 52])
        XCTAssertEqual(ring.recent(seconds: 60, sensor: "B").map { $0[.temperature] }, [51, 49, 47, nil])
        XCTAssertEqual(ring.recent(seconds: 5, sensor: "A").count, 1)
        XCTAssertEqual(a.map(\.time), ring.recent(seconds: 60).map(\.time))
    }

    func testFifteenMinuteLimitWithTwentyFourProbes() {
        let sensors = (0..<24).compactMap {
            TemperatureSensor(name: "PMU tdie\($0)", celsius: Double(30 + $0))
        }
        var ring = SampleWindow()
        for time in 0...3600 {
            ring.add(
                SamplePoint(
                    time: Date(timeIntervalSince1970: Double(time)), uptime: Double(time),
                    values: [.temperature: 53]), sensors: sensors)
        }
        for scale in [60, 300, 900] {
            let trace = ring.recent(seconds: scale, sensor: "PMU tdie5")
            XCTAssertEqual(trace.count, scale + 1)
            XCTAssertTrue(trace.allSatisfy { $0[.temperature] == 35 })
        }
        XCTAssertEqual(ring.recent(seconds: 3600, sensor: "PMU tdie18").count, 901)
    }
}
