import SwiftUI
import MacHealthGuardianCore

struct Dashboard: View {
    @ObservedObject var model: MonitorModel
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        HStack(spacing: 0) {
            MonitorSidebar(model: model)
            VStack(spacing: 0) {
                HStack(spacing: 13) {
                    Text(model.screen.title).font(.system(size: 21, weight: .bold, design: .rounded))
                    Spacer()
                    Circle().fill(model.level.color).frame(width: 7, height: 7).shadow(
                        color: model.level.color.opacity(0.5), radius: 4)
                    Text(model.snapshot.updatedAt.timeText).monospacedDigit().foregroundStyle(.secondary)
                    Button {
                        model.action?(.overview)
                    } label: {
                        Label("简约总览", systemImage: "rectangle.split.2x2").font(.callout)
                    }.touch(glass: true, radius: 15).help("切换至简约总览").keyboardShortcut(
                        "1", modifiers: .command)
                    Button {
                        model.bookmark()
                    } label: {
                        Label("刚才卡了", systemImage: "bookmark").font(.callout)
                    }.touch(glass: true, radius: 15).help("为当前时段添加回看标记")
                    Button {
                        model.action?(.pin)
                    } label: {
                        Image(systemName: "pin")
                    }.touch(glass: true, radius: 15).help("固定实时小窗")
                }.padding(.top, 4).frame(height: 66)
                Divider()
                if let problem = model.archive.problem {
                    Text(problem).font(.callout).foregroundStyle(.orange).padding(.vertical, 3)
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 15) {
                            Color.clear.frame(height: 0).id("top")
                            content.id(model.screen).transition(
                                reduce ? .identity : .opacity.combined(with: .offset(y: 4)))
                        }.padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: model.screen) { _ in proxy.scrollTo("top", anchor: .top) }
                }
                if !model.notice.isEmpty {
                    HStack {
                        Text(model.notice)
                        Spacer()
                        Button("好") { model.notice = "" }
                    }.padding(10).background(.thinMaterial)
                }
            }.padding(.horizontal, 22).frame(maxWidth: .infinity, maxHeight: .infinity)
        }.background(WindowSurface(accent: .clear)).ignoresSafeArea()
            .animation(reduce ? nil : .easeOut(duration: 0.15), value: model.screen)
            .frame(minWidth: 770, minHeight: 548)
            .monitorTheme(model.preferences)
    }
    @ViewBuilder private var content: some View {
        switch model.screen {
        case .metric(let k): MetricPage(model: model, key: k).id(k)
        case .processes: ProcessPage(model: model)
        case .device: DevicePage(model: model)
        case .today: DailyPage(model: model)
        case .history: TimelinePage(model: model)
        case .storage: StoragePage(model: model)
        case .appearance: AppearancePage(model: model)
        case .widgets: WidgetPage(model: model)
        }
    }
}

struct SectionBox<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 14, weight: .semibold))
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16).surface()
    }
}
struct InfoRow: View {
    let name: String, value: String
    init(_ name: String, _ value: String) {
        self.name = name
        self.value = value
    }
    var body: some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.medium).monospacedDigit().textSelection(.enabled)
        }
    }
}

