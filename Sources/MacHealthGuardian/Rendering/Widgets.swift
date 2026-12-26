import SwiftUI
import WidgetKit
import MacHealthGuardianCore

@MainActor
struct WidgetBridge {
    private var last = Date.distantPast
    private var directory: URL? = {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DDQWidgetGroup") as? String else {
            return nil
        }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }()
    mutating func publish(_ s: SystemSnapshot) {
        guard !s.hardware.gap, let directory, abs(s.updatedAt.timeIntervalSince(last)) >= 300 else { return }
        last = s.updatedAt
        var item = ["time": s.updatedAt.timeIntervalSince1970]
        item["temperature"] = s.coreTemperatureC
        if s.hardware.hasCPUReading { item["cpu"] = s.cpuUsage }
        if s.hardware.memoryValid { item["memory"] = s.memory.usedPercent }
        if s.hardware.networkValid {
            item["down"] = s.network.downloadBytesPerSecond
            item["up"] = s.network.uploadBytesPerSecond
        }
        do {
            let payload = try JSONEncoder().encode(item)
            try payload.write(to: directory.appendingPathComponent("status.json"), options: .atomic)
            WidgetCenter.shared.reloadTimelines(ofKind: "DDQMetrics")
        } catch { last = s.updatedAt.addingTimeInterval(-240) }
    }
}

struct FloatingMonitor: View {
    @ObservedObject var model: MonitorModel
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                HStack(spacing: 7) {
                    Image(systemName: "line.3.horizontal").font(.caption).foregroundStyle(.secondary)
                    Circle().fill(model.level.color).frame(width: 7, height: 7)
                    Text("实时").font(.caption)
                    Text(model.snapshot.updatedAt.timeText).font(.caption.monospacedDigit()).foregroundStyle(
                        .secondary)
                    Spacer()
                }.frame(height: 25).overlay { PanelGrabArea().help("拖动移动小窗") }
                Button {
                    model.action?(.overview)
                } label: {
                    Image(systemName: "rectangle.split.2x2").frame(width: 25, height: 25)
                }.help("简约总览")
                Button {
                    model.action?(.open(.metric(.temperature)))
                } label: {
                    Image(systemName: "arrow.up.right").frame(width: 25, height: 25)
                }.help("监控窗口")
                Button {
                    model.action?(.closePin)
                } label: {
                    Image(systemName: "xmark").frame(width: 25, height: 25)
                }.help("关闭")
            }.padding(.horizontal, 7).touch(radius: 8)
            HStack(spacing: 4) {
                ForEach(BarPreset.daily.meters) { key in
                    FloatingCell(model: model, key: key)
                }
            }
        }.padding(9).frame(width: 338).controlGlass(radius: 19)
            .background(
                WindowSurface(accent: .clear, radius: 19).clipShape(RoundedRectangle(cornerRadius: 19))
            )
            .monitorTheme(model.preferences)
    }
}

private struct FloatingCell: View {
    let model: MonitorModel
    let key: Meter
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var over = false
    var body: some View {
        let color = key.overviewTint(scheme)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button {
            model.action?(.open(.metric(key)))
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(key == .temperature ? "温度" : key.abbreviation).font(.caption).foregroundStyle(
                        .secondary)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.caption2).foregroundStyle(color).opacity(
                        over ? 1 : 0)
                }
                Text(key.display(model.point[key], short: true)).font(
                    .system(size: 21, weight: .semibold, design: .rounded)
                ).monospacedDigit()
                Trend(points: model.points.recent(seconds: 60), meter: key, ink: color).frame(height: 26)
                    .padding(.horizontal, 2)
            }.padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(shape)
                .background(shape.fill(color.opacity(over ? 0.045 : 0)))
                .overlay(
                    shape.strokeBorder(color.opacity(over ? 0.38 : 0), lineWidth: 0.8).allowsHitTesting(false)
                )
        }.buttonStyle(.plain)
            .onHover { over = $0 }
            .onDisappear { over = false }
            .animation(reduce ? nil : .easeOut(duration: 0.13), value: over)
            .help("查看" + key.title)
    }
}

private struct TileActions: View {
    @ObservedObject var model: MonitorModel
    let network: Bool
    var body: some View {
        let pinned = (network ? model.preferences.pinnedNetwork : model.preferences.pinnedSystem) == true
        HStack(spacing: 3) {
            Button {
                model.action?(.pinTile(network))
            } label: {
                Image(systemName: pinned ? "pin.fill" : "pin").frame(width: 20, height: 20)
            }
            .help(pinned ? "取消置顶" : "置顶卡片").accessibilityLabel(pinned ? "取消置顶" : "置顶卡片")
            Button {
                model.action?(.widget(network))
            } label: {
                Image(systemName: "xmark.circle").frame(width: 20, height: 20)
            }
            .help("移除桌面卡片").accessibilityLabel("移除桌面卡片")
        }.foregroundStyle(.secondary).buttonStyle(.plain)
    }
}

