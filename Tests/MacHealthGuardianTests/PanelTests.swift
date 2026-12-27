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
}
