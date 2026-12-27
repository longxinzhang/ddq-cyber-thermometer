import AppKit
import XCTest
@testable import MacHealthGuardian
@testable import MacHealthGuardianCore

final class PanelTests: XCTestCase {
    func testDefaultLayoutAndPairedDirections() throws {
        let panel = PanelLayout()
        XCTAssertEqual(
            PanelSlot.allCases.map { panel[$0] }, [.temperature, .pressure, .power, .cpu, .fan, .download])
        XCTAssertEqual(Meter.download.pairedMeter, .upload)
        XCTAssertEqual(Meter.read.pairedMeter, .write)
        XCTAssertNil(Meter.pressure.pairedMeter)
        let keys = panel.choices(fanless: false, battery: true).flatMap { $0 }
        XCTAssertEqual(Set(keys), Set(Meter.allCases.map(\.panelKey)))
        XCTAssertEqual(keys.count, Set(keys).count)
    }

    func testChangingOccupiedPositionsIsAnAtomicSwap() throws {
        var panel = PanelLayout()
        panel.assign(.cpu, to: .left)
        XCTAssertEqual(panel[.first], .pressure)
        XCTAssertEqual(panel[.left], .cpu)
        panel.assign(.pressure, to: .left)
        panel.assign(.memory, to: .right)
        XCTAssertNil(panel.position(of: .power))
        panel.assign(.pressure, to: .primary)
        XCTAssertEqual(panel[.primary], .pressure)
        XCTAssertEqual(panel[.left], .temperature)
        for slot in PanelSlot.allCases {
            for metric in Meter.allCases {
                panel.assign(metric, to: slot)
                XCTAssertEqual(panel[slot], metric.panelKey)
                XCTAssertEqual(Set(PanelSlot.allCases.map { panel[$0] }).count, 6)
                XCTAssertEqual(
                    try JSONDecoder().decode(PanelLayout.self, from: JSONEncoder().encode(panel)), panel)
            }
        }
    }

    func testFanlessLayoutAndMissingSensors() {
        let laptop = PanelLayout(fanless: true, battery: true)
        XCTAssertEqual(laptop[.second], .battery)
        XCTAssertFalse(laptop.choices(fanless: true, battery: true).joined().contains(.fan))
        let desktop = PanelLayout(fanless: true, battery: false)
        XCTAssertEqual(desktop[.second], .read)
        XCTAssertFalse(desktop.choices(fanless: true, battery: false).joined().contains(.battery))
        XCTAssertTrue(laptop.choices(fanless: true, battery: false).joined().contains(.battery))
    }