struct DesktopTile: View {
    let model: MonitorModel
    let network: Bool
    var preview = false
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            let p = model.point
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    HStack(spacing: 5) {
                        Image(
                            systemName: preview
                                ? (network ? "network" : "desktopcomputer") : "line.3.horizontal"
                        )
                        .foregroundStyle(.secondary)
                        Text(network ? "网络" : Machine.chip).font(.headline).lineLimit(1).truncationMode(
                            .middle)
                        Spacer(minLength: 0)
                    }.frame(height: 22).overlay {
                        if !preview { PanelGrabArea().help("按住并拖动卡片") }
                    }
                    if !preview { TileActions(model: model, network: network) }
                }.frame(height: 22)
                Spacer(minLength: 4)
                Button {
                    if network { model.action?(.open(.metric(.download))) } else { model.action?(.overview) }
                } label: {
                    Group {
                        if network {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach([Meter.download, .upload]) { key in
                                    HStack(spacing: 5) {
                                        Image(systemName: key.symbol).foregroundStyle(.secondary)
                                        Text(key.display(p[key])).monospacedDigit().lineLimit(1)
                                            .minimumScaleFactor(0.72)
                                    }.font(.system(size: 18, weight: .semibold, design: .rounded))
                                }
                            }
                        } else {
                            HStack(spacing: 6) {
                                ForEach(BarPreset.daily.meters) { key in
                                    TileDial(meter: key, value: p[key])
                                }
                            }
                        }
                    }.frame(maxWidth: .infinity, minHeight: 86, maxHeight: 86)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .overlay {
                        if !preview {
                            PanelGrabArea {
                                model.action?(network ? .open(.metric(.download)) : .overview)
                            }
                        }
                    }
                    .help(network ? "查看网络详情" : "打开简约总览")
                Spacer(minLength: 4)
                Text("快照 · " + p.time.timeText).font(.caption).monospacedDigit()
                    .foregroundStyle(.secondary).frame(height: 16)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 15).padding(.vertical, 12)
            .frame(width: network ? 165 : 325, height: 168)
            .controlGlass(radius: 22)
            .background {
                if preview {
                    RoundedRectangle(cornerRadius: 22).fill(.primary.opacity(0.04))
                } else {
                    WindowSurface(accent: .clear, radius: 22).clipShape(RoundedRectangle(cornerRadius: 22))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(hovered ? 0.22 : 0.04), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: hovered)
            .monitorTheme(model.preferences)
        }
    }
}

private struct TileDial: View {
    let meter: Meter
    let value: Double?
    var body: some View {
        let fraction = meter == .temperature ? ((value ?? 35) - 35) / 65 : (value ?? 0) / 100
        let stroke = StrokeStyle(lineWidth: 5.5, lineCap: .round)
        VStack(spacing: 0) {
            ZStack {
                Circle().trim(from: 0, to: 0.72).stroke(.secondary.opacity(0.16), style: stroke)
                    .rotationEffect(.degrees(140.4))
                if fraction > 0 {
                    Circle().trim(from: 0, to: 0.72 * min(1, fraction)).stroke(
                        meter.tint.opacity(0.83), style: stroke
                    )
                    .rotationEffect(.degrees(140.4))
                }
                Text(meter.display(value, short: true))
                    .font(.system(size: 19, weight: .semibold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.82)
            }
            .frame(width: 62, height: 62).padding(4)
            Text(meter == .temperature ? "温度" : meter.abbreviation)
                .font(.caption.weight(.medium)).frame(height: 16)
        }.frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(meter.title + meter.display(value))
    }
}

struct WidgetPage: View {
    @ObservedObject var model: MonitorModel
    private func tile(network: Bool) -> some View {
        let shown = (network ? model.preferences.restoreNetwork : model.preferences.restoreOverview) == true
        return VStack(spacing: 12) {
            DesktopTile(model: model, network: network, preview: true)
            HStack(spacing: 8) {
                if shown { Button("找回") { model.action?(.showTile(network)) }.touch(glass: true, radius: 15) }
                Button(shown ? "移除" : "添加到桌面") { model.action?(.widget(network)) }.touch(
                    glass: true, radius: 15)
            }
        }
    }
    var body: some View {
        SectionBox("桌面卡片") {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) {
                    tile(network: true)
                    tile(network: false)
                }.fixedSize()
                VStack(spacing: 20) {
                    tile(network: false)
                    tile(network: true)
                }
            }.frame(maxWidth: .infinity)
            Text("拖动标题或读数可移动卡片，松手后记住位置。点图钉可置顶，点「找回」临时显示在最前方。快照每 30 秒更新。").font(.callout).foregroundStyle(
                .secondary)
            if Bundle.main.object(forInfoDictionaryKey: "DDQWidgetGroup") != nil {
                Text("也可在 macOS 的编辑小组件面板中添加「赛博体温计」。").font(.caption)
            }
        }
        SectionBox("持续查看") {
            HStack(spacing: 10) {
                Button("简约总览") { model.action?(.overview) }.touch(glass: true, radius: 15)
                Button("打开置顶小窗") { model.action?(.pin) }.touch(glass: true, radius: 15)
            }
            Text("简约总览汇集主要指标，置顶小窗只显示温度、CPU 和内存。两者均按秒更新。").foregroundStyle(.secondary)
        }
    }
}
