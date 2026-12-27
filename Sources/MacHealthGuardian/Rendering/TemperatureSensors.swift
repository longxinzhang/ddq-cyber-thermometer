import SwiftUI
import MacHealthGuardianCore

func temperatureDetail(_ value: Double?) -> String {
    guard let value else { return "—" }
    return String(format: "%.1f°C", value)
}

extension ChipTemperature {
    var hint: String {
        if !sensors.isEmpty { return "芯片温度取当前 \(sensors.count) 个有效测点中的最高值 · \(source.rawValue)" }
        return source == .command ? "外部工具只提供单个温度读数" : "暂时无法读取芯片温度"
    }
}

struct TemperatureSensors: View {
    @ObservedObject var model: MonitorModel
    @State private var expanded = false
    @State private var hoverOrder: [String]?
    private var sample: ChipTemperature { model.snapshot.hardware.chipTemperature }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let hottest = sample.highest {
                Button {
                    hoverOrder = nil
                    expanded.toggle()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "thermometer.medium").foregroundStyle(Meter.temperature.tint)
                        Text("全部温度测点").font(.headline)
                        Text("\(sample.sensors.count)").monospacedDigit().font(.callout.weight(.medium))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(.primary.opacity(0.07), in: Capsule())
                        Spacer()
                        Text(sample.source.rawValue).font(.caption).foregroundStyle(.secondary)
                        Text(expanded ? "收起" : "展开").foregroundStyle(Color.accentColor)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                    }.frame(minHeight: 24).contentShape(Rectangle())
                }.touch().help(sample.hint)
                HStack(spacing: 9) {
                    Text("当前最高").foregroundStyle(.secondary)
                    Text(hottest.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        .help(hottest.name)
                    Text(temperatureDetail(hottest.celsius)).fontWeight(.semibold).foregroundStyle(
                        Meter.temperature.tint)
                    Spacer(minLength: 0)
                    Divider().frame(height: 14)
                    Text("测点均温").foregroundStyle(.secondary)
                    Text(temperatureDetail(sample.mean)).fontWeight(.semibold)
                }.monospacedDigit().lineLimit(1)
                if expanded {
                    Divider()
                    Text("按温度从高到低排列，点选查看曲线。测点编号不代表 CPU 核心编号。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(
                            horizontal: false, vertical: true)
                    grid
                }
            } else {
                Label(sample.hint, systemImage: "thermometer.medium")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let name = model.selectedSensor, !sample.sensors.contains(where: { $0.name == name }) {
                Text("该测点当前没有读数，曲线会保留已采集的部分。")
                    .foregroundStyle(.secondary).font(.caption)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 13).surface(radius: 16)
        .onDisappear { hoverOrder = nil }
    }

    // Keep targets still under the pointer while values continue to update.
    private var grid: some View {
        let readings = sample.ordered(holding: hoverOrder)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 214), spacing: 10)], spacing: 6) {
            ForEach(readings) { reading in
                TemperatureRow(reading: reading, selected: reading.name == model.selectedSensor) {
                    model.inspectSensor(model.selectedSensor == reading.name ? nil : reading.name)
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { inside in hoverOrder = inside ? readings.map(\.name) : nil }
    }
}

extension ChipTemperature {
    func ordered(holding names: [String]?) -> [TemperatureSensor] {
        guard let names else { return ranked }
        var remaining = Dictionary(sensors.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        let stable = names.compactMap { remaining.removeValue(forKey: $0) }
        return stable + remaining.values.sorted { $0.celsius > $1.celsius }
    }
}

private struct TemperatureRow: View {
    let reading: TemperatureSensor
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(reading.name).font(.callout).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Capsule().fill(.primary.opacity(0.07))
                    .frame(width: 48, height: 5)
                    .overlay(alignment: .leading) {
                        Capsule().fill(Meter.temperature.tint.opacity(0.85))
                            .frame(width: 48 * reading.celsius / TemperatureSensor.validRange.upperBound)
                    }.accessibilityHidden(true)
                Text(temperatureDetail(reading.celsius)).font(.callout.weight(.medium)).monospacedDigit()
                    .frame(width: 53, alignment: .trailing)
                Image(systemName: selected ? "checkmark.circle.fill" : "chevron.right")
                    .font(.caption).frame(width: 12)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            }
            .padding(.horizontal, 10).frame(height: 33).contentShape(Rectangle())
            .background(
                (selected ? Color.accentColor : .primary).opacity(selected ? 0.13 : 0.04),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(reading.name)，\(temperatureDetail(reading.celsius))")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(selected ? "返回芯片温度" : "查看 \(reading.name) 的温度曲线")
    }
}