    func testLegacyAndDamagedPreferencesKeepUnrelatedOptions() throws {
        var settings = MonitorSettings()
        settings.style = .classic
        settings.quota = 256
        settings.font = 14
        let previous = try JSONEncoder().encode(settings)
        XCTAssertFalse(String(decoding: previous, as: UTF8.self).contains("customPanel"))
        let restored = try JSONDecoder().decode(MonitorSettings.self, from: previous)
        XCTAssertNil(restored.customPanel)
        XCTAssertEqual(restored.menuClick, .panel)
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: previous) as? [String: Any])
        for invalid in [
            [], ["unknown"], ["cpu", "cpu", "fan", "power", "memory", "swap"],
            ["cpu", "pressure", "gpu", "swap", "memory", "futureMeter"],
        ] as [[String]] {
            payload["customPanel"] = invalid
            let data = try JSONSerialization.data(withJSONObject: payload)
            let decoded = try JSONDecoder().decode(MonitorSettings.self, from: data)
            XCTAssertEqual(decoded.customPanel, PanelLayout())
            XCTAssertEqual(decoded.style, .classic)
            XCTAssertEqual(decoded.font, 14)
            XCTAssertEqual(decoded.quota, 256)
        }
    }

    @MainActor func testClickAndPanelPreferencesPersistIndependently() async throws {
        let suite = "DDQ.panel.settings.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = MonitorModel(defaults: defaults)
        let meters = model.preferences.meters
        model.preferences.menuClick = .overview
        model.preferences.overviewGrid = true
        model.assignPanelMetric(.pressure, to: .primary)
        model.assignPanelMetric(.gpu, to: .right)
        model.preferences.style = .classic
        let restored = MonitorModel(defaults: defaults)
        XCTAssertEqual(restored.preferences.menuClick, .overview)
        XCTAssertEqual(restored.preferences.menuClick.alternate, .panel)
        XCTAssertEqual(restored.panelLayout[.primary], .pressure)
        XCTAssertEqual(restored.panelLayout[.right], .gpu)
        XCTAssertEqual(restored.preferences.meters, meters)
        restored.preferences.customPanel = nil
        XCTAssertEqual(restored.panelLayout, restored.defaultPanel)
        XCTAssertEqual(restored.preferences.style, .classic)
        XCTAssertEqual(restored.preferences.overviewGrid, true)
        XCTAssertEqual(restored.preferences.menuClick, .overview)
        restored.preferences.menuClick = .panel
        XCTAssertEqual(MonitorSettings.load(defaults).menuClick, .panel)
    }

    @MainActor func testOpenPressureDirectlyAndRetainChartPeriod() async throws {
        let suite = "DDQ.panel.navigation.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = MonitorModel(defaults: defaults)
        model.rangeSeconds = 300
        for (k, group) in [
            (Meter.pressure, Meter.memory), (.swap, .memory), (.gpuTemperature, .gpu),
            (.cpuPower, .power), (.gpuPower, .power), (.latency, .download),
        ] {
            model.selectScreen(.metric(k))
            XCTAssertEqual(model.screen, .metric(group))
            XCTAssertEqual(model.chartOverride, k)
            XCTAssertFalse(model.scanning)
            model.selectScreen(.metric(group))
            XCTAssertNil(model.chartOverride)
        }
        model.selectScreen(.metric(.pressure))
        model.selectScreen(.appearance)
        XCTAssertNil(model.chartOverride)
        XCTAssertEqual(model.rangeSeconds, 300)
    }

    @MainActor func testOverviewDoesNotPreloadPanelAndDropsHiddenHost() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DDQ_LIVE"] == "1", "Aqua test")
        _ = NSApplication.shared
        let suite = "DDQ.panel.cache.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = MonitorModel(defaults: defaults)
        let presenter = MenuPresenter()
        let bar = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(bar) }
        let anchor = try XCTUnwrap(bar.button)
        presenter.track(anchor, model: model)
        let event = try XCTUnwrap(
            NSEvent.enterExitEvent(
                with: .mouseEntered, location: .zero,
                modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1,
                trackingNumber: 0, userData: nil))
        presenter.mouseEntered(with: event)
        model.preferences.menuClick = .overview
        try await Task.sleep(for: .milliseconds(110))
        XCTAssertFalse(presenter.hasCachedPanel)
        presenter.mouseEntered(with: event)
        try await Task.sleep(for: .milliseconds(110))
        XCTAssertFalse(presenter.hasCachedPanel)
        model.preferences.menuClick = .panel
        presenter.mouseEntered(with: event)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertTrue(presenter.hasCachedPanel)
        model.preferences.menuClick = .overview
        XCTAssertFalse(presenter.hasCachedPanel)
        XCTAssertFalse(model.scanning)
    }

    @MainActor func testRapidReopenAndClosingWhileOverviewPreferred() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DDQ_LIVE"] == "1", "Aqua test")
        _ = NSApplication.shared
        let suite = "DDQ.panel.close.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = MonitorModel(defaults: defaults)
        model.preferences.menuClick = .overview
        let presenter = MenuPresenter()
        let bar = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(bar) }
        let button = try XCTUnwrap(bar.button)
        button.title = "Test"
        presenter.track(button, model: model)
        try await waitForAnchor(button)
        presenter.present(from: button, model: model)
        try await Task.sleep(for: .milliseconds(210))
        XCTAssertTrue(presenter.isShown)
        presenter.dismiss()
        presenter.present(from: button, model: model)
        try await Task.sleep(for: .milliseconds(310))
        XCTAssertTrue(presenter.isShown)
        XCTAssertTrue(model.scanning)
        presenter.dismiss()
        XCTAssertFalse(model.scanning)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertFalse(presenter.isShown)
        XCTAssertFalse(presenter.hasCachedPanel)
        XCTAssertFalse(model.scanning)
    }

    @MainActor private func waitForAnchor(_ button: NSStatusBarButton) async throws {
        // Wait through the status item's insertion animation. Its nonempty frame can
        // still move during the first ticks, causing AppKit to dismiss a transient popover.
        var stableFrames = 0
        var lastFrame = NSRect.zero
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(30))
            guard let window = button.window, window.isVisible, !button.bounds.isEmpty else {
                stableFrames = 0
                continue
            }
            let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
            stableFrames = frame == lastFrame ? stableFrames + 1 : 0
            lastFrame = frame
            if stableFrames == 9 { break }
        }
        XCTAssertEqual(stableFrames, 9)
    }
    func testOverviewFitsTheClickedDisplayWithoutMovingWindowFrames() {
        let screen = NSRect(x: -1280, y: 40, width: 1280, height: 685)
        let button = NSRect(x: -1190, y: 725, width: 155, height: 26)
        let list = StatusOverviewLayout(grid: false, button: button, visible: screen)
        XCTAssertEqual(list.size.width, 370)
        XCTAssertEqual(list.size.height, 649)
        XCTAssertEqual(list.contentSize, list.size)
        let grid = StatusOverviewLayout(grid: true, button: button, visible: screen)
        XCTAssertTrue(grid.grid)
        XCTAssertEqual(grid.size, NSSize(width: 740, height: 568))
        let narrow = StatusOverviewLayout(
            grid: true, button: button,
            visible: NSRect(x: -1280, y: 300, width: 610, height: 425))
        XCTAssertFalse(narrow.grid)
        XCTAssertFalse(narrow.allowsGrid)
        XCTAssertLessThan(narrow.size.height, 425)
        XCTAssertEqual(narrow.contentSize.height, OverviewWindow.minimum(grid: false).height)
    }

    @MainActor func testStatusOverviewAnchorAndRelease() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DDQ_LIVE"] == "1", "Aqua test")
        _ = NSApplication.shared
        let suite = "DDQ.overview.popover.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let saved = NSStringFromRect(NSRect(x: 100, y: 120, width: 445, height: 630))
        defaults.set(saved, forKey: MonitorLayout.list.frameKey)
        let model = MonitorModel(defaults: defaults)
        model.preferences.menuClick = .overview
        model.rangeSeconds = 300
        let presenter = MenuPresenter()
        let bar = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            presenter.dismiss()
            NSStatusBar.system.removeStatusItem(bar)
        }
        let button = try XCTUnwrap(bar.button)
        button.title = "Overview"
        presenter.track(button, model: model)
        try await waitForAnchor(button)
        let window = try XCTUnwrap(button.window)
        let visible = try XCTUnwrap(window.screen).visibleFrame
        func checkAnchor() throws {
            let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
            let frame = try XCTUnwrap(presenter.presentedFrame)
            let layout = try XCTUnwrap(presenter.overviewLayout)
            let content = try XCTUnwrap(presenter.presentedContentSize)
            XCTAssertEqual(content.width, layout.size.width, accuracy: 1)
            XCTAssertEqual(content.height, layout.size.height, accuracy: 1)
            if anchor.midX - frame.width / 2 >= visible.minX + 8,
                anchor.midX + frame.width / 2 <= visible.maxX - 8
            {
                XCTAssertEqual(frame.midX, anchor.midX, accuracy: 2)
            }
            XCTAssertTrue(frame.minX <= anchor.midX && anchor.midX <= frame.maxX)
            XCTAssertLessThanOrEqual(abs(frame.maxY - anchor.minY), 12)
            XCTAssertGreaterThanOrEqual(frame.minY, visible.minY - 2)
            XCTAssertGreaterThanOrEqual(frame.width, layout.size.width - 2)
            XCTAssertLessThanOrEqual(frame.width, layout.size.width + 44)
            XCTAssertGreaterThanOrEqual(frame.height, layout.size.height - 2)
            XCTAssertLessThanOrEqual(frame.height, layout.size.height + 36)
            XCTAssertEqual(presenter.visibleMode, .overview)
            XCTAssertFalse(presenter.hasCachedPanel)
            XCTAssertFalse(model.scanning)
            XCTAssertEqual(model.rangeSeconds, 300)
        }
        presenter.present(from: button, model: model, mode: .overview)
        try await Task.sleep(for: .milliseconds(265))
        try checkAnchor()
        XCTAssertEqual(presenter.overviewLayout?.grid, false)
        button.title = "Overview · 54°C · 65%"
        try await Task.sleep(for: .milliseconds(490))
        try checkAnchor()
        if presenter.overviewLayout?.allowsGrid == true {
            presenter.switchOverviewLayout(from: button)
            try await Task.sleep(for: .milliseconds(310))
            try checkAnchor()
            XCTAssertEqual(model.preferences.overviewGrid, true)
        }
        presenter.present(from: button, model: model, mode: .panel)
        try await Task.sleep(for: .milliseconds(320))
        XCTAssertEqual(presenter.visibleMode, .panel)
        XCTAssertEqual(try XCTUnwrap(presenter.presentedContentSize).width, 368, accuracy: 1)
        XCTAssertTrue(model.scanning)
        presenter.present(from: button, model: model, mode: .overview)
        try await Task.sleep(for: .milliseconds(280))
        try checkAnchor()
        presenter.dismiss()
        try await Task.sleep(for: .milliseconds(340))
        XCTAssertNil(presenter.visibleMode)
        XCTAssertNil(presenter.overviewLayout)
        XCTAssertFalse(presenter.hasCachedPanel)
        XCTAssertEqual(defaults.string(forKey: MonitorLayout.list.frameKey), saved)
        XCTAssertNil(defaults.string(forKey: MonitorLayout.grid.frameKey))
    }

    @MainActor func testStandaloneButtonClosesOnlyTheOverviewAndRestoresWindowFrame() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DDQ_LIVE"] == "1", "Aqua test")
        _ = NSApplication.shared
        let suite = "DDQ.overview.standalone.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = MonitorModel(defaults: defaults)
        model.preferences.menuClick = .overview
        model.rangeSeconds = 300
        let presenter = MenuPresenter()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            presenter.dismiss()
            NSStatusBar.system.removeStatusItem(item)
        }
        let anchor = try XCTUnwrap(item.button)
        anchor.title = "Overview"
        presenter.track(anchor, model: model)
        try await waitForAnchor(anchor)
        XCTAssertNil(presenter.detachOverview())

        let screen = try XCTUnwrap(anchor.window?.screen).visibleFrame
        let saved = MonitorLayout.list.frame(
            saved: NSRect(x: screen.minX + 30, y: screen.minY + 30, width: 380, height: 600), anchor: nil,
            visible: screen)
        defaults.set(NSStringFromRect(saved), forKey: MonitorLayout.list.frameKey)
        presenter.present(from: anchor, model: model, mode: .overview)
        try await Task.sleep(for: .milliseconds(250))
        let layout = try XCTUnwrap(presenter.detachOverview())
        XCTAssertEqual(layout, .list)
        XCTAssertFalse(presenter.isShown)
        XCTAssertNil(presenter.overviewLayout)
        XCTAssertNil(presenter.detachOverview())
        let window = MonitorWindow(model: model, mode: layout)
        defer { window.close() }
        XCTAssertEqual(window.frame, saved)
        XCTAssertEqual(model.rangeSeconds, 300)
        XCTAssertFalse(model.scanning)

        model.preferences.overviewGrid = true
        presenter.present(from: anchor, model: model, mode: .overview)
        try await Task.sleep(for: .milliseconds(250))
        let expected: MonitorLayout = presenter.overviewLayout?.allowsGrid == true ? .grid : .list
        let next = try XCTUnwrap(presenter.detachOverview())
        XCTAssertEqual(next, expected)
        let gridFrame = MonitorLayout.grid.frame(
            saved: NSRect(x: screen.minX + 100, y: screen.minY + 70, width: 720, height: 576),
            anchor: nil, visible: screen)
        defaults.set(NSStringFromRect(gridFrame), forKey: MonitorLayout.grid.frameKey)
        window.transition(to: next)
        XCTAssertEqual(window.mode, expected)
        if expected == .grid { XCTAssertEqual(window.frame, gridFrame) }
        XCTAssertNil(presenter.visibleMode)
        XCTAssertNil(presenter.overviewLayout)
        XCTAssertEqual(model.preferences.menuClick, .overview)
        XCTAssertEqual(model.rangeSeconds, 300)
        XCTAssertFalse(model.scanning)

        presenter.present(from: anchor, model: model, mode: .panel)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertNil(presenter.detachOverview())
        XCTAssertEqual(presenter.visibleMode, .panel)
    }
}
