import SwiftUI
import MacHealthGuardianCore

/// Both layouts use the same sampling window and the same time cursor.
struct OverviewWindow: View {
    nonisolated static func minimum(grid: Bool) -> NSSize {
        grid ? NSSize(width: 666, height: 510) : NSSize(width: 334, height: 560)
    }
    nonisolated static func size(grid: Bool) -> NSSize {
        grid ? NSSize(width: 790, height: 610) : NSSize(width: 370, height: 807)
    }
    @ObservedObject var model: MonitorModel
    private let faces: [LoadLevel: NSImage]
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var seconds: Int { model.rangeSeconds }
    @State private var inspected: Date?
    @Environment(\.colorScheme) private var scheme
    let grid: Bool
    private let popover: StatusOverviewLayout?
    private static let bundledFaces = loadFaces(at: Bundle.main.resourceURL)
    init(
        model: MonitorModel, grid: Bool, popover: StatusOverviewLayout? = nil,
        resources: URL? = Bundle.main.resourceURL
    ) {
        self.model = model
        self.grid = grid
        self.popover = popover
        faces = resources == Bundle.main.resourceURL ? Self.bundledFaces : Self.loadFaces(at: resources)
    }

    private static func loadFaces(at resources: URL?) -> [LoadLevel: NSImage] {
        var icons = [LoadLevel: NSImage]()
        for state in LoadLevel.allCases {
            if let url = resources?.appendingPathComponent(state.glyph + ".svg") {
                icons[state] = NSImage(contentsOf: url)
            }
        }
        return icons
    }

