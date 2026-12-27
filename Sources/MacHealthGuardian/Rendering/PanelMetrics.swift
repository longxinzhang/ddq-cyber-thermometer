import SwiftUI
import MacHealthGuardianCore

/// All plots share one read of the existing one-minute sampling buffer.
struct PanelMetrics: View {
    @ObservedObject var model: MonitorModel
    let editing: Bool

    var body: some View {
        let layout = model.panelLayout
        let history = model.trace(seconds: 60)
        VStack(spacing: 0) {
            item(.primary, layout, history).padding(.vertical, 6)
            HStack(spacing: 10) {
                item(.left, layout, history)
                item(.right, layout, history)
            }.padding(.bottom, 9)
            ForEach([PanelSlot.first, .second, .third]) { slot in
                item(slot, layout, history)
                    .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder private func item(_ slot: PanelSlot, _ layout: PanelLayout, _ history: [SamplePoint])
        -> some View
    {
        let key = layout[slot]
        let content = PanelReading(model: model, slot: slot, key: key, history: history, editing: editing)
        if editing {
            PanelPicker(model: model, slot: slot) { content }
        } else {
            Button {
                model.action?(.open(.metric(key)))
            } label: {
                content
            }
            .buttonStyle(.plain)
            .help(
                key == .temperature
                    ? model.snapshot.hardware.chipTemperature.hint + "\n点击查看测点，右键更换指标"
                    : "查看\(key.panelName)详情，右键更换指标"
            )
            .contextMenu {
                Text("更换\(slot.title)指标")
                PanelChoices(model: model, slot: slot)
            }
        }
    }
}

private struct PanelReading: View {
    @ObservedObject var model: MonitorModel
    let slot: PanelSlot
    let key: Meter
    let history: [SamplePoint]
    let editing: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hover = false
    private var value: Double? { model.point[key] }
    private var fontSize: CGFloat { model.preferences.panel }
    private var tint: Color {
        if key == .temperature && model.point.thermalWarning { return .red }
        if key == .pressure, value != nil {
            switch model.snapshot.memory.pressure.level {
            case .critical: return .red
            case .warning: return .orange
            case .normal: break
            }
        }
        return key.overviewTint(scheme)
    }
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: slot.rawValue < 3 ? 15 : 10, style: .continuous)
    }

    var body: some View {
        Group {
            switch slot {
            case .primary: primary
            case .left, .right: card
            default: row
            }
        }
        .contentShape(shape)
        .overlay {
            shape.strokeBorder(
                (hover && !editing ? tint : Color.accentColor).opacity(
                    hover ? 0.55 : editing ? 0.32 : 0.20), lineWidth: 1
            )
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hover)
            .allowsHitTesting(false)
        }
        .onHover { hover = $0 }
    }

    @ViewBuilder private var affordance: some View {
        if editing {
            Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                .foregroundStyle(Color.accentColor)
        } else if slot != .primary {
            Image(systemName: "chevron.right").font(.caption.weight(.medium)).foregroundStyle(
                Color.accentColor)
        }
    }

    private var plot: some View {
        Trend(
            points: history, meter: key, secondary: key.pairedMeter, ink: tint,
            comparison: key.pairedMeter?.overviewTint(scheme))
    }

