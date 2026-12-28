import AppKit
import XCTest
@testable import MacHealthGuardian
@testable import MacHealthGuardianCore

final class NativeStatusMenuTests: XCTestCase {
    func testExistingProfileDoesNotOptInToAnotherBarOrSlowerSampling() throws {
        let suite = "DDQ.bar.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["memoryUsage", "cpuUsage"], forKey: "menuBarDisplayMetrics")
        var preferences = MonitorSettings.load(defaults)
        XCTAssertFalse(preferences.usesCustomBar)
        XCTAssertEqual(preferences.backgroundInterval, 1)
        preferences.menuClick = .overview
        preferences.style = .text
        defaults.set(try JSONEncoder().encode(preferences), forKey: MonitorSettings.key)
        XCTAssertFalse(MonitorSettings.load(defaults).usesCustomBar)
        preferences.usesCustomBar = true
        defaults.set(try JSONEncoder().encode(preferences), forKey: MonitorSettings.key)
        XCTAssertTrue(MonitorSettings.load(defaults).usesCustomBar)
        XCTAssertEqual(MenuBarDisplaySettings(defaults: defaults).metrics, [.memoryUsage, .cpuUsage])
    }

    @MainActor
    func testNativeMenuSurvivesMonitoringAndModeChanges() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DDQ_LIVE"] == "1", "Aqua status item test")
        _ = NSApplication.shared
        let suite = "DDQ.native.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let display = MenuBarDisplaySettings(defaults: defaults)
        display.metrics = [.memoryUsage, .cpuUsage]
        let model = MonitorModel(defaults: defaults)
        let delegate = AppDelegate(model: model)
        let bar = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            model.stop()
            NSStatusBar.system.removeStatusItem(bar)
            defaults.removePersistentDomain(forName: suite)
            withExtendedLifetime(delegate) {}
        }
        delegate.configureStatusItem(bar)
        let button = try XCTUnwrap(bar.button)
        let menu = try XCTUnwrap(bar.menu)
        let firstImage = try XCTUnwrap(button.image)
        XCTAssertEqual(button.imagePosition, .imageOnly)
        XCTAssertEqual(button.toolTip, model.snapshot.toolTipText)
        XCTAssertTrue(button.toolTip?.contains("核心温度") == true)
        XCTAssertEqual(firstImage.size.height, 22)
        XCTAssertEqual(bar.length, firstImage.size.width)
        let originalWidth = bar.length

        model.preferences.menuClick = .overview
        model.preferences.style = .text
        model.assignPanelMetric(.gpu, to: .primary)
        model.selectScreen(.processes)
        XCTAssertTrue(bar.menu === menu)
        XCTAssertEqual(bar.length, originalWidth)
        let owner = try XCTUnwrap(menu.delegate as? NativeStatusMenu)
        owner.menuWillOpen(menu)
        XCTAssertTrue(model.scanning)
        XCTAssertTrue(menu.item(at: 0) is DownloadsFolderMenuItem)
        XCTAssertEqual(menu.item(at: 0)?.title, "打开访达下载文件夹")
        XCTAssertTrue(menu.items.contains { $0.view is MonthCalendarMenuView })
        XCTAssertTrue(menu.items.contains { $0.view is CPUProcessesMenuView })
        XCTAssertEqual(menu.item(withTitle: "内存压力")?.state, .off)
        XCTAssertEqual(menu.item(withTitle: "内存占用")?.state, .on)
        model.setVisible("window", true)
        owner.menuDidClose(menu)
        XCTAssertTrue(model.scanning)
        model.setVisible("window", false)
        XCTAssertFalse(model.scanning)

        model.preferences.usesCustomBar = true
        XCTAssertNil(bar.menu)
        XCTAssertNotNil(button.action)
        model.preferences.usesCustomBar = false
        XCTAssertTrue(bar.menu === menu)
        XCTAssertEqual(button.image?.size, firstImage.size)
        XCTAssertEqual(button.toolTip, model.snapshot.toolTipText)
        XCTAssertEqual(bar.length, originalWidth)
        XCTAssertEqual(display.metrics, [.memoryUsage, .cpuUsage])

        owner.menuWillOpen(menu)
        let cpu = try XCTUnwrap(menu.item(withTitle: "CPU 占用"))
        menu.performActionForItem(at: menu.index(of: cpu))
        XCTAssertEqual(display.metrics, [.memoryUsage])
        XCTAssertLessThan(bar.length, originalWidth)
        XCTAssertFalse(try XCTUnwrap(menu.item(withTitle: "内存占用")).isEnabled)
        owner.menuDidClose(menu)
    }

    @MainActor
    func testOriginalMenuOpensMonitoringWindowAndKeepsItsOwnReadings() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DDQ_LIVE"] == "1", "Aqua window test")
        _ = NSApplication.shared
        let suite = "DDQ.monitor.navigation.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let model = MonitorModel(defaults: defaults, root: root)
        let delegate = AppDelegate(model: model)
        let bar = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            model.stop()
            NSStatusBar.system.removeStatusItem(bar)
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
            withExtendedLifetime(delegate) {}
        }
        delegate.configureStatusItem(bar)
        let menu = try XCTUnwrap(bar.menu)
        let submenu = try XCTUnwrap(menu.item(withTitle: "系统监控")?.submenu)
        let entry = try XCTUnwrap(submenu.item(withTitle: "资源排行"))
        submenu.performActionForItem(at: submenu.index(of: entry))
        let window = try XCTUnwrap(NSApp.windows.compactMap { $0 as? MonitorWindow }.first { $0.isVisible })
        defer { window.close() }
        XCTAssertEqual(model.screen, .processes)
        XCTAssertTrue(model.scanning)
        XCTAssertTrue(menu === bar.menu)
        let owner = try XCTUnwrap(menu.delegate as? NativeStatusMenu)
        owner.menuWillOpen(menu)
        defer { owner.menuDidClose(menu) }
        var widths = Set<CGFloat>()
        for rate: Double in [100, 10_200, 999_000, 120_000_000] {
            let network = NetworkSnapshot(
                downloadBytesPerSecond: rate, uploadBytesPerSecond: rate / 2, activeInterfaceNames: ["en0"])
            let snapshot = SystemSnapshot(
                memory: .empty, network: network, cpuUsage: 30, coreTemperatureC: 54, fan: .unknown,
                thermalState: .nominal, updatedAt: Date())
            model.ingest(snapshot)
            widths.insert(bar.length)
            XCTAssertEqual(bar.button?.toolTip, snapshot.toolTipText)
            XCTAssertEqual(bar.button?.image?.size.height, 22)
            XCTAssertNotNil(menu.item(withTitle: "网络流量 \(network.displayText)"))
            XCTAssertNotNil(menu.item(withTitle: "CPU 占用 30%"))
            XCTAssertTrue(menu === bar.menu)
        }
        XCTAssertEqual(widths.count, 1)
    }

    @MainActor
    func testQuickLinkSlotsAndMonitoringCommands() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DDQ_LIVE"] == "1", "Aqua menu test")
        _ = NSApplication.shared
        let suite = "DDQ.links.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = MonitorModel(defaults: defaults)
        let a = QuickLink(title: "A", urlString: "https://example.com/a")
        let b = QuickLink(title: "B", urlString: "https://example.com/b")
        model.quickLinks.links = [a, nil, b]
        let owner = NativeStatusMenu(model: model, login: LaunchAtLoginController())
        let menu = owner.menu
        XCTAssertEqual(menu.items.prefix(4).map(\.title), ["打开访达下载文件夹", "↗ A", "+ 添加快捷入口 2…", "↗ B"])
        let more = try XCTUnwrap(menu.item(withTitle: "更多快捷入口"))
        XCTAssertTrue(more.isHidden)
        model.quickLinks.links = [a, b, b, a]
        model.quickLinks.move(2, by: -2)
        owner.menuNeedsUpdate(menu)
        XCTAssertEqual(menu.item(at: 1)?.title, "↗ B")
        XCTAssertFalse(more.isHidden)
        let overflow = try XCTUnwrap(more.submenu)
        var received: [Int] = []
        var opened: [Screen] = []
        var marks = 0
        model.action = { command in
            switch command {
            case .openLink(let i): received.append(i)
            case .open(let screen): opened.append(screen)
            case .bookmark: marks += 1
            default: break
            }
        }
        menu.performActionForItem(at: 1)
        overflow.performActionForItem(at: 0)
        XCTAssertEqual(received, [0, 3])
        let monitor = try XCTUnwrap(menu.item(withTitle: "系统监控")?.submenu)
        for name in ["监控窗口", "资源排行", "卡顿回看", "桌面组件", "刚才卡了"] {
            let command = try XCTUnwrap(monitor.item(withTitle: name))
            monitor.performActionForItem(at: monitor.index(of: command))
        }
        XCTAssertEqual(opened, [.metric(.temperature), .processes, .history, .widgets])
        XCTAssertEqual(marks, 1)
    }
}
