import XCTest
import AppKit
import SwiftUI
@testable import MacHealthGuardian
@testable import MacHealthGuardianCore

final class SurfaceTests: XCTestCase {
    func testMigrateDisplaySettings() throws {
        let suite = "DDQ-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var p = MonitorSettings.load(defaults)
        XCTAssertEqual(p.meters, [.temperature, .cpu, .memory])
        defaults.set(["cpuUsage", "memoryPressure"], forKey: "menuBarDisplayMetrics")
        p = MonitorSettings.load(defaults)
        XCTAssertEqual(p.meters, [.pressure, .cpu, .temperature, .download, .upload])
        p.meters = [.cpu]
        p.toggle(.cpu)
        XCTAssertEqual(p.meters, [.cpu])
        p.toggle(.memory)
        p.toggle(.cpu)
        p.toggle(.cpu)
        XCTAssertEqual(p.meters, [.memory, .cpu])
        p.font = 90
        defaults.set(try JSONEncoder().encode(p), forKey: MonitorSettings.key)
        XCTAssertEqual(MonitorSettings.load(defaults).font, 15)
    }

    func testSharedCursorSnapsAndSkipsGaps() {
        let t = Date()
        let trace = [0.0, 2.0, 4.0, 20.0].map {
            SamplePoint(time: t.addingTimeInterval($0), uptime: $0, values: [.cpu: $0])
        }
        XCTAssertEqual(trace.sample(atFraction: 0)?.uptime, 0)
        XCTAssertEqual(trace.sample(atFraction: 0.11)?.uptime, 2)
        XCTAssertNil(trace.sample(atFraction: 0.55))
        XCTAssertEqual(trace.sample(atFraction: 1)?.uptime, 20)
        XCTAssertNil([SamplePoint]().sample(atFraction: 0.2))
    }

    @MainActor
    func testProcessesFollowVisibleDetails() async {
        let suite = "DDQ-pane-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = MonitorModel(defaults: defaults)
        XCTAssertFalse(model.scanning)
        model.setVisible("window", true)
        XCTAssertTrue(model.scanning)
        model.screen = .appearance
        XCTAssertFalse(model.scanning)
        model.setVisible("pop", true)
        XCTAssertTrue(model.scanning)
        model.setVisible("pop", false)
        XCTAssertFalse(model.scanning)
        model.screen = .processes
        XCTAssertTrue(model.scanning)
        model.setVisible("window", false)
        XCTAssertFalse(model.scanning)
    }

    func testSidebarFitsBothHardwareLists() {
        for meters in 5...9 {
            for height: CGFloat in [548, 576, 640, 720, 1100] {
                let layout = SidebarLayout(height: height, meters: meters)
                XCTAssertGreaterThanOrEqual(layout.row, 27)
                XCTAssertLessThanOrEqual(SidebarLayout.reserved + CGFloat(meters + 6) * layout.row, height)
            }
        }
    }

    func testClassicPreferencesStayIndependent() throws {
        let suite = "DDQ-classic-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var p = MonitorSettings.load(defaults)
        p.style = .classic
        XCTAssertEqual(p.classicColumns, [.pressure, .memory, .cpu])
        p.toggleClassic(.pressure)
        p.toggleClassic(.memory)
        p.toggleClassic(.cpu)
        XCTAssertEqual(p.classicColumns, [.cpu])
        XCTAssertEqual(p.meters, BarPreset.daily.meters)
        defaults.set(try JSONEncoder().encode(p), forKey: MonitorSettings.key)
        XCTAssertEqual(MonitorSettings.load(defaults), p)
        p.toggleClassic(.pressure)
        XCTAssertEqual(p.classicColumns, [.pressure, .cpu])
    }

    @MainActor
    func testRateFormats() async {
        XCTAssertEqual(ClassicStatus.speed(86_000), "86.0KB")
        XCTAssertEqual(ClassicStatus.speed(84_900), "84.9KB")
        XCTAssertEqual(ClassicStatus.speed(999_999), "1.00MB")
        XCTAssertEqual(ClassicStatus.speed(nil), "—")
    }