    var body: some View {
        let trace = model.trace(seconds: seconds)
        let match = inspected.flatMap { when in trace.first { $0.time == when } }
        let point = match ?? model.point
        let hardware = model.snapshot.hardware
        let cooling: Meter =
            model.snapshot.fan.isFanless ? (hardware.battery == nil ? .swap : .battery) : .fan
        let rows: [Meter] = [.temperature, .cpu, .power, .memory, .gpu, cooling, .download, .read, .pressure]
        let keys = (!grid && hardware.battery != nil && cooling != .battery) ? rows + [.battery] : rows
        GeometryReader { area in
            VStack(spacing: grid ? 12 : 8) {
                header
                if !grid {
                    HStack(spacing: 8) {
                        interval
                        Spacer(minLength: 0)
                        timestamp(point, historical: match != nil)
                    }.padding(.horizontal, 2)
                }
                OverviewCells(columns: grid ? 3 : 1) {
                    ForEach(keys) { key in
                        rowView(key, point, trace, match?.time)
                            .overlay(alignment: .bottom) {
                                if !grid, key != keys.last {
                                    Divider().opacity(0.52).padding(.horizontal, 11)
                                }
                            }
                    }
                }.padding(grid ? 0 : 3).background {
                    if !grid { Color.clear.surface(radius: 19) }
                }
                if grid {
                    HStack(spacing: 12) {
                        if cooling != .battery, let n = point[.battery] {
                            Label(n.percentText, systemImage: Meter.battery.symbol)
                        }
                        Text(
                            "交换空间 "
                                + (hardware.swapValid
                                    ? model.snapshot.memory.pressure.swapUsedGB.gbText : "—"))
                        if let latency = point[.latency] { Text("连接 " + Meter.latency.display(latency)) }
                        Spacer()
                        timestamp(point, historical: match != nil)
                    }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 3)
                }
            }
            .padding(.horizontal, grid ? 16 : 11)
            .padding(.vertical, grid ? 14 : 10)
            .frame(width: area.size.width, height: area.size.height)
        }
        .onValueChange(of: seconds) { _ in inspected = nil }
        .onDisappear { inspected = nil }
    }

    private var interval: some View {
        Segments(entries: MonitorModel.periods, selected: $model.rangeSeconds) { "\($0/60) 分钟" }.frame(
            width: grid ? 190 : 182)
    }
    private func timestamp(_ p: SamplePoint, historical: Bool) -> some View {
        Text((historical ? "回看  " : "实时  ") + p.time.timeText)
            .monospacedDigit().font(.caption).lineLimit(1)
            .foregroundStyle(historical ? Color.accentColor : Color.secondary)
    }
    private var header: some View {
        let compact = popover != nil && !grid
        return HStack(spacing: compact ? 6 : 8) {
            let level = model.level
            let tint: Color = level == .normal ? Meter.cpu.overviewTint(scheme) : level.color
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous).fill(tint.opacity(0.11))
                    if let face = faces[level] {
                        Image(nsImage: face).renderingMode(.template).resizable().scaledToFit()
                            .frame(width: 30, height: 26).foregroundStyle(tint)
                    } else {
                        Image(systemName: "waveform.path.ecg").font(.title2).foregroundStyle(tint)
                    }
                }.frame(width: compact ? 36 : 41, height: compact ? 36 : 41).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(level == .normal ? "系统平稳" : level.title)
                            .font(.system(size: 16, weight: .semibold, design: .rounded)).lineLimit(1)
                            .minimumScaleFactor(0.84)
                        Circle().fill(tint).frame(width: 6, height: 6)
                    }
                    Text(Machine.chip + " · " + Machine.physicalMemory.gbText)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 1)
            }.frame(maxHeight: .infinity)
                .overlay {
                    if popover == nil { OverviewWindowGrip().help("按住标题拖动窗口") }
                }
            if grid { interval }
            Button {
                model.action?(popover == nil ? .overviewLayout : .menuOverviewLayout)
            } label: {
                Image(systemName: grid ? "list.bullet" : "square.grid.2x2").id(grid).transition(
                    reduce ? .identity : .opacity.combined(with: .scale(scale: 0.82))
                ).frame(width: 13, height: 16)
            }.touch(glass: true, radius: 15).help(grid ? "切换为纵向列表" : "切换为九宫格")
                .accessibilityLabel(grid ? "切换为纵向列表" : "切换为九宫格")
                .disabled(popover?.allowsGrid == false)
            if popover != nil {
                Button {
                    model.action?(.detachMenuOverview)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "macwindow")
                        Text("独立窗口")
                    }
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .fixedSize()
                }.touch(glass: true, radius: 15)
                    .accessibilityLabel("独立窗口")
                    .help("收起弹窗，在可移动、可置顶的独立窗口中打开总览")
            } else {
                let pinned = model.preferences.overviewPinned == true
                Button {
                    model.action?(.overviewPin)
                } label: {
                    Image(systemName: pinned ? "pin.fill" : "pin").frame(width: 13, height: 16)
                        .foregroundStyle(pinned ? Color.accentColor : Color.primary)
                }.touch(glass: true, radius: 15).help(pinned ? "取消置顶" : "置顶总览")
                    .accessibilityLabel(pinned ? "取消置顶" : "置顶总览")
            }
            Button {
                model.action?(.open(model.chartOverride.map(Screen.metric) ?? model.screen))
            } label: {
                HStack(spacing: 4) {
                    Text(grid ? "详细监控" : "详情")
                    if !compact { Image(systemName: "arrow.up.right").font(.caption) }
                }
            }.touch(glass: true, radius: 15).keyboardShortcut("2", modifiers: .command)
                .help("返回详细监控")
        }.padding(.horizontal, 3).frame(height: 48)
    }

    private func rowView(_ key: Meter, _ point: SamplePoint, _ trace: [SamplePoint], _ marker: Date?)
        -> some View
    {
        let secondary = key.pairedMeter
        return OverviewMetric(
            key: key, secondary: secondary, point: point, history: trace, marker: marker, grid: grid,
            detail: subtitle(key, point, marker: marker),
            inspect: { id in if inspected != id { inspected = id } },
            open: { model.action?(.open(.metric(key))) }
        )
    }
    private func subtitle(_ key: Meter, _ p: SamplePoint, marker: Date?) -> String {
        let h = model.snapshot.hardware
        switch key {
        case .temperature:
            return p.thermalWarning ? "系统热警告" : marker == nil ? model.snapshot.thermalStateText : "芯片温度"
        case .cpu:
            if marker == nil, let cpu = h.cpu {
                return "用户 \(cpu.user.percentText)  ·  系统 \(cpu.system.percentText)"
            }
            return "\(Machine.processors) 个逻辑核心"
        case .memory:
            return p[key].map {
                String(format: "%.1f / %.0f GB", $0 * Machine.physicalMemory / 100, Machine.physicalMemory)
            } ?? "—"
        case .gpu:
            return "GPU 温度  " + Meter.gpuTemperature.display(p[.gpuTemperature])
        case .power:
            return "CPU " + Meter.cpuPower.display(p[.cpuPower]) + "  ·  GPU "
                + Meter.gpuPower.display(p[.gpuPower])
        case .pressure:
            return "换出  " + Meter.swap.display(p[.swap])
        case .fan:
            return p[.fan] == nil
                ? "未读取"
                : "风扇 " + String(model.snapshot.fan.speedsRPM.count) + " 个 · "
                    + (model.snapshot.fan.source ?? "最高转速")
        case .battery:
            guard let battery = h.battery, marker == nil else { return "电池电量" }
            return battery.plugged ? (battery.charging ? "充电中" : "外接电源") : "电池供电"
        case .download:
            if let ms = p[.latency] { return "连接耗时  " + Meter.latency.display(ms) }
            if marker == nil, let day = model.archive.today, day.networkSeconds > 0 {
                return "今日接收  " + formatBytes(day.downloaded)
            }
            return "下载 / 上传"
        case .read:
            if marker == nil, let volume = h.volumes.first(where: { $0.id == "/" }) {
                return "启动盘可用  " + formatBytes(Double(volume.free))
            }
            return "读取 / 写入"
        default: return ""
        }
    }
}

/// Metrics always occupy equal cells. Fixed proposals avoid asking all nine charts
/// for several intrinsic widths and heights on each sample or window resize.
struct OverviewCells: Layout {
    let columns: Int
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = max(1, (subviews.count + columns - 1) / columns)
        let gap: CGFloat = columns == 1 ? 0 : 10
        let w = max(0, (bounds.width - gap * CGFloat(columns - 1)) / CGFloat(columns))
        let h = max(0, (bounds.height - gap * CGFloat(rows - 1)) / CGFloat(rows))
        let size = ProposedViewSize(width: w, height: h)
        for (index, child) in subviews.enumerated() {
            let x = bounds.minX + CGFloat(index % columns) * (w + gap)
            let y = bounds.minY + CGFloat(index / columns) * (h + gap)
            child.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: size)
        }
    }
}

/// Limit the draggable title area to the standalone window. The segmented
/// control and the buttons to its right keep their own click targets.
private struct OverviewWindowGrip: NSViewRepresentable {
    func makeNSView(context: Context) -> Grip { Grip(frame: .zero) }
    func updateNSView(_ view: Grip, context: Context) {}

    final class Grip: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
}
