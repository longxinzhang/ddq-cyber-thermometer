import XCTest
import AppKit
@testable import MacHealthGuardian
@testable import MacHealthGuardianCore

final class InteractionTests: XCTestCase {
    func testLinkListMigratesAndCanBeEmpty() throws {
        let key = "DDQ-links-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let store = QuickLinkSettings(defaults: defaults)
        let first = QuickLink(title: "A", urlString: "https://a.example")
        let second = QuickLink(title: "B", urlString: "https://b.example")
        store.links = [first, nil, second]
        XCTAssertEqual(store.entries, [first, second])
        for n in 0..<5 { store.save(QuickLink(title: "N\(n)", urlString: "https://example.com/\(n)")) }
        store.move(6, by: -6)
        store.save(QuickLink(title: "Edited", urlString: "example.com"), at: 1)
        XCTAssertEqual(store.entries.count, 7)
        XCTAssertEqual(store.entries[0].title, "N4")
        XCTAssertEqual(store.entries[1].urlString, "https://example.com")
        store.save(QuickLink(title: "Invalid", urlString: "file:///tmp/fake"))
        store.delete(at: 99)
        XCTAssertEqual(store.entries.count, 7)
        for i in (0...6).reversed() { store.delete(at: i) }
        XCTAssertTrue(QuickLinkSettings(defaults: defaults).entries.isEmpty)
    }

    @MainActor
    func testPlacementAvoidsOtherCardsAndClampsDisconnectedDisplays() async {
        let display = NSRect(x: -1420, y: 47, width: 1420, height: 856)
        let first = TilePlacement.available(size: NSSize(width: 325, height: 168), in: display, occupied: [])
        let second = TilePlacement.available(
            size: NSSize(width: 165, height: 168), in: display, occupied: [first])
        XCTAssertTrue(display.contains(first))
        XCTAssertTrue(display.contains(second))
        XCTAssertFalse(first.intersects(second))
        XCTAssertTrue(
            display.contains(
                TilePlacement.clamped(NSRect(x: 5000, y: 8000, width: 330, height: 180), in: display)))
    }

    @MainActor
    func testGrabAreaDistinguishesClickMoveAndRestore() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DDQ_LIVE"] == "1", "Aqua window test")
        _ = NSApplication.shared
        let key = "DDQ.test.origin.\(UUID())"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let display = try XCTUnwrap(NSScreen.main).visibleFrame
        let start = NSRect(x: display.minX + 60, y: display.minY + 60, width: 165, height: 168)
        let w = MovablePanel(
            contentRect: start, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        w.coordinateKey = key
        w.isReleasedWhenClosed = false
        w.alphaValue = 0
        defer { w.close() }
        let view = PanelGrabArea.Handle(frame: NSRect(origin: .zero, size: start.size))
        w.contentView = view
        var clicks = 0
        view.click = { clicks += 1 }
        w.present(temporarily: true)
        XCTAssertEqual(w.level, .floating)
        func event(_ type: NSEvent.EventType, _ x: Double, _ y: Double) throws -> NSEvent {
            try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 1,
                    windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        }
        view.mouseDown(with: try event(.leftMouseDown, 10, 20))
        view.mouseUp(with: try event(.leftMouseUp, 10, 20))
        XCTAssertEqual(clicks, 1)
        view.mouseDown(with: try event(.leftMouseDown, 10, 20))
        view.mouseDragged(with: try event(.leftMouseDragged, 100, 180))
        view.mouseUp(with: try event(.leftMouseUp, 10, 20))
        XCTAssertEqual(clicks, 1)
        let after = w.frame.origin
        XCTAssertEqual(after.x, start.minX + 90, accuracy: 1)
        XCTAssertEqual(after.y, start.minY + 160, accuracy: 1)
        XCTAssertEqual(w.level.rawValue, NSWindow.Level.normal.rawValue - 1)
        w.setFrameOrigin(start.origin)
        w.place(avoiding: [], preferSaved: true)
        XCTAssertEqual(w.frame.origin, after)
    }

    @MainActor
    func testSelectedPeriodPersistsAcrossViews() async throws {
        let suite = "DDQ-range-\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let first = MonitorModel(defaults: prefs)
        XCTAssertTrue(first.preferences.names)
        XCTAssertEqual(first.preferences.quota, 32)
        first.rangeSeconds = 900
        first.preferences.overviewGrid = true
        first.screen = .metric(.gpu)
        XCTAssertEqual(first.rangeSeconds, 900)
        let second = MonitorModel(defaults: prefs)
        XCTAssertEqual(second.rangeSeconds, 900)
        second.rangeSeconds = 300
        XCTAssertEqual(MonitorModel(defaults: prefs).rangeSeconds, 300)
    }

    @MainActor
    func testBookmarkWithoutOpenProcessPage() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["DDQ_LIVE"] == "1", "Local event collector test")
        let suite = "DDQ-event-\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let model = MonitorModel(defaults: prefs, root: folder)
        defer {
            model.stop()
            prefs.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        model.start()
        let sampler = SystemSampler()
        let sample = await Task.detached { sampler.sample() }.value
        model.ingest(sample)
        model.bookmark()
        model.bookmark()
        for _ in 0..<45 where !model.pendingEvents.isEmpty { try await Task.sleep(for: .milliseconds(70)) }
        XCTAssertFalse(model.scanning)
        XCTAssertTrue(model.pendingEvents.isEmpty)
        let event = try XCTUnwrap(model.archive.events.first)
        let detail = try XCTUnwrap(event.processes)
        XCTAssertFalse(detail.memory.isEmpty)
        XCTAssertFalse(detail.cpu.isEmpty)
        XCTAssertEqual(model.archive.events.dropFirst().first?.processes?.sampledAt, detail.sampledAt)
        model.preferences.names = false
        for _ in 0..<40 where model.archive.events.first?.processes != nil {
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertNil(model.archive.events.first?.processes)
    }
}