    @MainActor
    func testNativeSurfaces() async throws {
        guard let directory = ProcessInfo.processInfo.environment["DDQ_SNAPSHOTS"] else {
            throw XCTSkip("Set DDQ_SNAPSHOTS to an output directory to render with AppKit")
        }
        _ = NSApplication.shared
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        NSApp.applicationIconImage = NSImage(contentsOf: path.appendingPathComponent("Assets/AppIcon.png"))
        let suite = "ddq-ui-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let location = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: location, withIntermediateDirectories: true)
        let model = MonitorModel(defaults: defaults, root: location.appendingPathComponent(suite))
        model.preferences.history = false
        defer { model.stop() }
        let system = SystemSampler()
        let live = ProcessInfo.processInfo.environment["DDQ_LIVE"] == "1"
        let count = live ? 63 : 8
        let monitor = ProcessCPUMonitor()
        var measuredRanks = [Resource: [Contributor]]()
        monitor.onRanks = { measuredRanks = $0 }
        if live { monitor.start() }
        for i in 1...count {
            let sample = await Task.detached { system.sample() }.value
            model.ingest(sample)
            let chip = sample.hardware.chipTemperature
            XCTAssertEqual(sample.coreTemperatureC, chip.value)
            if let sensor = chip.highest {
                XCTAssertEqual(chip.sensors.map(\.celsius).max(), chip.value)
                XCTAssertEqual(chip.sensors.count, Set(chip.sensors.map(\.id)).count)
                XCTAssertEqual(
                    model.trace(seconds: 60, sensor: sensor.name).last?[.temperature], sensor.celsius)
            }
            if i < count { try await Task.sleep(for: .milliseconds(live ? 1000 : 1050)) }
            if live && (i % 10 == 0 || i == count) {
                print(
                    "Sample", i,
                    sample.summaryText.components(separatedBy: "\n").filter {
                        $0.contains("功耗") || $0.contains("GPU:") || $0.contains("CPU 用户")
                    }.joined(separator: "  "))
            }
        }
        if live {
            monitor.stop()
            XCTAssertFalse(measuredRanks[.cpu]?.isEmpty ?? true)
            XCTAssertFalse(measuredRanks[.memory]?.isEmpty ?? true)
            XCTAssertNotNil(measuredRanks[.growth])
            XCTAssertNotNil(model.point[.cpu])
            print(
                "Measured CPU, memory, growth rankings", measuredRanks[.cpu]?.count ?? 0,
                measuredRanks[.memory]?.count ?? 0, measuredRanks[.growth]?.count ?? 0)
            XCTAssertGreaterThan(model.archive.today?.seconds ?? 0, 55)
        }
        model.ranks = [.cpu: [Contributor(id: 1, name: "示例进程", value: 18.2)]]
        func capture<V: View>(_ view: V, _ name: String, _ dimensions: NSSize? = nil) async throws {
            let window = NSWindow(
                contentRect: NSRect(x: -4800, y: 0, width: 1, height: 1),
                styleMask: name.hasPrefix("framed")
                    ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : .borderless,
                backing: .buffered, defer: false)
            if name.hasPrefix("framed") {
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
            }
            window.isReleasedWhenClosed = false
            window.backgroundColor = .clear
            window.isOpaque = false
            window.appearance = NSAppearance(named: name.hasSuffix("dark") ? .darkAqua : .aqua)
            let host = NSHostingView(rootView: view)
            window.contentView = host
            window.displayIfNeeded()
            let size = dimensions ?? host.fittingSize
            window.setContentSize(size)
            XCTAssertGreaterThan(size.width, 120)
            XCTAssertGreaterThan(size.height, 80)
            XCTAssertLessThan(size.width, 1100)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(140))
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: location.appendingPathComponent(name + ".png"))
            if name.hasPrefix("framed") {
                for key in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                    let control = try XCTUnwrap(window.standardWindowButton(key))
                    let frame = control.convert(control.bounds, to: host)
                    let clearance =
                        SidebarLayout.top - (host.isFlipped ? frame.maxY : host.bounds.height - frame.minY)
                    XCTAssertGreaterThanOrEqual(clearance, 6)
                }
                if let frame = host.superview,
                    let composed = frame.bitmapImageRepForCachingDisplay(in: frame.bounds)
                {
                    frame.cacheDisplay(in: frame.bounds, to: composed)
                    let png = try XCTUnwrap(composed.representation(using: .png, properties: [:]))
                    try png.write(to: location.appendingPathComponent(name + "-whole.png"))
                }
            }
            window.close()
        }
        try await capture(MenuPanel(model: model), "menu")
        try await capture(MenuPanel(model: model, editing: true), "menu-editor-dark")
        model.assignPanelMetric(.pressure, to: .primary)
        model.assignPanelMetric(.download, to: .left)
        model.assignPanelMetric(.read, to: .right)
        model.preferences.panel = 12
        try await capture(MenuPanel(model: model), "menu-traffic")
        model.preferences.panel = 15
        try await capture(MenuPanel(model: model, editing: true), "menu-traffic-editor-dark")
        model.preferences.customPanel = nil
        try await capture(MenuPanel(model: model), "menu-dark")
        let screens: [(Screen, String)] = [
            (.metric(.cpu), "cpu"), (.device, "device"), (.metric(.power), "power"),
            (.metric(.read), "disks"), (.metric(.temperature), "temperature"), (.metric(.gpu), "gpu"),
            (.metric(.download), "network"), (.metric(.memory), "memory"), (.appearance, "settings"),
            (.storage, "storage"), (.today, "daily"), (.history, "timeline"), (.widgets, "tiles"),
        ]
        model.bookmark()
        for (screen, name) in screens {
            model.screen = screen
            try await capture(
                MonitorContent(model: model, mode: .detail), name, NSSize(width: 930, height: 640))
        }
        model.screen = .metric(.temperature)
        try await capture(
            MonitorContent(model: model, mode: .detail), "window-dark", NSSize(width: 930, height: 640))
        model.preferences.finish = .frost
        let quick = MonitorContent(
            model: model, mode: .list, resources: path.appendingPathComponent("Assets"))
        try await capture(quick, "overview", OverviewWindow.size(grid: false))
        try await capture(quick, "overview-dark", OverviewWindow.size(grid: false))
        try await capture(quick, "overview-min", OverviewWindow.minimum(grid: false))
        model.preferences.overviewGrid = true
        let tiles = MonitorContent(
            model: model, mode: .grid, resources: path.appendingPathComponent("Assets"))
        try await capture(tiles, "grid", OverviewWindow.size(grid: true))
        try await capture(tiles, "grid-dark", OverviewWindow.size(grid: true))
        try await capture(tiles, "grid-min", OverviewWindow.minimum(grid: true))
        model.preferences.overviewGrid = false
        try await capture(
            MonitorContent(model: model, mode: .detail), "framed-dark", NSSize(width: 930, height: 640))
        if let sensor = model.snapshot.hardware.chipTemperature.highest {
            model.inspectSensor(sensor.name)
            try await capture(
                MonitorContent(model: model, mode: .detail),
                "framed-temperature-sensor-min", NSSize(width: 770, height: 548))
            model.inspectSensor(nil)
        }
        model.screen = .today
        try await capture(
            MonitorContent(model: model, mode: .detail), "framed-min-dark", NSSize(width: 770, height: 548))
        model.screen = .widgets
        try await capture(
            MonitorContent(model: model, mode: .detail), "widgets-dark", NSSize(width: 930, height: 640))
        try await capture(
            MonitorContent(model: model, mode: .detail), "widgets-min", NSSize(width: 770, height: 548))
        model.screen = .appearance
        model.preferences.usesCustomBar = true
        model.preferences.style = .classic
        try await capture(
            MonitorContent(model: model, mode: .detail), "classic-dark", NSSize(width: 930, height: 760))
        model.preferences.style = .icon
        model.screen = .metric(.temperature)
        try await capture(
            MonitorContent(model: model, mode: .detail), "frost-dark", NSSize(width: 930, height: 640))
        model.screen = .appearance
        try await capture(
            MonitorContent(model: model, mode: .detail), "frost-settings", NSSize(width: 930, height: 760))
        model.screen = .metric(.gpu)
        try await capture(
            MonitorContent(model: model, mode: .detail), "frost-gpu", NSSize(width: 930, height: 710))
        model.screen = .metric(.temperature)
        try await capture(
            MonitorContent(model: model, mode: .detail), "frost", NSSize(width: 930, height: 640))
        model.preferences.finish = .opaque
        try await capture(
            MonitorContent(model: model, mode: .detail), "opaque", NSSize(width: 930, height: 640))
        model.preferences.finish = .automatic
        try await capture(FloatingMonitor(model: model), "pin")
        try await capture(DesktopTile(model: model, network: false), "card")
        let sample = SamplePoint(
            time: Date(), uptime: 10,
            values: [
                .temperature: 50, .memory: 76, .pressure: 60, .cpu: 21, .download: 86000, .upload: 84900,
            ])
        for font: Double in [10, 13, 15] {
            var pref = MonitorSettings()
            pref.font = font
            let appearance = try XCTUnwrap(NSAppearance(named: .darkAqua))
            let classic = ClassicStatus.render(sample, level: .normal, settings: pref, appearance: appearance)
            let active = ClassicStatus.render(
                model.point, level: model.level, settings: pref, appearance: appearance)
            XCTAssertEqual(classic.size, active.size)
            XCTAssertEqual(classic.size.height, 22)
            let image = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(classic.tiffRepresentation)))
            let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
            try png.write(to: location.appendingPathComponent("classic-\(Int(font)).png"))
        }
        model.preferences.finish = .frost
        for count in [0, 1, 7] {
            model.quickLinks.links = (0..<count).map {
                QuickLink(title: "示例文档 \($0 + 1)", urlString: "https://example.com/\($0)")
            }
            try await capture(
                QuickLinkEditor(model.quickLinks).modifier(WindowTheme(model: model)),
                "framed-links-\(count)-dark",
                NSSize(width: 516, height: QuickLinkEditor.height(count: count, editing: false)))
        }
        let bar = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(bar) }
        let button = try XCTUnwrap(bar.button)
        let renderer = StatusImageRenderer()
        for style in BarStyle.allCases {
            model.preferences.style = style
            for preset in BarPreset.allCases {
                model.preferences.meters = preset.meters
                renderer.apply(to: button, model: model, maximum: 340)
                if style == .classic {
                    XCTAssertGreaterThan(try XCTUnwrap(button.image).size.width, 70)
                    XCTAssertEqual(button.imagePosition, .imageOnly)
                    continue
                }
                XCTAssertGreaterThan(button.attributedTitle.size().width, 0)
                XCTAssertLessThanOrEqual(button.attributedTitle.size().width, 370)
            }
        }
    }
}
