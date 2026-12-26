import SwiftUI
import MacHealthGuardianCore

struct DailyPage: View {
    @ObservedObject var model: MonitorModel
    @State private var days: [Report] = []
    @State private var selected: Date?
    private var report: Report? {
        guard let selected else { return model.archive.today }
        return days.first { $0.start == selected }
    }
    var body: some View {
        Group {
            HStack {
                Button("今天") { selected = nil }
                Menu("历史日报") {
                    if days.isEmpty { Text("暂无往期日报") }
                    ForEach(days.reversed(), id: \.start) { day in
                        Button(day.start.formatted(date: .abbreviated, time: .omitted)) {
                            selected = day.start
                        }
                    }
                }.frame(width: 135)
                Spacer()
                if let r = report {
                    Text(r.start.formatted(date: .long, time: .omitted)).foregroundStyle(.secondary)
                }
            }
            if let r = report {
                SectionBox("记录时长 · " + duration(r.seconds)) {
                    InfoRow(
                        "CPU 平均 / 峰值", Meter.cpu.display(r.meanCPU) + " / " + Meter.cpu.display(r.peakCPU))
                    InfoRow(
                        "核心温度平均 / 峰值",
                        Meter.temperature.display(r.meanTemperature) + " / "
                            + Meter.temperature.display(r.temperature))
                    InfoRow(
                        "GPU 平均 / 峰值", Meter.gpu.display(r.meanGPU) + " / " + Meter.gpu.display(r.peakGPU))
                    InfoRow("内存峰值", Meter.memory.display(r.peakMemory))
                    InfoRow("高负载时长（含热警告）", duration(r.highSeconds))
                    InfoRow("系统热警告", duration(r.hotSeconds))
                    InfoRow("系统能耗", r.wattHours.map { String(format: "%.2f Wh", $0) } ?? "—")
                }
                SectionBox("累计流量") {
                    InfoRow(
                        "接收 / 发送",
                        r.networkSeconds > 0
                            ? formatBytes(r.downloaded) + " / " + formatBytes(r.uploaded) : "—")
                    InfoRow(
                        "读取 / 写入",
                        r.diskSeconds > 0 ? formatBytes(r.read) + " / " + formatBytes(r.written) : "—")
                    InfoRow("网络 / 磁盘记录时长", duration(r.networkSeconds) + " / " + duration(r.diskSeconds))
                    Text("仅统计有效采样区间。休眠、关机和监控未运行的时段不会补算。").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("等待第一个完整采样区间…").foregroundStyle(.secondary)
            }
            if selected == nil { SectionBox("当前 CPU 占用前三") { RankList(model: model) } }
        }
        .onAppear(perform: load)
    }
    private func load() {
        model.worker.fetch(days: true) { result in
            switch result {
            case .success(let reports): days = reports.filter { !Calendar.current.isDateInToday($0.start) }
            case .failure(let error): model.notice = error.localizedDescription
            }
        }
    }
}

struct TimelinePage: View {
    @ObservedObject var model: MonitorModel
    @State private var selected: UUID?
    @State private var history: [Report] = []
    @State private var chosen: Meter = .cpu
    var body: some View {
        Group {
            if !model.preferences.events { Text("事件记录已关闭，可以在数据管理中启用。").foregroundStyle(.secondary) }
            if let e = model.archive.events.first(where: { $0.id == selected }) ?? model.archive.events.first
            {
                let nearby = model.points.recent(seconds: 900).filter {
                    abs($0.time.timeIntervalSince(e.time)) <= 30
                }
                let records = history.filter { abs($0.start.timeIntervalSince(e.time)) < 100 }
                SectionBox(e.reason + " · " + e.time.formatted(date: .abbreviated, time: .standard)) {
                    InfoRow(
                        "CPU / 温度",
                        Meter.cpu.display(e.cpu) + " / " + Meter.temperature.display(e.temperature))
                    InfoRow(
                        "压力 / 换出", Meter.pressure.display(e.pressure) + " · " + Meter.swap.display(e.swap))
                    InfoRow("磁盘写入", Meter.write.display(e.write))
                    EventInspector(
                        event: e, pending: model.pendingEvents.contains(e.id),
                        enabled: model.preferences.names)
                    if !nearby.isEmpty {
                        Picker("前后 30 秒", selection: $chosen) {
                            ForEach([Meter.cpu, .memory, .temperature, .swap, .write, .gpu]) { k in
                                Text(k.title).tag(k)
                            }
                        }.pickerStyle(.segmented).labelsHidden()
                        Trend(points: nearby, meter: chosen, detailed: true).frame(height: 110)
                        Text(
                            "已采集区间  " + (nearby.first?.time.timeText ?? "—") + " – "
                                + (nearby.last?.time.timeText ?? "—")
                        ).font(.caption).foregroundStyle(.secondary)
                    } else if !records.isEmpty {
                        Text("相邻分钟峰值").font(.headline)
                        ForEach(records, id: \.start) { r in
                            InfoRow(
                                r.start.timeText,
                                "CPU " + Meter.cpu.display(r.peakCPU) + " · "
                                    + Meter.temperature.display(r.temperature) + " · 换出 "
                                    + Meter.swap.display(r.swap))
                        }
                    }
                }
            }
            SectionBox("事件记录") {
                if model.archive.events.isEmpty {
                    Text("还没有事件。遇到卡顿时点右上角「刚才卡了」，系统也会记录持续高负载与热警告。").foregroundStyle(.secondary)
                }
                LazyVStack(spacing: 9) {
                    ForEach(model.archive.events) { event in
                        Button {
                            selected = event.id
                            load(event)
                        } label: {
                            HStack {
                                Text(event.time.formatted(date: .abbreviated, time: .standard))
                                    .foregroundStyle(.secondary)
                                Text(event.reason)
                                if event.processes != nil {
                                    Image(systemName: "list.bullet.rectangle").help("含进程采样")
                                }
                                Spacer()
                                Text(
                                    Meter.cpu.display(event.cpu) + " · "
                                        + Meter.temperature.display(event.temperature))
                                Chevron()
                            }.padding(6).background(
                                selected == event.id ? Color.accentColor.opacity(0.12) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8)
                            ).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }.onAppear { load(model.archive.events.first) }
            .onChange(of: model.archive.events.first?.id) { _ in
                selected = nil
                load(model.archive.events.first)
            }
    }
    private func load(_ item: MonitorEvent?) {
        history = []
        guard let item, Date().timeIntervalSince(item.time) > 870 else { return }
        model.worker.fetch(
            days: false, from: item.time.addingTimeInterval(-100), through: item.time.addingTimeInterval(100)
        ) { result in
            if case .success(let rows) = result {
                history = rows.filter { abs($0.start.timeIntervalSince(item.time)) < 100 }
            }
        }
    }
}

private struct EventInspector: View {
    let event: MonitorEvent
    let pending: Bool
    let enabled: Bool
    @State private var kind: Resource = .cpu
    var body: some View {
        Divider()
        if let detail = event.processes {
            HStack {
                Text("事件附近的进程").font(.headline)
                Spacer()
                Text("采样于 " + detail.sampledAt.timeText).font(.caption).foregroundStyle(.secondary)
            }
            Segments(entries: [Resource.cpu, .memory, .read, .write], selected: $kind) { $0.rawValue }
            if detail[kind].isEmpty {
                Text("此采样区间没有可显示的占用").font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(Array(detail[kind].enumerated()), id: \.offset) { index, row in
                    HStack(spacing: 8) {
                        Text("\(index+1)").foregroundStyle(.secondary).font(.caption)
                        Text(row.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(amount(row.value)).monospacedDigit().fontWeight(.medium)
                    }
                }
            }
            Text(kind == .cpu ? "100% 表示占满一个逻辑核心。进程和事件时间接近，不能单凭排行判断原因。" : "仅保留采样时可读取的前三项。").font(.caption)
                .foregroundStyle(.secondary)
        } else if pending {
            HStack {
                ProgressView().controlSize(.small)
                Text("正在采集事件附近的进程…")
            }
        } else if let name = event.process {
            InfoRow("旧记录仅保留 CPU 首位", name)
        } else {
            Text(enabled ? "这条记录没有当时的进程样本，无法事后补录。" : "已关闭进程明细。可在「数据管理」中开启。")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
    private func amount(_ value: Double) -> String {
        switch kind {
        case .cpu: String(format: "%.1f%%", value)
        case .memory, .growth: formatBytes(value)
        case .read, .write: value.bytesPerSecondText
        }
    }
}
