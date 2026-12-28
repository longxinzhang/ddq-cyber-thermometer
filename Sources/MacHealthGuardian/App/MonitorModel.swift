import AppKit
import Foundation
import SwiftUI
import UserNotifications
import MacHealthGuardianCore

@MainActor
final class MonitorModel: ObservableObject {
    private static let periodKey = "DDQ.graphPeriod"
    static let periods = [60, 300, 900]
    @Published var rangeSeconds: Int {
        didSet {
            if Self.periods.contains(rangeSeconds) { defaults.set(rangeSeconds, forKey: Self.periodKey) }
        }
    }
    private(set) var snapshot = SystemSnapshot.placeholder
    private(set) var screenAwake = true
    func setScreenAwake(_ awake: Bool) {
        guard awake != screenAwake else { return }
        screenAwake = awake
        updateProcessDemand()
        if awake {
            objectWillChange.send()
            render?()
        }
    }
    private(set) var archive = ArchiveInfo()
    @Published var screen = Screen.metric(.temperature) {
        didSet {
            guard oldValue != screen else { return }
            if chartOverride != nil { chartOverride = nil }
            if selectedSensor != nil { inspectSensor(nil) }
            updateProcessDemand()
        }
    }
    @Published var chartOverride: Meter?
    @Published private(set) var selectedSensor: String?

    func inspectSensor(_ name: String?) {
        guard name != selectedSensor else { return }
        if let name {
            guard screen == .metric(.temperature),
                snapshot.hardware.chipTemperature.sensors.contains(where: { $0.name == name })
            else { return }
        }
        sensorTrace = nil
        selectedSensor = name
    }

