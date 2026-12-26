import SwiftUI
import MacHealthGuardianCore

struct MetricDetails: View {
    @ObservedObject var model: MonitorModel
    let key: Meter
    private var h: HardwareSnapshot { model.snapshot.hardware }
    private var s: SystemSnapshot { model.snapshot }
    var body: some View {
        switch key {
        case .temperature, .fan:
            HStack(alignment: .top, spacing: 13) {
                SectionBox("散热情况") {
                    InfoRow("热状态", s.thermalStateText.replacingOccurrences(of: "热状态", with: ""))
                    InfoRow("核心温度", s.temperatureText)
                    InfoRow("GPU 温度", Meter.gpuTemperature.display(h.gpuTemperature))
                    InfoRow("风扇", s.fan.displayText)
                }
                SectionBox("CPU 占用前三") { RankList(model: model) }
            }
        case .cpu:
            SectionBox("整机与每个逻辑核心") {
                HStack {
                    InfoRow("用户态", h.cpu?.user.percentText ?? "—")
                    Divider()
                    InfoRow("系统态", h.cpu?.system.percentText ?? "—")
                    Divider()
                    InfoRow("空闲", h.cpu.map { max(0, 100 - $0.total).percentText } ?? "—")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 10) {
                    ForEach(h.cores.indices, id: \.self) { i in
                        VStack {
                            InfoRow("核 \(i+1)", h.cores[i].percentText).font(.caption)
                            ProgressView(value: h.cores[i], total: 100).tint(Meter.cpu.tint)
                        }
                    }
                }
            }
            SectionBox("CPU 占用前三") { RankList(model: model) }
        case .memory, .pressure, .swap:
            SectionBox("内存分布") {
                if h.memoryValid {
                    InfoRow("已用 / 物理内存", s.memory.usedGB.gbText + " / " + s.memory.totalGB.gbText)
                    InfoRow("可用", s.memory.availableGB.gbText)
                    InfoRow("压缩内存", s.memory.compressedGB.gbText)
                    InfoRow("固定内存", s.memory.wiredGB.gbText)
                    InfoRow("已用交换空间", h.swapValid ? s.memory.pressure.swapUsedGB.gbText : "—")
                    InfoRow(
                        "压力估算",
                        s.memory.pressure.level.displayText + " · "
                            + Meter.pressure.display(model.point[.pressure]))
                } else {
                    Text("暂无可用内存统计")
                }
            }
            SectionBox("占用内存最多") { RankList(model: model, kind: .memory) }
        case .read, .write:
            SectionBox("物理设备 · 每秒读写") {
                if h.disks.isEmpty { Text("设备未提供物理读写计数").foregroundStyle(.secondary) }
                ForEach(h.disks) { disk in
                    InfoRow(
                        disk.name,
                        "读 " + Meter.read.display(disk.read) + "   写 " + Meter.write.display(disk.write))
                }
            }
            Volumes(model: model)
            SectionBox("写入最多") { RankList(model: model, kind: .write) }
        case .download, .upload, .latency:
            SectionBox("本次统计") {
                InfoRow("活跃接口", s.network.interfaceText)
                if let r = model.archive.today {
                    InfoRow("今日接收 / 发送", formatBytes(r.downloaded) + " / " + formatBytes(r.uploaded))
                    InfoRow("有效采样", duration(r.networkSeconds))
                }
            }
            ProbeView(model: model)
        case .gpu, .power, .gpuPower, .cpuPower, .gpuTemperature:
            SectionBox("图形与能量") {
                InfoRow("GPU 负载", Meter.gpu.display(h.gpu))
                InfoRow("GPU 温度", Meter.gpuTemperature.display(h.gpuTemperature))
                InfoRow("CPU 估算功耗", Meter.cpuPower.display(h.cpuWatts))
                InfoRow("GPU 估算功耗", Meter.gpuPower.display(h.gpuWatts))
                InfoRow("系统功耗 · SMC", Meter.power.display(h.systemWatts))
                if let wh = model.archive.today?.wattHours {
                    InfoRow("今日已记录能耗", String(format: "%.2f Wh", wh))
                }
                Text("芯片与整机分别采样。机型未提供可靠读数时显示横线。").font(.caption).foregroundStyle(.secondary)
            }
        case .battery:
            if let battery = h.battery {
                SectionBox("电池与电源") {
                    InfoRow("供电", battery.plugged ? (battery.charging ? "充电中" : "已连接电源") : "使用电池")
                    InfoRow("电量", battery.percent?.percentText ?? "—")
                    InfoRow("容量健康度 · 估算", battery.health?.percentText ?? "—")
                    InfoRow("循环次数", battery.cycles.map(String.init) ?? "—")
                    InfoRow("电池功率", battery.watts.map { String(format: "%+.2f W", $0) } ?? "—")
                }
            } else {
                Text("未检测到内置电池")
            }
            SleepView(model: model)
        }
    }
}

struct ProcessPage: View {
    @ObservedObject var model: MonitorModel
    @State private var kind = Resource.cpu
    var body: some View {
        Picker("进程排序", selection: $kind) {
            ForEach(Resource.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden()
        SectionBox("最近采样 · " + kind.rawValue) {
            RankList(model: model, kind: kind, limit: 5)
            Text("仅在监控界面展开时采集。按同一进程的启动时间比较，磁盘数据按系统计入进程的字节数统计。").font(.caption).foregroundStyle(.secondary)
            Button("打开活动监视器") {
                if let url = NSWorkspace.shared.urlForApplication(
                    withBundleIdentifier: "com.apple.ActivityMonitor")
                {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        SleepView(model: model)
    }
}
struct ProbeView: View {
    @ObservedObject var model: MonitorModel
    @State private var host = ""
    var body: some View {
        SectionBox("网络质量 · TCP 443") {
            HStack {
                TextField("输入自己使用的主机名或 IP", text: $host).textFieldStyle(.roundedBorder).disabled(
                    model.probing)
                Button(model.probing ? "停止" : "开始测量") {
                    if model.probing { model.stopProbe() } else { model.startProbe(host) }
                }.disabled(!model.probing && host.isEmpty)
            }
            Text("手动开启后，每 5 秒连接一次目标。只测建连耗时，不发送网页请求。离开此页即停止。").font(.caption).foregroundStyle(.secondary)
            if let last = model.samples.last {
                let values = model.samples.compactMap(\.milliseconds)
                let jitter = zip(values, values.dropFirst()).map { abs($0 - $1) }
                InfoRow("最近一次", last.milliseconds.map { Meter.latency.display($0) } ?? last.message)
                InfoRow(
                    "相邻成功样本平均波动",
                    jitter.isEmpty ? "—" : Meter.latency.display(jitter.reduce(0, +) / Double(jitter.count)))
                InfoRow(
                    "近 \(model.samples.count) 次超时率",
                    String(
                        format: "%.1f%%",
                        100 * Double(model.samples.filter(\.timedOut).count) / Double(model.samples.count)))
            }
        }.onDisappear { model.stopProbe() }
    }
}
