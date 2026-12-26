import SwiftUI
import MacHealthGuardianCore

struct Trend: View {
    let points: [SamplePoint]
    let meter: Meter
    var secondary: Meter? = nil
    var detailed = false
    var ink: Color?
    var comparison: Color?
    var marker: Date?
    @State private var hoveredSample: Date?
    private var series: [Meter] { [meter] + [secondary].compactMap { $0 } }
    var body: some View {
        let all = series.flatMap { key in points.compactMap { $0[key] } }
        let low = all.min() ?? 0, high = all.max() ?? 1
        let spread = max(1, high - low)
        let percent = [Meter.cpu, .memory, .pressure, .gpu, .battery].contains(meter)
        // Avoid drawing a nearly flat signal as a full-height oscillation.
        let minimumSpan: Double =
            switch meter {
            case .temperature, .gpuTemperature: 4
            case .cpu, .memory, .gpu, .battery, .pressure: 10
            case .fan: 100
            case .power: 2
            default: 1
            }
        let halfSpan = max(minimumSpan, spread * 1.36) / 2
        let center = (low + high) * 0.5
        let floor = percent && detailed ? 0 : max(0, center - halfSpan)
        let ceiling = percent && detailed ? 100 : max(floor + minimumSpan, center + halfSpan)
        GeometryReader { geo in
            let range = max(1, points.last?.time.timeIntervalSince(points.first?.time ?? Date()) ?? 1)
            let start = points.first?.time ?? Date()
            let margin = detailed ? 63.0 : 0.0
            let width = max(1, geo.size.width - margin)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    if detailed {
                        for i in 0...4 {
                            let y = size.height * Double(i) / 4
                            if i % 2 == 0 {
                                let label = meter.display(
                                    ceiling - (ceiling - floor) * Double(i) / 4, short: true)
                                ctx.draw(
                                    Text(label).font(.system(size: 10).monospacedDigit()).foregroundColor(
                                        .secondary),
                                    at: CGPoint(x: size.width - 1, y: max(5, min(size.height - 5, y))),
                                    anchor: .trailing)
                            }
                            var grid = Path()
                            grid.move(to: CGPoint(x: 0, y: y))
                            grid.addLine(to: CGPoint(x: width, y: y))
                            ctx.stroke(
                                grid, with: .color(.secondary.opacity(0.26)),
                                style: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                        }
                    }
                    for key in series {
                        var line = Path(), area = Path()
                        var previous: CGPoint?
                        var lastTime: Date?
                        let color = key == meter ? ink ?? key.tint : comparison ?? key.tint
                        func finish() {
                            if let previous {
                                area.addLine(to: CGPoint(x: previous.x, y: size.height))
                                area.closeSubpath()
                            }
                            previous = nil
                        }
                        for p in points {
                            if p.gap || lastTime.map({ p.time.timeIntervalSince($0) > 5 }) == true {
                                finish()
                            }
                            lastTime = p.time
                            guard let value = p[key] else {
                                finish()
                                continue
                            }
                            let pt = CGPoint(
                                x: p.time.timeIntervalSince(start) / range * width,
                                y: size.height * (1 - (value - floor) / (ceiling - floor)))
                            if previous == nil {
                                line.move(to: pt)
                                area.move(to: CGPoint(x: pt.x, y: size.height))
                            } else {
                                line.addLine(to: pt)
                            }
                            area.addLine(to: pt)
                            previous = pt
                        }
                        if let pt = previous {
                            let r = detailed ? 3.0 : 1.7
                            if detailed {
                                ctx.fill(
                                    Path(ellipseIn: CGRect(x: pt.x - 6, y: pt.y - 6, width: 12, height: 12)),
                                    with: .color(color.opacity(0.18)))
                            }
                            ctx.fill(
                                Path(
                                    ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: 2 * r, height: 2 * r)),
                                with: .color(color))
                        }
                        finish()
                        if let marker, let p = points.first(where: { $0.time == marker }), let v = p[key] {
                            let x = marker.timeIntervalSince(start) / range * width
                            let y = size.height * (1 - (v - floor) / (ceiling - floor))
                            if key == meter {
                                var line = Path()
                                line.move(to: CGPoint(x: x, y: 0))
                                line.addLine(to: CGPoint(x: x, y: size.height))
                                ctx.stroke(
                                    line, with: .color(.secondary.opacity(0.5)),
                                    style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                            }
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6)),
                                with: .color(color))
                        }
                        ctx.fill(
                            area,
                            with: .linearGradient(
                                Gradient(colors: [
                                    color.opacity(ink == nil ? 0.25 : 0.15), color.opacity(0.01),
                                ]),
                                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                        ctx.stroke(
                            line, with: .color(color),
                            style: StrokeStyle(
                                lineWidth: detailed ? 1.9 : 1.5, lineCap: .round, lineJoin: .round,
                                dash: comparison != nil && key != meter ? [3, 3] : []))
                    }
                }
                if all.isEmpty {
                    Text("暂无读数").font(.caption).foregroundStyle(.secondary).frame(
                        maxWidth: .infinity, maxHeight: .infinity)
                }
                if detailed, let date = hoveredSample, let near = points.first(where: { $0.time == date }) {
                    let hover = near.time.timeIntervalSince(start) / range * width
                    Rectangle().fill(.secondary.opacity(0.4)).frame(width: 1).offset(x: hover)
                    let caption = series.map { $0.display(near[$0]) }.joined(separator: " / ")
                    Text(near.time.timeText + "   " + caption).font(.caption.monospacedDigit()).padding(6)
                        .controlGlass(radius: 9).offset(
                            x: hover > width / 2 ? max(0, hover - 220) : hover + 6)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard detailed else { return }
                switch phase {
                case .active(let pos):
                    let stamp = pos.x <= width ? points.sample(atFraction: pos.x / width)?.time : nil
                    if hoveredSample != stamp { hoveredSample = stamp }
                case .ended: hoveredSample = nil
                }
            }
        }
        .accessibilityLabel(
            meter.title + "趋势，最低" + meter.display(all.min()) + "，最高" + meter.display(all.max()))
    }
}