    // The sidebar and process sampler use the parent page. The chart keeps
    // the exact metric requested, even when its page is already visible.
    func selectScreen(_ destination: Screen) {
        if selectedSensor != nil { inspectSensor(nil) }
        guard case .metric(let key) = destination else {
            if screen != destination { screen = destination }
            return
        }
        let page = Screen.metric(key.detailGroup)
        if screen != page { screen = page }
        let target = key == key.detailGroup ? nil : key
        if chartOverride != target { chartOverride = target }
    }
    @Published var ranks: [Resource: [Contributor]] = [:]
    @Published var processUnavailable = false
    @Published var loginEnabled = false
    @Published var notice = ""
    @Published var samples: [ProbeResult] = []
    @Published var probing = false
    private var pendingPreferences: Task<Void, Never>?
    @Published var preferences: MonitorSettings {
        didSet {
            pendingPreferences?.cancel()
            if preferences.clarity != oldValue.clarity || preferences.font != oldValue.font {
                pendingPreferences = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(180))
                    guard !Task.isCancelled else { return }
                    self?.savePreferences()
                }
            } else {
                savePreferences()
            }
            if oldValue.archive != preferences.archive {
                let options = preferences.archive
                if !options.names || !options.events || !options.enabled { cancelCapture() }
                change { $0.configure(options, at: Date()) }
            }
            if !oldValue.notices && preferences.notices { requestNotices() }
            if oldValue.usesCustomBar != preferences.usesCustomBar
                || oldValue.style != preferences.style || oldValue.meters != preferences.meters
                || oldValue.mascot != preferences.mascot || oldValue.font != preferences.font
                || oldValue.backgroundSeconds != preferences.backgroundSeconds
                || oldValue.restorePin != preferences.restorePin
                || oldValue.menuClick != preferences.menuClick
                || oldValue.legacyColumns != preferences.legacyColumns
            {
                render?()
            }
        }
    }
    var defaultPanel: PanelLayout {
        PanelLayout(fanless: snapshot.fan.isFanless, battery: snapshot.hardware.battery != nil)
    }
    var panelLayout: PanelLayout { preferences.customPanel ?? defaultPanel }

    func assignPanelMetric(_ metric: Meter, to slot: PanelSlot) {
        var layout = panelLayout
        layout.assign(metric, to: slot)
        if layout != panelLayout { preferences.customPanel = layout }
    }

    private func savePreferences() {
        if let data = try? JSONEncoder().encode(preferences) {
            defaults.set(data, forKey: MonitorSettings.key)
        }
    }
    private(set) var point = SamplePoint(time: Date(), uptime: 0, gap: true, values: [:])
    private(set) var level = LoadLevel.normal
    private var points = SampleWindow()
    private var traces: [Int: [SamplePoint]] = [:]
    private var sensorTrace: (name: String, seconds: Int, samples: [SamplePoint])?

    // Share immutable buffers across all windows for the current sample.
    func trace(seconds: Int, sensor: String? = nil) -> [SamplePoint] {
        if let sensor {
            if let last = sensorTrace, last.name == sensor, last.seconds == seconds { return last.samples }
            let samples = points.recent(seconds: seconds, sensor: sensor)
            sensorTrace = (sensor, seconds, samples)
            return samples
        }
        if let existing = traces[seconds] { return existing }
        let result = points.recent(seconds: seconds)
        if Self.periods.contains(seconds) { traces[seconds] = result }
        return result
    }

    var action: ((MonitorCommand) -> Void)?
    var render: (() -> Void)?
    var onMenuProcesses: ((ProcessCPUState) -> Void)?
    private(set) var menuProcesses: ProcessCPUState = .sampling
    let worker: HistoryWorker
    let quickLinks: QuickLinkSettings
    let defaults: UserDefaults
    let processes = ProcessCPUMonitor()
    private var visible = Set<String>()
    private(set) var scanning = false
    private var indicator = LoadIndicator()
    private let probe = ConnectionProbe()
    private var probeTimer: Task<Void, Never>?
    private var lastNotice = [String: Date]()
    private var hasSample = false
    @Published private(set) var pendingEvents = Set<UUID>()
    private var latestProcesses: EventProcesses?
    private var captureTask: Task<Void, Never>?
    private var diskLow = false
    private var latestProbe: Date?
    var latency: Double? {
        guard let t = latestProbe, Date().timeIntervalSince(t) < 15 else { return nil }
        return samples.last?.milliseconds
    }
    init(defaults: UserDefaults = .standard, root: URL? = nil) {
        self.defaults = defaults
        quickLinks = QuickLinkSettings(defaults: defaults)
        let saved = defaults.integer(forKey: Self.periodKey)
        rangeSeconds = Self.periods.contains(saved) ? saved : 60
        let profile = MonitorSettings.load(defaults)
        preferences = profile
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        worker = HistoryWorker(
            root: root ?? support.appendingPathComponent("com.dongdongqiang.cyber-thermometer"),
            options: profile.archive)
        processes.onRanks = { [weak self] table in
            if !table.isEmpty || self?.ranks.isEmpty == false { self?.ranks = table }
            if !table.isEmpty && self?.preferences.names == true {
                self?.latestProcesses = EventProcesses(sampledAt: Date(), rankings: table)
            }
        }
        processes.onUpdate = { [weak self] state in
            self?.menuProcesses = state
            self?.onMenuProcesses?(state)
            let unavailable: Bool
            if case .unavailable = state { unavailable = true } else { unavailable = false }
            if self?.processUnavailable != unavailable { self?.processUnavailable = unavailable }
        }
    }
    func start() { change { $0.prepare(at: Date()) } }
    func change(_ mutation: @escaping @Sendable (HistoryStore) -> Void) {
        worker.change(mutation) { [weak self] info in
            guard let self else { return }
            // A regular sample already refreshes the visible charts. Notify separately
            // only for storage changes and events, not each tick of the daily report.
            if info.bytes != archive.bytes || info.problem != archive.problem
                || info.events.first?.id != archive.events.first?.id || screen == .today
            {
                if screenAwake { objectWillChange.send() }
            }
            archive = info
        }
    }
    func setVisible(_ panel: String, _ on: Bool) {
        if on { visible.insert(panel) } else { visible.remove(panel) }
        updateProcessDemand()
    }
    private func updateProcessDemand() {
        let usesRanks: Bool
        switch screen {
        case .processes, .today, .metric(.cpu), .metric(.temperature), .metric(.fan), .metric(.read),
            .metric(.memory):
            usesRanks = true
        default: usesRanks = false
        }
        let needed = screenAwake && (visible.contains("menu") || visible.contains("pop")
            || (usesRanks && visible.contains("window")))
        guard needed != scanning else { return }
        scanning = needed
        if needed {
            processes.start()
        } else {
            processes.stop()
            menuProcesses = .sampling
            if !ranks.isEmpty { ranks = [:] }
        }
    }
    func ingest(_ s: SystemSnapshot) {
        let p = SamplePoint(s, latency: latency)
        let previous = level
        let state = indicator.update(p)
        if screenAwake { objectWillChange.send() }
        traces.removeAll(keepingCapacity: true)
        point = p
        sensorTrace = nil
        points.add(p, sensors: s.hardware.chipTemperature.sensors)
        level = state
        snapshot = s
        let low =
            s.hardware.volumes.first(where: { $0.id == "/" }).map {
                $0.free < Int64(preferences.diskWarning) * 1_000_000_000
            } ?? false
        var events = [MonitorEvent]()
        if state != previous
            && (state == .hot || state == .heavy
                || (hasSample && (previous == .hot || previous == .heavy) && state != .offline))
        {
            let reason = state == .hot ? s.thermalStateText : state == .heavy ? "持续高负载" : "负载已回落"
            events.append(MonitorEvent(p, reason: reason, process: ranks[.cpu]?.first?.name))
            notify(reason, key: state.rawValue)
        }
        if low && !diskLow {
            let reason = "启动盘可用空间不足 \(preferences.diskWarning) GB"
            events.append(MonitorEvent(p, reason: reason))
            notify(reason, key: "disk")
        }
        diskLow = low
        hasSample = true
        let captured = events.map(enrich)
        change { db in
            db.record(p, level: state)
            for item in captured { db.append(item) }
        }
        captureIfNeeded(captured)
        if screenAwake { render?() }
    }
    func bookmark() {
        guard hasSample else { return }
        let event = enrich(MonitorEvent(point, reason: "刚才卡了"))
        change { $0.append(event) }
        captureIfNeeded([event])
        action?(.open(.history))
    }
    private func enrich(_ event: MonitorEvent) -> MonitorEvent {
        var updated = event
        if preferences.names, let detail = latestProcesses,
            abs(detail.sampledAt.timeIntervalSince(event.time)) < 3
        {
            updated.processes = detail
            updated.process = detail.cpu.first?.name
        }
        return updated
    }
    private func captureIfNeeded(_ items: [MonitorEvent]) {
        guard preferences.events, preferences.names, !items.isEmpty else { return }
        for item in items where item.processes == nil { pendingEvents.insert(item.id) }
        guard captureTask == nil, !pendingEvents.isEmpty else { return }
        // A burst of marks shares one pair of scans instead of spawning a scan per event.
        captureTask = Task { [weak self] in
            let task = Task.detached(priority: .utility) { try await EventProcesses.capture() }
            let data = await withTaskCancellationHandler {
                try? await task.value
            } onCancel: {
                task.cancel()
            }
            guard !Task.isCancelled, let self else { return }
            let pending = self.pendingEvents
            self.captureTask = nil
            guard let data, self.preferences.names, self.preferences.events else {
                self.pendingEvents = []
                return
            }
            self.latestProcesses = data
            self.worker.change({ db in
                for id in pending { db.attach(data, to: id) }
            }) { [weak self] info in
                guard let self else { return }
                self.archive = info
                self.pendingEvents.subtract(pending)
            }
        }
    }
    private func cancelCapture() {
        captureTask?.cancel()
        captureTask = nil
        pendingEvents = []
        latestProcesses = nil
    }
    func clear() {
        cancelCapture()
        inspectSensor(nil)
        points = SampleWindow()
        traces.removeAll()
        sensorTrace = nil
        samples = []
        archive = ArchiveInfo()
        worker.invalidateExport()
        change { $0.clear() }
    }
    func stop() {
        pendingPreferences?.cancel()
        if pendingPreferences != nil { savePreferences() }
        cancelCapture()
        processes.stop()
        stopProbe()
        worker.invalidateExport()
        worker.flush()
    }
    func startProbe(_ target: String) {
        stopProbe()
        samples = []
        let host = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return }
        probing = true
        probeTimer = Task { [weak self] in
            while !Task.isCancelled {
                self?.probe.check(host: host) { [weak self] result in
                    guard let self else { return }
                    self.latestProbe = Date()
                    self.samples = Array((self.samples + [result]).suffix(60))
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
    func stopProbe() {
        if probing { probing = false }
        probeTimer?.cancel()
        probeTimer = nil
        probe.stop()
        latestProbe = nil
    }
    func requestNotices() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        Task {
            let allowed =
                (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert]))
                ?? false
            if !allowed {
                preferences.notices = false
                notice = "通知未获授权，可在系统设置中开启"
            }
        }
    }
    func notify(_ text: String, key: String) {
        guard preferences.notices, Bundle.main.bundleIdentifier != nil,
            Date().timeIntervalSince(lastNotice[key] ?? .distantPast) > Double(preferences.cooldown) * 60
        else { return }
        lastNotice[key] = Date()
        let content = UNMutableNotificationContent()
        content.title = "赛博体温计"
        content.body = text
        let request = UNNotificationRequest(identifier: "ddq." + key, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
}
