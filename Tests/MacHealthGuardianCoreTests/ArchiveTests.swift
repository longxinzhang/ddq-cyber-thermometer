import Foundation
import XCTest
@testable import MacHealthGuardianCore

final class ArchiveTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(
        "ddq-test-\(UUID().uuidString)")
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }
    private func point(_ t: Double, _ seconds: Double? = nil) -> SamplePoint {
        SamplePoint(
            time: start.addingTimeInterval(t), uptime: seconds ?? t,
            values: [
                .temperature: 60, .cpu: 88, .memory: 75, .gpu: 6, .pressure: 40, .fan: 1210, .read: 20,
                .write: 30, .download: 40, .upload: 35, .swap: 7, .power: 12,
            ])
    }
    func testAggregateWeightsGapsAndRestore() throws {
        let store = HistoryStore(root: root, options: .init())
        store.prepare(at: start)
        for t: Double in [0, 1, 3, 40, 41] { store.record(point(t), level: .heavy) }
        store.flush()
        XCTAssertNil(store.info.problem)
        let reopened = HistoryStore(root: root, options: .init())
        reopened.prepare(at: start.addingTimeInterval(42))
        let today = try XCTUnwrap(reopened.info.today)
        XCTAssertEqual(today.meanCPU, 88)
        XCTAssertEqual(today.seconds, 4)
        XCTAssertEqual(today.highSeconds, 4)
        XCTAssertEqual(today.meanTemperature, 60)
        XCTAssertEqual(today.uploaded, 140)
        XCTAssertEqual(today.read, 80)
        XCTAssertEqual(today.wattHours, 48 / 3600.0)
        let rows = try reopened.reports(days: false, at: start.addingTimeInterval(42))
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(Report.csv(rows).split(separator: "\n").count, 2)
        XCTAssertNil(Report(data: Data(count: 240)))
    }
    func testEventsPrivacyAndClear() throws {
        let store = HistoryStore(root: root, options: .init())
        store.prepare(at: start)
        for i in 0...209 {
            store.append(MonitorEvent(point(Double(i)), reason: "事件 \(i)", process: "Private"))
        }
        XCTAssertEqual(store.info.events.count, 200)
        store.prepare(at: start.addingTimeInterval(210))
        XCTAssertEqual(store.info.events.last?.reason, "事件 10")
        XCTAssertNil(store.info.events.first?.process)
        store.configure(.init(names: true), at: start)
        store.append(MonitorEvent(point(211), reason: "mark", process: "private"))
        XCTAssertEqual(store.info.events.first?.process, "private")
        store.configure(.init(), at: start)
        XCTAssertNil(store.info.events.first?.process)
        let sentinel = root.appendingPathComponent("other")
        try Data([1]).write(to: sentinel)
        store.clear()
        XCTAssertEqual(store.info.bytes, 1)
        XCTAssertEqual(try Data(contentsOf: sentinel), Data([1]))
    }
    func testDisabledAndLowSpace() throws {
        let store = HistoryStore(root: root, options: .init(enabled: false))
        store.prepare(at: start)
        for i in 0...100 { store.record(point(Double(i)), level: .normal) }
        store.flush()
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        let blocked = HistoryStore(root: root, options: .init(), freeSpace: { _ in 100 })
        blocked.prepare(at: start)
        XCTAssertNotNil(blocked.info.problem)
        XCTAssertEqual(blocked.info.bytes, 0)
    }
    func testRetentionBoundaries() throws {
        let store = HistoryStore(root: root, options: .init(days: 7))
        store.prepare(at: start)
        for d in 0...95 {
            let age = Double(d) * 86400
            store.record(point(age), level: .normal)
            store.record(point(age + 1), level: .normal)
        }
        store.flush()
        let end = start.addingTimeInterval(95 * 86400 + 1)
        XCTAssertEqual(try store.reports(days: true, at: end).count, 90)
        XCTAssertEqual(try store.reports(days: false, at: end).count, 7)
        XCTAssertNil(store.info.problem)
    }
    func testMonthOfMinuteRecords() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["DDQ_STRESS"] == "1",
            "DDQ_STRESS=1 for the long disk growth check")
        let store = HistoryStore(root: root, options: .init())
        store.prepare(at: start)
        var peak = 0
        for i in 0...46080 {
            store.record(point(Double(i) * 60, Double(i)), level: .normal)
            if let problem = store.info.problem {
                XCTFail("\(i) \(problem) \(store.info.bytes)")
                return
            }
            peak = max(peak, store.info.bytes)
        }
        store.flush()
        let end = start.addingTimeInterval(46080 * 60)
        let minutes = try store.reports(days: false, at: end)
        print("DDQ 32-day simulation: \(minutes.count) records; peak \(peak) bytes")
        XCTAssertEqual(minutes.count, 43201)
        XCTAssertLessThan(peak, 32_000_000)
    }
}
