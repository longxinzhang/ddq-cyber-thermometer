import AppKit
import SwiftUI
import XCTest
@testable import MacHealthGuardian
@testable import MacHealthGuardianCore

final class PerformanceTests: XCTestCase {
    func testPlotKeepsGapsAndScalesBothSeries() {
        let start = Date(timeIntervalSince1970: 30)
        let values: [Double?] = [5, 8, nil, 3, 5, 1, 9, nil]
        let stamps: [Double] = [0, 1, 2, 3, 4, 10, 11, 12]
        let points = stamps.enumerated().map { i, stamp in
            SamplePoint(
                time: start.addingTimeInterval(stamp), uptime: stamp,
                values: [.download: values[i], .upload: 10.0].compactMapValues { $0 })
        }
        let summary = TrendSummary(points, .download)
        XCTAssertEqual(summary.low, 1)
        XCTAssertEqual(summary.high, 9)
        XCTAssertEqual(summary.average, 31.0 / 6)
        XCTAssertEqual(TrendSummary(points, .download, paired: .upload).high, 10)
        XCTAssertNil(TrendSummary(points, .power).average)
        let geometry = PlotPath(
            points: points, meter: .download,
            size: CGSize(width: 120, height: 50), start: start, duration: 12, floor: 0, ceiling: 10)
        XCTAssertEqual(geometry.line.currentPoint, CGPoint(x: 110, y: 5))
        XCTAssertNil(geometry.latest)
        var segments = 0
        geometry.line.applyWithBlock { if $0.pointee.type == .moveToPoint { segments += 1 } }
        XCTAssertEqual(segments, 3)
        let second = PlotPath(
            points: points, meter: .upload,
            size: CGSize(width: 120, height: 50), start: start, duration: 12, floor: 0, ceiling: 10)
        XCTAssertEqual(second.latest, CGPoint(x: 120, y: 0))
    }

    func testWindowDefaultsAndGeometry() {
        var settings = MonitorSettings()
        XCTAssertEqual(settings.windowFinish, .frost)
        settings.finish = .automatic
        XCTAssertEqual(settings.windowFinish, .automatic)
        let screen = NSRect(x: -1440, y: 40, width: 1440, height: 900)
        let list = MonitorLayout.list.frame(saved: nil, anchor: nil, visible: screen)
        let grid = MonitorLayout.grid.frame(saved: nil, anchor: list, visible: screen)
        XCTAssertEqual(list.maxX, grid.maxX)
        XCTAssertEqual(list.maxY, grid.maxY)
        let offscreen = NSRect(x: 4000, y: -900, width: 4, height: 3)
        let detail = MonitorLayout.detail.frame(saved: offscreen, anchor: nil, visible: screen)
        XCTAssertTrue(screen.contains(detail))
        XCTAssertEqual(detail.size, MonitorLayout.detail.minimum)
        XCTAssertEqual(
            QuickLinkEditor.height(count: 6, editing: false),
            QuickLinkEditor.height(count: 300, editing: false))
        XCTAssertLessThan(QuickLinkEditor.height(count: 1, editing: false), 210)
    }

    @MainActor func testSleepingDisplayKeepsRecordingWithoutRenderingOrScanning() async throws {
        let suite = "DDQ-screen-\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let model = MonitorModel(defaults: prefs, root: root)
        defer {
            model.stop()
            prefs.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        var draws = 0
        model.render = { draws += 1 }
        model.setVisible("window", true)
        XCTAssertTrue(model.scanning)
        model.setScreenAwake(false)
        XCTAssertFalse(model.scanning)
        XCTAssertTrue(model.trace(seconds: 60).isEmpty)
        model.ingest(.placeholder)
        XCTAssertEqual(draws, 0)
        XCTAssertEqual(model.trace(seconds: 60).count, 1)
        model.setScreenAwake(true)
        XCTAssertTrue(model.scanning)
        XCTAssertEqual(draws, 1)
        model.clear()
        XCTAssertTrue(model.trace(seconds: 60).isEmpty)
    }

    @MainActor func testMonitorReusesHostAndBackdrop() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DDQ_LIVE"] == "1", "Aqua window test")
        _ = NSApplication.shared
        let suite = "DDQ-host-\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let model = MonitorModel(defaults: prefs)
        model.rangeSeconds = 900
        model.preferences.overviewPinned = true
        let window = MonitorWindow(model: model, mode: .list)
        defer { window.close() }
        let host = try XCTUnwrap(window.contentView)
        func descendants(_ root: NSView) -> [NSView] {
            [root] + root.subviews.flatMap(descendants)
        }
        var shared: NativeBackdrop?
        for mode in [MonitorLayout.list, .grid, .detail, .grid, .list, .detail] {
            window.transition(to: mode)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(80))
            XCTAssertTrue(window.contentView === host)
            let views = descendants(host)
            let backdrops = views.compactMap { $0 as? NativeBackdrop }
            XCTAssertEqual(backdrops.count, 1)
            let backdrop = try XCTUnwrap(backdrops.first)
            if let shared { XCTAssertTrue(shared === backdrop) } else { shared = backdrop }
            XCTAssertEqual(window.level, mode == .detail ? .normal : .floating)
            XCTAssertEqual(model.rangeSeconds, 900)
            XCTAssertEqual(window.contentMinSize, mode.minimum)
            if mode != .detail { XCTAssertEqual(model.preferences.overviewGrid == true, mode == .grid) }
            XCTAssertEqual(host.subviews.filter { $0 is NSHostingView<MonitorContent> }.count, 1)
        }
        XCTAssertEqual(window.retainedLayouts, [.list, .grid, .detail])
        try await Task.sleep(for: .milliseconds(2250))
        XCTAssertEqual(window.retainedLayouts, [.detail])
    }
}