struct MetricLabel: View {
    let meter: Meter
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: meter.symbol).foregroundStyle(meter.tint)
            Text(meter.title)
        }
    }
}
struct Chevron: View {
    var body: some View { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }
}

struct RankList: View {
    @ObservedObject var model: MonitorModel
    var kind: Resource = .cpu
    var limit = 3
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let rows = Array((model.ranks[kind] ?? []).prefix(limit))
            if rows.isEmpty {
                Text(
                    model.processUnavailable
                        ? "暂时无法读取"
                        : kind == .growth && model.ranks[kind] == nil
                            ? "保持面板打开约一分钟后比较内存变化" : model.ranks.isEmpty ? "正在采样…" : "本次未观察到增长"
                ).font(.callout).foregroundStyle(.secondary)
            }
            ForEach(rows) { item in
                HStack {
                    Text(item.name).lineLimit(1).truncationMode(.middle).help("PID \(item.id) · \(item.name)")
                    Spacer()
                    Text(amount(item.value)).fontWeight(.medium).monospacedDigit()
                }.font(.callout)
            }
            if kind == .cpu {
                Text("单个逻辑核心满载为 100%，多核进程可超过 100%。").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private func amount(_ value: Double) -> String {
        switch kind {
        case .cpu: return String(format: "%.1f%%", value)
        case .read, .write: return value.bytesPerSecondText
        case .memory, .growth: return (kind == .growth ? "+" : "") + formatBytes(value)
        }
    }
}
func formatBytes(_ amount: Double) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(min(max(amount, 0), 9e18)), countStyle: .file)
}

extension Array where Element == SamplePoint {
    /// Resolve once per actual sample, not once per pixel the pointer crosses.
    func sample(atFraction fraction: Double) -> SamplePoint? {
        guard let first, let last else { return nil }
        let when = first.time.addingTimeInterval(
            Swift.min(1, Swift.max(0, fraction)) * last.time.timeIntervalSince(first.time))
        var low = 0, high = count - 1
        while low < high {
            let mid = (low + high) / 2
            if self[mid].time < when { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { return first }
        let right = self[low], left = self[low - 1]
        let result = when.timeIntervalSince(left.time) < right.time.timeIntervalSince(when) ? left : right
        return abs(result.time.timeIntervalSince(when)) <= 5 ? result : nil
    }
}
