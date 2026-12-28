import AppKit
import MacHealthGuardianCore

@MainActor
final class NativeStatusMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    let updateItem = NSMenuItem(title: "检查更新…", action: nil, keyEquivalent: "")
    private let model: MonitorModel
    private let login: LaunchAtLoginController
    private let display: MenuBarDisplaySettings
    private let renderer = CompactStatusRenderer()
    private let calendar = MonthCalendarMenuView()
    private let processes = CPUProcessesMenuView()
    private let pressure = NSMenuItem()
    private let memory = NSMenuItem()
    private let network = NSMenuItem()
    private let cpu = NSMenuItem()
    private let temperature = NSMenuItem()
    private let fan = NSMenuItem()
    private let updated = NSMenuItem()
    private let launchItem = NSMenuItem(title: "开机启动", action: nil, keyEquivalent: "")
    private var linkItems: [NSMenuItem] = []
    private let moreLinks = NSMenuItem(title: "更多快捷入口", action: nil, keyEquivalent: "")
    private var toggles: [MenuBarDisplayMetric: NSMenuItem] = [:]
    private(set) var isOpen = false

    init(model: MonitorModel, login: LaunchAtLoginController) {
        self.model = model
        self.login = login
        display = MenuBarDisplaySettings(defaults: model.defaults)
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        menu.addItem(DownloadsFolderMenuItem())
        for index in 0..<QuickLinkSettings.slotCount {
            let item = command("", .openLink(index))
            linkItems.append(item)
            menu.addItem(item)
        }
        moreLinks.submenu = NSMenu()
        menu.addItem(moreLinks)
        menu.addItem(command("管理快捷入口…", .editLinks))
        updateLinks()
        menu.addItem(.separator())

        for item in [pressure, memory, network, cpu, temperature, fan, updated] {
            item.isEnabled = false
            menu.addItem(item)
            if item === pressure { addView(calendar) }
            if item === cpu { addView(processes) }
        }
        menu.addItem(.separator())
        menu.addItem(monitoringItem())
        let header = NSMenuItem(title: "菜单栏显示", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for metric in MenuBarDisplayMetric.allCases {
            let item = NSMenuItem(title: metric.title, action: #selector(toggleMetric), keyEquivalent: "")
            item.target = self
            item.representedObject = metric.rawValue
            toggles[metric] = item
            menu.addItem(item)
        }
        menu.addItem(.separator())
        bind(launchItem, to: .login)
        menu.addItem(launchItem)
        bind(updateItem, to: .update)
        menu.addItem(updateItem)
        menu.addItem(command("刷新", .refresh, key: "r"))
        menu.addItem(command("复制诊断信息", .diagnose))
        menu.addItem(.separator())
        let version = NSMenuItem(title: AppVersion.menuTitle, action: nil, keyEquivalent: "")
        version.isEnabled = false
        menu.addItem(version)
        menu.addItem(command("退出", .quit, key: "q"))
    }

    func render(on status: NSStatusItem) {
        guard let button = status.button else { return }
        if status.menu !== menu {
            button.title = ""
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleNone
            status.menu = menu
        }
        let snapshot = model.snapshot
        let image = renderer.image(
            for: snapshot, displayMetrics: display.metrics, appearance: button.effectiveAppearance)
        status.length = image.size.width
        button.image = image
        button.toolTip = snapshot.toolTipText
        button.setAccessibilityLabel(snapshot.toolTipText)
        if isOpen { updateReadings() }
    }

    func menuWillOpen(_ menu: NSMenu) {
        isOpen = true
        calendar.resetToCurrentMonth()
        launchItem.state = login.isEnabled ? .on : .off
        launchItem.isEnabled = login.canToggle
        updateToggles()
        updateReadings()
        model.onMenuProcesses = { [weak self] in self?.processes.render($0) }
        model.setVisible("menu", true)
        processes.render(model.menuProcesses)
    }

    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
        model.onMenuProcesses = nil
        model.setVisible("menu", false)
    }

    private func updateReadings() {
        let s = model.snapshot
        pressure.title = "内存压力 \(s.memory.pressure.level.displayText)  \(s.memory.pressure.scoreText)"
        memory.title = "内存占用 \(s.memory.usedPercent.percentText)  \(s.memory.usedGB.gbText) / \(s.memory.totalGB.gbText)"
        network.title = "网络流量 \(s.network.displayText)"
        cpu.title = "CPU 占用 \(s.cpuUsage.percentText)"
        temperature.title = "核心温度 \(s.temperatureText)  \(s.thermalStateText)"
        fan.title = "风扇转速 \(s.fan.displayText)"
        updated.title = "更新 \(s.updatedAt.timeText)"
    }

    private func addView(_ view: NSView) {
        let item = NSMenuItem()
        item.view = view
        menu.addItem(item)
    }

    private func monitoringItem() -> NSMenuItem {
        let entry = NSMenuItem(title: "系统监控", action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: entry.title)
        submenu.addItem(command("监控窗口", .open(.metric(.temperature))))
        submenu.addItem(command("监控面板", .menuPanel))
        submenu.addItem(command("简约总览", .menuOverview))
        submenu.addItem(command("置顶实时小窗", .pin))
        submenu.addItem(.separator())
        submenu.addItem(command("资源排行", .open(.processes)))
        submenu.addItem(command("刚才卡了", .bookmark))
        submenu.addItem(command("卡顿回看", .open(.history)))
        submenu.addItem(command("运行报告", .open(.today)))
        submenu.addItem(.separator())
        submenu.addItem(command("桌面组件", .open(.widgets)))
        submenu.addItem(command("数据管理", .open(.storage)))
        submenu.addItem(command("显示设置", .open(.appearance)))
        entry.submenu = submenu
        return entry
    }

    private func command(_ title: String, _ command: MonitorCommand, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: key)
        bind(item, to: command)
        return item
    }

    private func bind(_ item: NSMenuItem, to command: MonitorCommand) {
        item.target = self
        item.action = #selector(runCommand)
        item.representedObject = command
    }

    @objc private func runCommand(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? MonitorCommand else { return }
        model.action?(command)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        updateLinks()
    }

    private func updateLinks() {
        let links = model.quickLinks.links
        for (index, item) in linkItems.enumerated() {
            item.title = links[index].map { "↗ \($0.title)" } ?? "+ 添加快捷入口 \(index + 1)…"
            item.toolTip = links[index]?.urlString ?? "设置快捷入口名称和链接地址"
        }
        guard let overflow = moreLinks.submenu else { return }
        overflow.removeAllItems()
        for index in links.indices.dropFirst(linkItems.count) {
            guard let link = links[index] else { continue }
            let item = command("↗ \(link.title)", .openLink(index))
            item.toolTip = link.urlString
            overflow.addItem(item)
        }
        moreLinks.isHidden = overflow.items.isEmpty
    }

    @objc private func toggleMetric(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String,
              let metric = MenuBarDisplayMetric(rawValue: key) else { return }
        display.toggle(metric)
        updateToggles()
        model.render?()
    }

    private func updateToggles() {
        for (metric, item) in toggles {
            item.state = display.isEnabled(metric) ? .on : .off
            item.isEnabled = display.canDisable(metric)
        }
    }
}
