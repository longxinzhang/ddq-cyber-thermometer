import Foundation
import XCTest
@testable import MacHealthGuardianCore
@testable import MacHealthGuardian

final class TemperatureDetailsTests: XCTestCase {
    private func sample(
        _ second: Int, _ readings: [(String, Double)], battery: Bool = false,
        fanless: Bool = false
    ) -> SystemSnapshot {
        let sensors = readings.compactMap { TemperatureSensor(name: $0.0, celsius: $0.1) }
        let chip = ChipTemperature(source: .hid, sensors: sensors)
        var snapshot = SystemSnapshot(
            memory: .empty, network: .empty, cpuUsage: 10,
            coreTemperatureC: chip.value, fan: fanless ? .fanless : .unknown, thermalState: .nominal,
            updatedAt: Date(timeIntervalSince1970: Double(second)))
        snapshot.hardware.chipTemperature = chip
        snapshot.hardware.uptime = Double(second)
        if battery {
            snapshot.hardware.battery = BatteryReading(
                percent: 72, charging: false, plugged: false,
                cycles: 51, health: 94, watts: 7)
        }
        return snapshot
    }

    @MainActor func testSelectionKeepsHighestOnMenuAndNeverSwitchesToAnotherProbe() async throws {
        let suite = "DDQ.temperature.\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let model = MonitorModel(defaults: prefs, root: folder)
        model.preferences.history = false
        model.preferences.events = false
        defer {
            model.stop()
            prefs.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }

        model.ingest(sample(0, [("A", 32.5), ("B", 40)]))
        model.rangeSeconds = 300
        model.inspectSensor("absent")
        XCTAssertNil(model.selectedSensor)
        model.inspectSensor("A")
        XCTAssertEqual(model.selectedSensor, "A")
        XCTAssertEqual(model.trace(seconds: 300, sensor: "A").last?[.temperature], 32.5)
        XCTAssertEqual(model.point[.temperature], 40)
        XCTAssertEqual(model.trace(seconds: 300).last?[.temperature], 40)
        model.ingest(sample(1, [("B", 60)]))
        XCTAssertEqual(model.selectedSensor, "A")
        XCTAssertNil(model.trace(seconds: 300, sensor: "A").last?[.temperature])
        model.ingest(sample(2, [("B", 48), ("A", 33)]))
        XCTAssertEqual(model.trace(seconds: 300, sensor: "A").map { $0[.temperature] }, [32.5, nil, 33])
        XCTAssertEqual(model.trace(seconds: 300, sensor: "B").map { $0[.temperature] }, [40, 60, 48])
        model.selectScreen(.metric(.temperature))
        XCTAssertNil(model.selectedSensor)
        XCTAssertEqual(model.rangeSeconds, 300)
        model.inspectSensor("B")
        model.screen = .metric(.memory)
        XCTAssertNil(model.selectedSensor)
        model.selectScreen(.metric(.temperature))
        model.inspectSensor("A")
        model.clear()
        XCTAssertNil(model.selectedSensor)
        XCTAssertTrue(model.trace(seconds: 300, sensor: "A").isEmpty)
    }

    func testOrderHoldsUnderPointerButReadingsStayLive() {
        let first = sample(0, [("A", 40), ("B", 39), ("C", 38)]).hardware.chipTemperature
        let next = sample(1, [("A", 35), ("B", 50), ("D", 42)]).hardware.chipTemperature
        let held = next.ordered(holding: first.ranked.map(\.name))
        XCTAssertEqual(held.map(\.name), ["A", "B", "D"])
        XCTAssertEqual(held.first?.celsius, 35)
        XCTAssertEqual(next.ordered(holding: nil).map(\.name), ["B", "D", "A"])
        XCTAssertEqual(next.highest?.name, "B")
    }

    func testNotebookAndDesktopKeepSeparateCoolingAndTemperatureMetrics() {
        for (battery, fanless) in [(true, true), (true, false), (false, false), (false, true)] {
            let system = sample(
                15, [("PMU tdie1", 41), ("PMU tdie2", 39)], battery: battery, fanless: fanless)
            let point = SamplePoint(system)
            let panel = PanelLayout(fanless: system.fan.isFanless, battery: system.hardware.battery != nil)
            XCTAssertEqual(panel[.primary], .temperature)
            XCTAssertEqual(panel[.second], fanless ? (battery ? .battery : .read) : .fan)
            XCTAssertEqual(point[.temperature], 41)
            XCTAssertEqual(point[.battery], battery ? 72 : nil)
            XCTAssertEqual(system.hardware.chipTemperature.mean, 40)
        }
    }

    func testSingleValueAndMissingReadingsStayUnambiguous() {
        XCTAssertNotEqual(ChipTemperature().hint, ChipTemperature(commandReading: 42).hint)
        XCTAssertEqual(temperatureDetail(nil), "—")
        XCTAssertEqual(temperatureDetail(41.75), "41.8°C")
        XCTAssertEqual(Meter.temperature.title, "芯片温度")
    }
}