struct MetricPage: View {
    @ObservedObject var model: MonitorModel
    let key: Meter
    private var seconds: Int { model.rangeSeconds }
    @State private var alternate: Meter?
    private var options: [Meter] {
        switch key {
        case .memory: [.memory, .pressure, .swap]
        case .gpu: [.gpu, .gpuTemperature, .gpuPower]
        case .power: [.power, .cpuPower, .gpuPower]
        case .download: [.download, .upload, .latency]
        case .read: [.read, .write]
        default: [key]
        }
    }
    var body: some View {
        let trace = model.points.recent(seconds: seconds)
        let main = alternate ?? key
        let paired: Meter? = main == .download ? .upload : main == .read ? .write : nil
        let samples = trace.compactMap { $0[main] }
        VStack(spacing: 15) {
            HStack {
                MetricLabel(meter: main).foregroundStyle(.secondary)
                Text(main.display(model.point[main])).font(
                    .system(size: 27, weight: .semibold, design: .rounded)
                )
                .monospacedDigit()
                Spacer()
                Segments(entries: MonitorModel.periods, selected: $model.rangeSeconds) { "\($0/60) 分钟" }
                    .frame(width: 218)
            }
            if options.count > 1 {
                HStack(spacing: 12) {
                    ForEach(options) { k in
                        Button {
                            alternate = k
                        } label: {
                            HStack(spacing: 4) {
                                Circle().fill(k.tint).frame(width: 7, height: 7)
                                Text(k.title)
                                Text(k.display(model.point[k])).monospacedDigit()
                            }.font(.callout).padding(6)
                                .background(
                                    k == main ? k.tint.opacity(0.13) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        }.touch()
                    }
                    Spacer(minLength: 0)
                }
            }
            VStack(spacing: 7) {
                Trend(points: trace, meter: main, secondary: paired, detailed: true).frame(height: 151)
                HStack {
                    Text(trace.first?.time.timeText ?? "—")
                    Spacer()
                    Text(trace.last?.time.timeText ?? "—")
                }.foregroundStyle(.secondary).font(.caption).monospacedDigit()
            }
            HStack(spacing: 18) {
                InfoRow("最低", main.display(samples.min()))
                Divider()
                InfoRow(
                    "平均", main.display(samples.isEmpty ? nil : samples.reduce(0, +) / Double(samples.count)))
                Divider()
                InfoRow("最高", main.display(samples.max()))
            }.padding(12).background(main.tint.opacity(0.065), in: RoundedRectangle(cornerRadius: 12))
        }.padding(17).surface(main.tint, radius: 20)
        MetricDetails(model: model, key: key)
    }
}

struct DevicePage: View {
    @ObservedObject var model: MonitorModel
    var body: some View {
        HStack(spacing: 20) {
            Image(systemName: model.snapshot.hardware.battery == nil ? "desktopcomputer" : "laptopcomputer")
                .font(.system(size: 54, weight: .light)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text(Machine.chip).font(.title.bold())
                Text("\(Machine.model) · " + ProcessInfo.processInfo.operatingSystemVersionString)
                    .foregroundStyle(.secondary)
            }
        }.padding(8)
        SectionBox("硬件与系统") {
            InfoRow("逻辑核心", "\(Machine.processors) 核")
            InfoRow("物理内存", Machine.physicalMemory.gbText)
            if let cores = model.snapshot.hardware.gpuCores { InfoRow("GPU 核心", "\(cores) 核") }
            InfoRow("系统运行时间", duration(model.point.uptime))
            InfoRow("散热", model.snapshot.fan.displayText)
            InfoRow("热状态", model.snapshot.thermalStateText)
        }
        Volumes(model: model)
        SleepView(model: model)
    }
}
func duration(_ seconds: Double) -> String {
    let s = Int(seconds)
    if s < 60 { return "\(s) 秒" }
    if s < 3600 { return "\(s/60) 分 \(s%60) 秒" }
    return "\(s/3600) 小时 \(s%3600/60) 分"
}
struct SleepView: View {
    @ObservedObject var model: MonitorModel
    var body: some View {
        SectionBox("阻止休眠的进程") {
            let items = model.snapshot.hardware.sleepBlockers
            Text(items.isEmpty ? "未观察到活动的休眠断言" : items.joined(separator: "   ·   ")).foregroundStyle(
                .secondary)
        }
    }
}
struct Volumes: View {
    @ObservedObject var model: MonitorModel
    var body: some View {
        SectionBox("本地与外接存储") {
            ForEach(model.snapshot.hardware.volumes) { v in
                VStack(spacing: 5) {
                    InfoRow(
                        (v.isExternal ? "外接 · " : "") + v.name,
                        "可用 " + formatBytes(Double(v.free)) + " / " + formatBytes(Double(v.capacity)))
                    ProgressView(value: 1 - Double(v.free) / Double(v.capacity)).tint(
                        v.free < Int64(model.preferences.diskWarning) * 1_000_000_000
                            ? Color.orange : Color.blue)
                }
            }
            Text("同一 APFS 容器的卷可共享容量，勿重复相加。").font(.caption).foregroundStyle(.secondary)
        }
    }
}