    private var primary: some View {
        HStack(spacing: 13) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(key.panelName).fontWeight(.medium).lineLimit(1)
                    if editing {
                        affordance
                    } else {
                        Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Color.accentColor)
                            .opacity(hover ? 1 : 0.76)
                    }
                }.foregroundStyle(hover ? tint : Color.secondary)
                if let paired = key.pairedMeter {
                    pair(paired, size: 19)
                } else {
                    HStack(alignment: .lastTextBaseline, spacing: 3) {
                        Text(primaryValue)
                            .font(.system(size: 41, weight: .semibold, design: .rounded))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.53)
                        if key == .pressure, value != nil {
                            Text("/ 100").foregroundStyle(.secondary).font(.callout).lineLimit(1)
                        }
                    }
                    HStack(spacing: 5) {
                        if key == .temperature || key == .pressure && value != nil {
                            Circle().fill(
                                key == .temperature ? (model.point.thermalWarning ? Color.red : .green) : tint
                            )
                            .frame(width: 7, height: 7)
                        }
                        Text(caption).lineLimit(1).minimumScaleFactor(0.75)
                    }.font(.caption).foregroundStyle(.secondary)
                }
            }.frame(width: fontSize > 14 ? 140 : 122, alignment: .leading)
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("近 60 秒")
                    Spacer(minLength: 0)
                    let peak = TrendSummary(history, key).high
                    Text(peakLabel + key.display(peak, short: key.pairedMeter == nil)).monospacedDigit()
                }.font(.caption).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(.secondary)
                plot.frame(height: 60)
            }
        }.padding(.horizontal, 9).frame(maxWidth: .infinity, minHeight: 110)
    }

    private var peakLabel: String {
        switch key {
        case .download: "↓ 峰值 "
        case .read: "读峰值 "
        default: "峰值 "
        }
    }
    private var primaryValue: String {
        switch key {
        case .pressure, .fan, .swap: key.display(value, short: true)
        default: key.display(value)
        }
    }
    private var caption: String {
        let snapshot = model.snapshot
        if key == .temperature { return snapshot.thermalStateText }
        if key == .fan && snapshot.fan.isFanless { return "无风扇" }
        guard value != nil else { return key == .latency ? "在网络详情中测量" : "暂无读数" }
        switch key {
        case .pressure:
            return snapshotPressure
        case .cpu: return "\(Machine.processors) 核"
        case .memory: return String(format: "%.1f/%.0f GB", snapshot.memory.usedGB, snapshot.memory.totalGB)
        case .fan: return "RPM"
        case .swap: return "页/秒"
        case .gpu:
            return snapshot.hardware.gpuTemperature.map { "GPU " + Meter.gpuTemperature.display($0) }
                ?? "图形处理器"
        case .cpuPower, .gpuPower: return "估算功耗"
        case .power: return "整机读数"
        case .battery:
            return snapshot.hardware.battery?.charging == true
                ? "充电中" : (snapshot.hardware.battery?.plugged == true ? "外接电源" : "电池供电")
        case .latency: return "TCP 443"
        default: return "实时"
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: key.panelSymbol).foregroundStyle(tint)
                Text(key.panelName).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.78)
                Spacer(minLength: 0)
                affordance
            }
            Group {
                if let paired = key.pairedMeter {
                    pair(paired, size: 12)
                } else {
                    HStack(alignment: .lastTextBaseline, spacing: 3) {
                        Text(primaryValue)
                            .font(.system(size: fontSize * 1.85, weight: .semibold, design: .rounded))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.62).layoutPriority(1)
                        Spacer(minLength: 0)
                        if key == .pressure, value != nil {
                            Text(snapshotPressure).foregroundStyle(tint)
                        } else if [.memory, .cpu, .fan, .swap].contains(key) && value != nil {
                            Text(caption).foregroundStyle(.secondary)
                        }
                    }.font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.76)
                }
            }.frame(height: max(32, fontSize * 2.15))
            plot.frame(height: 32)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10).surface(tint, radius: 15)
    }
    private var snapshotPressure: String {
        "估算 · " + model.snapshot.memory.pressure.level.displayText
    }

    private func rate(_ meter: Meter, size: CGFloat) -> some View {
        HStack(spacing: 4) {
            Text(meter == .download ? "↓" : meter == .upload ? "↑" : meter == .read ? "读" : "写")
                .foregroundStyle(meter.overviewTint(scheme))
            Text(meter.display(model.point[meter])).monospacedDigit()
        }.font(.system(size: size, weight: .medium)).lineLimit(1).minimumScaleFactor(0.72)
            .accessibilityLabel(meter.title + meter.display(model.point[meter]))
    }
    private func pair(_ other: Meter, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            rate(key, size: size)
            rate(other, size: size)
        }
    }
    private var row: some View {
        HStack(spacing: 6) {
            Image(systemName: key.panelSymbol).frame(width: 19).foregroundStyle(.secondary)
            Text(key.panelName).lineLimit(1).minimumScaleFactor(0.82)
            Spacer(minLength: 1)
            if let paired = key.pairedMeter {
                rate(key, size: fontSize)
                rate(paired, size: fontSize)
            } else {
                if value != nil {
                    plot.frame(maxWidth: key == .pressure ? 66 : 86).frame(height: 20)
                        .padding(.horizontal, 3).accessibilityHidden(true)
                }
                Text(
                    key == .fan && model.snapshot.fan.isFanless
                        ? "无风扇" : (key == .pressure ? "估算 " : "") + key.display(value)
                )
                .monospacedDigit().fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.8)
                .layoutPriority(1).font(key == .pressure ? .caption : .system(size: fontSize))
                if key == .pressure, value != nil {
                    Text(model.snapshot.memory.pressure.level.displayText).foregroundStyle(tint)
                }
            }
            affordance
        }.padding(.horizontal, 7).frame(maxWidth: .infinity, minHeight: 37)
    }
}
