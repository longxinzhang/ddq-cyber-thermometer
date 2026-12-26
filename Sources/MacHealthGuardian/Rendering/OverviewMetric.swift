import SwiftUI
import MacHealthGuardianCore

extension Meter {
    /// Only the chart and its leading symbol carry a category colour.
    func overviewTint(_ scheme: ColorScheme) -> Color {
        let hue: Double
        switch self {
        case .temperature: hue = 0.055
        case .cpu: hue = 0.465
        case .power, .cpuPower, .gpuPower: hue = 0.106
        case .memory: hue = 0.593
        case .gpu, .gpuTemperature: hue = 0.718
        case .fan: hue = 0.518
        case .battery, .pressure, .swap: hue = 0.395
        case .download: hue = 0.64
        case .upload: hue = 0.9
        case .read: hue = 0.53
        case .write: hue = 0.07
        case .latency: hue = 0.80
        }
        let light = scheme == .light
        let bright = (self == .power || self == .temperature || self == .write)
        return Color(
            hue: hue, saturation: light ? 0.78 : 0.55, brightness: light ? (bright ? 0.84 : 0.68) : 0.94)
    }
}

struct OverviewMetric: View {
    let key: Meter
    let secondary: Meter?
    let point: SamplePoint
    let history: [SamplePoint]
    let marker: Date?
    let grid: Bool
    let detail: String
    let inspect: (Date?) -> Void
    let open: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var title: String {
        switch key {
        case .download: "网络流量"
        case .read: "磁盘读写"
        default: key.title
        }
    }
    private var color: Color {
        if key == .temperature && point.thermalWarning { return .red }
        if key == .pressure, let n = point[key], n >= 55 { return n >= 80 ? .red : .orange }
        return key.overviewTint(scheme)
    }
    private var label: some View {
        HStack(spacing: 6) {
            Image(systemName: key == .download ? "network" : key.symbol)
                .symbolRenderingMode(.monochrome).foregroundStyle(color)
                .frame(width: 16)
            Text(title).fontWeight(.medium).lineLimit(1)
            if grid {
                Spacer()
                Chevron()
            }
        }.font(.system(size: grid ? 13 : 12))
    }
    private func speed(_ meter: Meter, _ dashed: Bool) -> some View {
        HStack(spacing: 5) {
            Path { p in
                p.move(to: CGPoint(x: 0, y: 2))
                p.addLine(to: CGPoint(x: 12, y: 2))
            }
            .stroke(
                meter.overviewTint(scheme),
                style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: dashed ? [3, 3] : [])
            )
            .frame(width: 12, height: 4)
            Text(meter == .read ? "读" : meter == .write ? "写" : meter == .download ? "↓" : "↑")
                .font(.caption).foregroundStyle(.secondary)
            Text(meter.display(point[meter])).font(.system(size: grid ? 14 : 12, weight: .semibold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.78)
        }
        .accessibilityLabel(meter.title + meter.display(point[meter]))
    }
    @ViewBuilder private var reading: some View {
        if let secondary {
            if grid {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 9) {
                        speed(key, false)
                        speed(secondary, true)
                    }.fixedSize()
                    VStack(alignment: .leading, spacing: 1) {
                        speed(key, false)
                        speed(secondary, true)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    speed(key, false)
                    speed(secondary, true)
                }
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(key.display(point[key])).font(
                    .system(size: grid ? 24 : 19, weight: .semibold, design: .rounded)
                )
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.74)
                if key == .pressure, let value = point[key] {
                    Text(value >= 80 ? "紧张" : value >= 55 ? "偏高" : "正常").font(.caption2).foregroundStyle(
                        color)
                }
            }
        }
    }
    private var note: some View {
        Text(detail).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            .lineLimit(1).minimumScaleFactor(0.76)
    }
    private var plot: some View {
        GeometryReader { area in
            Trend(
                points: history, meter: key, secondary: secondary, ink: color,
                comparison: secondary?.overviewTint(scheme), marker: marker
            )
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let pos):
                    inspect(history.sample(atFraction: pos.x / max(1, area.size.width))?.time)
                case .ended: inspect(nil)
                }
            }
        }.padding(.horizontal, 3)
    }
    var body: some View {
        Button(action: open) {
            Group {
                if grid {
                    VStack(alignment: .leading, spacing: 5) {
                        label
                        reading.frame(minHeight: 29, alignment: .leading)
                        plot
                        note
                    }.padding(.horizontal, 13).padding(.vertical, 10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .surface(color, radius: 16)
                } else {
                    GeometryReader { area in
                        let short = area.size.height < 60
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: short ? 1 : 4) {
                                if short && secondary != nil {
                                    HStack(spacing: 6) {
                                        Image(systemName: key == .download ? "network" : key.symbol)
                                            .foregroundStyle(color).frame(width: 16)
                                        reading
                                    }.accessibilityLabel(title)
                                } else {
                                    label
                                    reading
                                }
                            }.frame(width: 139, alignment: .leading)
                            VStack(alignment: .trailing, spacing: 3) {
                                plot
                                if area.size.height >= 56 || key == .power || key == .gpu || key == .memory {
                                    note
                                }
                            }
                        }
                        .padding(.horizontal, 11).padding(.vertical, short ? 3 : 7)
                        .frame(width: area.size.width, height: area.size.height)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 13))
            .overlay {
                RoundedRectangle(cornerRadius: grid ? 16 : 13, style: .continuous)
                    .strokeBorder(color.opacity(hovering ? 0.33 : 0), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .buttonStyle(.plain)
        .help("悬停折线同步查看时刻，点击打开详情")
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: hovering)
    }
}
