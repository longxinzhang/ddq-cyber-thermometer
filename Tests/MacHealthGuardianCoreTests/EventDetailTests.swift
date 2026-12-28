import XCTest
@testable import MacHealthGuardianCore

final class EventDetailTests: XCTestCase {
    func testCustomLimits() {
        XCTAssertEqual(HistoryOptions(limitMB: 1).limit, 16_000_000)
        XCTAssertEqual(HistoryOptions(limitMB: 173).limit, 173_000_000)
        XCTAssertEqual(HistoryOptions(limitMB: 1200).limit, 1_000_000_000)
        XCTAssertEqual(HistoryOptions(days: 300, limitMB: 16).days, 14)
        XCTAssertEqual(HistoryOptions(days: 730, limitMB: 1000).days, 730)
    }

    func testAttachReopenPrivacyAndClear() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date(), opts = HistoryOptions(limitMB: 1000, names: true)
        let sample = SamplePoint(time: now, uptime: 12, values: [.temperature: 62, .cpu: 78])
        let store = HistoryStore(root: folder, options: opts)
        store.prepare(at: now)
        XCTAssertLessThan(store.info.bytes, 200_000)
        let e1 = MonitorEvent(sample, reason: "manual"), e2 = MonitorEvent(sample, reason: "thermal")
        store.append(e1)
        store.append(e2)
        let contributors = (1...5).map {
            Contributor(id: Int32($0), name: "/Users/example/Test\($0)", value: Double(100 - $0))
        }
        let detail = EventProcesses(
            sampledAt: now,
            rankings: [.cpu: contributors, .memory: contributors, .read: contributors, .write: contributors])
        XCTAssertEqual(detail.cpu.count, 3)
        XCTAssertEqual(detail.cpu.first?.name, "Test1")
        store.attach(detail, to: e1.id)
        store.attach(
            EventProcesses(sampledAt: now.addingTimeInterval(120), rankings: [.cpu: contributors]), to: e2.id)
        let reopened = HistoryStore(root: folder, options: opts)
        reopened.prepare(at: now)
        XCTAssertNil(reopened.info.problem)
        XCTAssertNil(reopened.info.events.first?.processes)
        XCTAssertEqual(reopened.info.events.last?.processes, detail)
        reopened.configure(.init(names: false), at: now)
        reopened.configure(opts, at: now)
        XCTAssertNil(reopened.info.events.last?.processes)
        XCTAssertNil(reopened.info.events.last?.process)
        reopened.clear()
        reopened.attach(detail, to: e1.id)
        XCTAssertTrue(reopened.info.events.isEmpty)
        XCTAssertEqual(reopened.info.bytes, 0)
    }

    func testEventCaptureCost() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DDQ_LIVE"] == "1", "Real process benchmark")
        let t = clock()
        let output = try await EventProcesses.capture()
        let used = 1000 * Double(clock() - t) / Double(CLOCKS_PER_SEC)
        print(
            "Event collector process CPU ms", used, "rank counts", output.cpu.count, output.memory.count,
            output.read.count, output.write.count)
        XCTAssertFalse(output.cpu.isEmpty)
        XCTAssertFalse(output.memory.isEmpty)
    }
}
