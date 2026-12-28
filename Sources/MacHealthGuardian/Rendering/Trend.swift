import SwiftUI
import MacHealthGuardianCore

/// Finite samples only. Missing data is never counted as zero.
struct TrendSummary {
    private(set) var low: Double?
    private(set) var high: Double?
    private var sum = 0.0
    private var count = 0
    var average: Double? { count == 0 ? nil : sum / Double(count) }
    init(_ points: [SamplePoint], _ meter: Meter, paired: Meter? = nil) {
        for point in points {
            if let value = point[meter] { add(value) }
            if let paired, let value = point[paired] { add(value) }
        }
    }
    private mutating func add(_ value: Double) {
        low = min(low ?? value, value)
        high = max(high ?? value, value)
        count += 1
        sum += value
    }
}

struct Trend: View {
    let points: [SamplePoint]
    let meter: Meter
    var secondary: Meter? = nil
    var detailed = false
    var sensorName: String?
    var ink: Color?
    var comparison: Color?
    var marker: SamplePoint?
    var inspect: ((Date?) -> Void)?
    @State private var hoveredSample: Date?

    var body: some View {
        let summary = TrendSummary(points, meter, paired: secondary)
        let low = summary.low ?? 0, high = summary.high ?? 1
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
            let margin = detailed ? TrendPlot.axisWidth : 0.0
            let width = max(1, geo.size.width - margin)
            ZStack(alignment: .topLeading) {
                TrendPlot(
                    size: geo.size, points: points, meter: meter, secondary: secondary, detailed: detailed,
                    ink: ink, comparison: comparison, floor: floor, ceiling: ceiling
                )
                .equatable()
                .frame(width: geo.size.width, height: geo.size.height)
                .allowsHitTesting(false)
                if let marker {
                    let x = marker.time.timeIntervalSince(start) / range * width
                    let height = geo.size.height
                    if let v = marker[meter] {
                        Path { path in
                            path.move(to: CGPoint(x: x, y: 0))
                            path.addLine(to: CGPoint(x: x, y: height))
                        }.stroke(.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        Circle().fill(ink ?? meter.tint).frame(width: 6, height: 6)
                            .position(x: x, y: height * (ceiling - v) / (ceiling - floor))
                    }
                    if let secondary, let v = marker[secondary] {
                        Circle().fill(comparison ?? secondary.tint).frame(width: 6, height: 6)
                            .position(x: x, y: height * (ceiling - v) / (ceiling - floor))
                    }
                }
                if summary.low == nil {
                    Text("暂无读数").font(.caption).foregroundStyle(.secondary).frame(
                        maxWidth: .infinity, maxHeight: .infinity)
                }
                if detailed, let date = hoveredSample, let near = points.first(where: { $0.time == date }) {
                    let hover = near.time.timeIntervalSince(start) / range * width
                    Rectangle().fill(.secondary.opacity(0.4)).frame(width: 1).offset(x: hover)
                    let first =
                        meter == .temperature ? temperatureDetail(near[meter]) : meter.display(near[meter])
                    let caption = first + (secondary.map { " / " + $0.display(near[$0]) } ?? "")
                    Text(near.time.timeText + "   " + caption).font(.caption.monospacedDigit()).padding(6)
                        .controlGlass(radius: 9).offset(
                            x: hover > width / 2 ? max(0, hover - 220) : hover + 6)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard detailed || inspect != nil else { return }
                let stamp: Date?
                switch phase {
                case .active(let pos):
                    stamp = pos.x <= width ? points.sample(atFraction: pos.x / width)?.time : nil
                case .ended: stamp = nil
                }
                if detailed, hoveredSample != stamp { hoveredSample = stamp }
                inspect?(stamp)
            }
        }
        .accessibilityLabel(
            (sensorName ?? meter.title) + "趋势，最低" + meter.display(summary.low) + "，最高"
                + meter.display(summary.high))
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
