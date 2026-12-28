import AppKit
import SwiftUI
import MacHealthGuardianCore

enum BarStyle: String, Codable, CaseIterable {
    case icon = "图标与数值", text = "纯文字", bar = "迷你柱", classic = "经典"
}
enum BarPreset: String, CaseIterable {
    case compact = "极简", daily = "日常", dev = "开发", net = "网络", ai = "AI 推理"
    var meters: [Meter] {
        switch self {
        case .compact: [.temperature]
        case .daily: [.temperature, .cpu, .memory]
        case .dev: [.cpu, .memory, .read, .write, .temperature]
        case .net: [.download, .upload, .latency]
        case .ai: [.gpu, .memory, .temperature, .power]
        }
    }
}

enum MenuClick: String, Codable, CaseIterable {
    case panel, overview
    var title: String { self == .panel ? "弹出面板" : "简约总览" }
    var alternate: MenuClick { self == .panel ? .overview : .panel }
}

struct MonitorSettings: Codable, Equatable {
    // Existing installations and profiles without an explicit opt-in keep the native menu.
    private var customBar: Bool?
    var usesCustomBar: Bool {
        get { customBar == true }
        set { customBar = newValue ? true : nil }
    }
    var meters = BarPreset.daily.meters
    var style = BarStyle.icon
    var font = 13.0
    var panel = 13.0
    var customPanel: PanelLayout?
    private var primaryClick: MenuClick?
    var menuClick: MenuClick {
        get { primaryClick ?? .panel }
        set { primaryClick = newValue == .panel ? nil : newValue }
    }
    var mascot = true
    var legacyColumns: [Meter]?
    var classicColumns: [Meter] {
        let keys: [Meter] = [.pressure, .memory, .cpu]
        let enabled = keys.filter { legacyColumns?.contains($0) ?? true }
        return enabled.isEmpty ? keys : enabled
    }
    mutating func toggleClassic(_ key: Meter) {
        var selection = classicColumns
        if selection.contains(key) {
            guard selection.count > 1 else { return }
            selection.removeAll { $0 == key }
        } else {
            selection.append(key)
        }
        legacyColumns = selection
    }
    var appearance = 0
    var finish: WindowFinish?
    var windowFinish: WindowFinish { finish ?? .frost }
    var clarity: Double?
    var windowClarity: Double { min(1, max(0, clarity ?? 0.74)) }
    var backgroundSeconds: Int?
    var backgroundInterval: Int { backgroundSeconds ?? 1 }
    var overviewGrid: Bool?
    var overviewPinned: Bool?
    var restorePin: Bool?
    var pinnedNetwork: Bool?
    var pinnedSystem: Bool?
    var restoreNetwork: Bool?
    var restoreOverview: Bool?
    var history = true
    var days = 30
    var quota = 32
    var events = true
    var names = true
    var notices = false
    var cooldown = 15
    var diskWarning = 10
    var archive: HistoryOptions {
        HistoryOptions(enabled: history, days: days, limitMB: quota, events: events, names: names)
    }
    var scheme: ColorScheme? { appearance == 1 ? .light : appearance == 2 ? .dark : nil }
    static let key = "ddq.monitor.profile.v1"
    static func load(_ defaults: UserDefaults = .standard) -> Self {
        if let data = defaults.data(forKey: key),
            var stored = try? JSONDecoder().decode(Self.self, from: data)
        {
            stored.font = min(15, max(10, stored.font))
            stored.quota = stored.archive.limitMB
            stored.days = stored.archive.days
            stored.panel = min(16, max(12, stored.panel))
            if stored.meters.isEmpty { stored.meters = BarPreset.daily.meters }
            return stored
        }
        var initial = Self()
        if defaults.stringArray(forKey: "menuBarDisplayMetrics") != nil {
            let old = MenuBarDisplaySettings(defaults: defaults).metrics
            initial.meters =
                old.map { item in
                    switch item {
                    case .cpuUsage: Meter.cpu
                    case .memoryPressure: Meter.pressure
                    case .memoryUsage: Meter.memory
                    }
                } + [.temperature, .download, .upload]
        }
        initial.legacyColumns = initial.meters.filter { [Meter.pressure, .cpu, .memory].contains($0) }
        if defaults.stringArray(forKey: "menuBarDisplayMetrics") == nil { initial.legacyColumns = nil }
        return initial
    }
    mutating func toggle(_ key: Meter) {
        if meters.contains(key) {
            if meters.count > 1 { meters.removeAll { $0 == key } }
        } else {
            meters.append(key)
        }
    }
}

enum Screen: Hashable {
    case metric(Meter), device, processes, history, today, storage, appearance, widgets
    var title: String {
        switch self {
        case .device: "本机信息"
        case .metric(let key): key.title
        case .processes: "资源排行"
        case .history: "卡顿回看"
        case .today: "运行报告"
        case .storage: "数据管理"
        case .appearance: "显示设置"
        case .widgets: "桌面组件"
        }
    }
}

enum MonitorCommand {
    case menuPanel, detachMenuOverview, bookmark, downloads
    case showTile(Bool), pinTile(Bool), open(Screen), menuOverview, menuOverviewLayout, overview,
        overviewLayout, overviewPin,
        pin, widget(
            Bool), closePin, quit, update,
        login, diagnose, editLinks, openLink(Int),
        refresh
}
extension Meter {
    var symbol: String {
        switch self {
        case .temperature, .gpuTemperature: "thermometer.medium"
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .pressure: "gauge.medium"
        case .gpu: "square.stack.3d.up"
        case .fan: "fanblades"
        case .download: "arrow.down"
        case .upload: "arrow.up"
        case .read: "internaldrive"
        case .write: "externaldrive"
        case .power, .cpuPower, .gpuPower: "bolt.fill"
        case .battery: "battery.75"
        case .swap: "arrow.triangle.2.circlepath"
        case .latency: "waveform.path.ecg"
        }
    }
    var tint: Color {
        switch self {
        case .temperature, .gpuTemperature: Color(red: 0.95, green: 0.48, blue: 0.12)
        case .cpu, .pressure: Color(red: 0, green: 0.62, blue: 0.53)
        case .memory, .read: .blue
        case .fan, .battery: .cyan
        case .download, .gpu: .purple
        case .upload, .write: .pink
        case .power, .cpuPower, .gpuPower: .orange
        case .swap, .latency: .indigo
        }
    }
    var abbreviation: String {
        switch self {
        case .temperature: "温"
        case .gpuTemperature: "GPU温"
        case .cpu: "CPU"
        case .memory: "内存"
        case .pressure: "压力"
        case .gpu: "GPU"
        case .fan: "风扇"
        case .download: "↓"
        case .upload: "↑"
        case .read: "读"
        case .write: "写"
        case .swap: "换出"
        case .power: "功耗"
        case .cpuPower: "CPU功"
        case .gpuPower: "GPU功"
        case .battery: "电量"
        case .latency: "延迟"
        }
    }
}
extension LoadLevel {
    var color: Color {
        switch self {
        case .normal: .green
        case .busy: .blue
        case .heavy: .orange
        case .hot: .red
        case .offline: .secondary
        }
    }
}
