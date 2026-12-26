import SwiftUI
import WidgetKit

struct MetricsEntry: TimelineEntry {
    let date: Date
    let readings: [String: Double]
}

struct MetricsProvider: TimelineProvider {
    func placeholder(in context: Context) -> MetricsEntry { MetricsEntry(date: Date(), readings: [:]) }
    func getSnapshot(in context: Context, completion: @escaping (MetricsEntry) -> Void) { completion(load()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<MetricsEntry>) -> Void) {
        let item = load()
        completion(Timeline(entries: [item], policy: .after(item.date.addingTimeInterval(900))))
    }
    private func load() -> MetricsEntry {
        let empty = MetricsEntry(date: Date(), readings: [:])
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DDQWidgetGroup") as? String,
            let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group),
            let data = try? Data(contentsOf: directory.appendingPathComponent("status.json")),
            let values = try? JSONDecoder().decode([String: Double].self, from: data)
        else { return empty }
        return MetricsEntry(date: Date(), readings: values)
    }
}
struct SnapshotBody: View {
    @Environment(\.widgetFamily) var family
    let entry: MetricsEntry
    var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            if family == .systemSmall {
                Label("网络快照", systemImage: "network").font(.headline)
                ForEach(["down", "up"], id: \.self) { k in
                    HStack {
                        Image(systemName: k == "down" ? "arrow.down" : "arrow.up").foregroundStyle(
                            k == "down" ? Color.indigo : Color.pink)
                        let v = entry.readings[k]
                        Text(
                            v.map {
                                ByteCountFormatter.string(
                                    fromByteCount: Int64(min(max(0, $0), 9e18)), countStyle: .file) + "/s"
                            } ?? "—")
                    }.font(.system(size: 16, weight: .semibold, design: .rounded)).lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            } else {
                Label("赛博体温计", systemImage: "desktopcomputer").font(.headline)
                HStack {
                    gauge("temperature", "温度", .orange)
                    gauge("cpu", "CPU", .mint)
                    gauge("memory", "内存", .blue)
                }
            }
            if let time = entry.readings["time"] {
                HStack {
                    Text("快照")
                    Text(Date(timeIntervalSince1970: time), style: .relative)
                    Text("前")
                }.font(.caption).foregroundStyle(.secondary)
            } else {
                Text("请先打开体温计").font(.caption)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func gauge(_ key: String, _ title: String, _ color: Color) -> some View {
        let number = entry.readings[key]
        let v = number ?? 0
        return Gauge(value: min(1, max(0, key == "temperature" ? (v - 35) / 65 : v / 100))) {
            Text(title)
        } currentValueLabel: {
            Text(number.map { String(format: "%.0f", $0) + (key == "temperature" ? "°" : "%") } ?? "—")
        }.gaugeStyle(.accessoryCircularCapacity).tint(color).frame(maxWidth: .infinity)
    }
    var body: some View {
        if #available(macOS 14.0, *) {
            content.containerBackground(.background, for: .widget)
        } else {
            content.padding()
        }
    }
}
@main
struct MonitorWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DDQMetrics", provider: MetricsProvider()) { entry in
            SnapshotBody(entry: entry)
        }
        .configurationDisplayName("赛博体温计")
        .description("查看最近的硬件与网络采样快照。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
