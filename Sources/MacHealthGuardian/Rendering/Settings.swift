import SwiftUI
import MacHealthGuardianCore

struct AppearancePage: View {
    @Environment(\.accessibilityReduceTransparency) private var reduce
    @Environment(\.colorSchemeContrast) private var contrast
    private var solidRequired: Bool { reduce || contrast == .increased }
    @ObservedObject var model: MonitorModel
    private func row<V: View>(_ title: String, @ViewBuilder content: () -> V) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            content().frame(maxWidth: 350)
        }
    }
    private var classicColumns: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                ForEach(ClassicStatus.columns) { key in
                    let selected = model.preferences.classicColumns.contains(key)
                    Button {
                        model.preferences.toggleClassic(key)
                    } label: {
                        HStack {
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                            Text(key.title)
                        }.padding(.horizontal, 10).frame(height: 28)
                    }.touch().disabled(selected && model.preferences.classicColumns.count == 1)
                }
            }
            Text("左侧小柱按上方顺序显示，至少保留一项。右侧固定显示温度、下载与上传速率。").font(.caption).foregroundStyle(.secondary)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("菜单栏预览").font(.headline)
                Spacer()
                Button("还原显示") {
                    let original = MonitorSettings()
                    model.preferences.meters = original.meters
                    model.preferences.font = original.font
                    model.preferences.panel = original.panel
                    model.preferences.style = original.style
                    model.preferences.mascot = original.mascot
                    model.preferences.legacyColumns = nil
                    model.preferences.appearance = 0
                    model.preferences.finish = .frost
                    model.preferences.clarity = nil
                    model.preferences.backgroundSeconds = original.backgroundSeconds
                    model.preferences.menuClick = original.menuClick
                    model.preferences.usesCustomBar = false
                }.touch(glass: true, radius: 15)
            }
            row("顶栏模式") {
                Segments(entries: [false, true], selected: $model.preferences.usesCustomBar) {
                    $0 ? "自定义" : "原版"
                }
            }
            BarDemo(model: model).id(model.preferences.style)
            if !model.preferences.usesCustomBar {
                Text("原版菜单 · 温度与实时上下行速率").font(.caption).foregroundStyle(.secondary)
            } else if model.preferences.style == .classic {
                classicColumns
            } else {
                Segments(
                    entries: BarPreset.allCases.map(\.rawValue),
                    selected: Binding(
                        get: {
                            BarPreset.allCases.first { $0.meters == model.preferences.meters }?.rawValue ?? ""
                        },
                        set: {
                            if let value = BarPreset(rawValue: $0) { model.preferences.meters = value.meters }
                        })
                ) { $0 }
            }
        }.padding(16).surface()
        PanelSettings(model: model)
        SectionBox("布局与材质") {
            if model.preferences.usesCustomBar {
                row("显示方式") {
                    Segments(entries: BarStyle.allCases, selected: $model.preferences.style) { $0.rawValue }
                }
                row("菜单栏字号") {
                    HStack(spacing: 8) {
                        Text("A").font(.caption2)
                        Slider(value: $model.preferences.font, in: 10...15, step: 1).accessibilityLabel("菜单栏字号")
                        Text("A").font(.title3)
                        Text("\(Int(model.preferences.font)) pt").monospacedDigit().frame(width: 44)
                    }
                }
            }
            row("面板字号") {
                Segments(entries: [12.0, 13.0, 15.0], selected: $model.preferences.panel) {
                    $0 == 12 ? "小" : $0 == 13 ? "标准" : "大"
                }
            }
            row("外观") {
                Segments(entries: [0, 1, 2], selected: $model.preferences.appearance) {
                    ["跟随系统", "浅色", "深色"][$0]
                }
            }
            row("界面材质") {
                Segments(
                    entries: WindowFinish.allCases,
                    selected: Binding(
                        get: { model.preferences.windowFinish },
                        set: { model.preferences.finish = $0 })
                ) { $0.label }
            }
            row("背景通透度") {
                HStack(spacing: 10) {
                    Slider(
                        value: Binding(
                            get: { model.preferences.windowClarity }, set: { model.preferences.clarity = $0 }),
                        in: 0...1, step: 0.01
                    )
                    .accessibilityLabel("背景通透度")
                    Text(model.preferences.windowClarity.formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit().frame(width: 47, alignment: .trailing)
                }
            }.disabled(solidRequired || model.preferences.finish == .opaque)
            row("仅顶栏时刷新") {
                Segments(
                    entries: [1, 2, 3],
                    selected: Binding(
                        get: { model.preferences.backgroundInterval },
                        set: { model.preferences.backgroundSeconds = $0 })
                ) { "\($0) 秒" }
            }
            if model.preferences.usesCustomBar && (model.preferences.style == .icon || model.preferences.style == .bar) {
                Toggle("显示雪鸡表情", isOn: $model.preferences.mascot).toggleStyle(.switch)
            }
            Text(solidRequired ? "系统已启用降低透明度或提高对比度，窗口将显示实色。" : "通透度越高，窗口后方的颜色越明显。模糊由系统渲染，实色模式会关闭背景效果。")
                .foregroundStyle(.secondary).font(.caption)
        }
        if model.preferences.usesCustomBar && model.preferences.style != .classic {
            SectionBox("按选择顺序排列") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 142))], spacing: 7) {
                    ForEach(
                        Meter.allCases.filter { $0 != .battery || model.snapshot.hardware.battery != nil }
                    ) {
                        k in
                        let number = model.preferences.meters.firstIndex(of: k)
                        Button {
                            model.preferences.toggle(k)
                        } label: {
                            HStack {
                                MetricLabel(meter: k)
                                Spacer()
                                if let number {
                                    Text("\(number+1)").font(.caption.bold()).foregroundStyle(.white).frame(
                                        width: 18, height: 18
                                    ).background(Color.accentColor, in: Circle())
                                }
                            }
                            .padding(9).background(
                                number == nil
                                    ? Color.secondary.opacity(0.06) : Color.accentColor.opacity(0.11),
                                in: RoundedRectangle(cornerRadius: 8))
                        }.touch().disabled(number != nil && model.preferences.meters.count == 1)
                    }
                }
                Text("取消再勾选可将指标移到末尾。顶栏空间不足时仅显示靠前的指标，悬停可看全部。").foregroundStyle(.secondary).font(.caption)
            }
        }
        SectionBox("提醒与快捷入口") {
            Toggle("高负载、热警告、恢复及启动盘空间提醒", isOn: $model.preferences.notices)
            Picker("同类提醒间隔", selection: $model.preferences.cooldown) {
                ForEach([5, 15, 30, 60], id: \.self) { Text("\($0) 分钟").tag($0) }
            }.disabled(!model.preferences.notices)
            Stepper(
                "启动盘剩余空间低于 \(model.preferences.diskWarning) GB 时提醒", value: $model.preferences.diskWarning,
                in: 1...100)
            Text("CPU 达 70% 持续 5 秒提示忙碌，达 85% 持续 10 秒进入高负载。系统热警告优先。").foregroundStyle(.secondary).font(
                .caption)
            HStack {
                Button("管理快捷入口") { model.action?(.editLinks) }
                Button(model.loginEnabled ? "取消开机启动" : "开机启动") { model.action?(.login) }
                Button("复制诊断信息") { model.action?(.diagnose) }
            }
        }
    }
}

struct StoragePage: View {
    @ObservedObject var model: MonitorModel
    @State private var confirm = false
    @State private var custom = false
    @State private var draft = ""
    private var amount: Int? { Int(draft.trimmingCharacters(in: .whitespacesAndNewlines)) }
    private func setLimit(_ n: Int) {
        guard HistoryOptions.range.contains(n) else { return }
        var pref = model.preferences
        pref.quota = n
        pref.days = pref.archive.days
        model.preferences = pref
    }
    var body: some View {
        SectionBox("本地存储") {
            let budget = model.preferences.archive.limit
            InfoRow("当前占用", formatBytes(Double(model.archive.bytes)) + " / " + formatBytes(Double(budget)))
            ProgressView(value: min(1, Double(model.archive.bytes) / Double(budget)))
            Toggle("记录历史数据", isOn: $model.preferences.history).toggleStyle(.switch)
            Text("实时明细保留在内存中。关闭记录会保留已有文件并停止写入，需要删除请使用下方清空按钮。").foregroundStyle(.secondary).font(.caption)
            Group {
                HStack {
                    Picker(
                        "容量上限",
                        selection: Binding(
                            get: {
                                custom || !HistoryOptions.presets.contains(model.preferences.quota)
                                    ? 0 : model.preferences.quota
                            },
                            set: { n in
                                custom = n == 0
                                if custom { draft = String(model.preferences.quota) } else { setLimit(n) }
                            })
                    ) {
                        ForEach(HistoryOptions.presets, id: \.self) { n in
                            Text(n == 1000 ? "1 GB" : "\(n) MB").tag(n)
                        }
                        Text("自定义…").tag(0)
                    }
                    if custom || !HistoryOptions.presets.contains(model.preferences.quota) {
                        TextField("16–1000", text: $draft).textFieldStyle(.roundedBorder).frame(width: 88)
                            .onSubmit { if let amount { setLimit(amount) } }
                            .onAppear { draft = String(model.preferences.quota) }
                        Text("MB")
                        Button("应用") { if let amount { setLimit(amount) } }.disabled(
                            !HistoryOptions.range.contains(amount ?? 0))
                    }
                }
                Text("可设置 16–1000 MB（1 GB），按需增长，不预占空间。缩短保留期会清理过期记录。")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("分钟汇总保留时间", selection: $model.preferences.days) {
                    ForEach(HistoryOptions.dayChoices(for: model.preferences.quota), id: \.self) { n in
                        Text("\(n) 天").tag(n)
                    }
                }
                Toggle("记录异常和手动标记（最多 200 条）", isOn: $model.preferences.events)
                Toggle("记录事件附近的进程与占用", isOn: $model.preferences.names).disabled(!model.preferences.events)
                Text("仅保留 CPU、内存、磁盘读写各前三项及时间。关闭此项会清除历史进程名和明细。")
                    .font(.caption).foregroundStyle(.secondary)
            }.disabled(!model.preferences.history)
            Text("日报最多保留 90 天。容量预算包含数据库及回滚日志，预留空间不足时暂停写入。磁盘可用空间低于 1 GB 时只保留实时监控。").font(.caption)
                .foregroundStyle(.secondary)
        }
        SectionBox("管理记录") {
            Text(model.worker.root.path).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            HStack {
                Button("打开数据目录") { NSWorkspace.shared.activateFileViewerSelecting([model.worker.root]) }
                Menu("导出 CSV") {
                    Button("分钟汇总") { export(false) }
                    Button("每日统计") { export(true) }
                }.frame(maxWidth: 130)
                Spacer()
                Button("清空历史数据", role: .destructive) { confirm = true }
            }
        }.alert("清空监控历史？", isPresented: $confirm) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { model.clear() }
        } message: {
            Text("将删除本应用的分钟汇总、日报、事件和当前趋势。已导出的文件不受影响。")
        }
    }
    private func export(_ days: Bool) {
        let picker = NSSavePanel()
        picker.nameFieldStringValue = days ? "DDQ-days.csv" : "DDQ-minutes.csv"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        model.worker.export(days: days, url: url) { model.notice = $0 }
    }
}

private struct BarDemo: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var model: MonitorModel
    var body: some View {
        let pref = model.preferences
        HStack(spacing: 10) {
            if !pref.usesCustomBar {
                let appearance =
                    NSAppearance(named: scheme == .dark ? .darkAqua : .aqua) ?? NSApp.effectiveAppearance
                Image(nsImage: CompactStatusRenderer().image(
                    for: model.snapshot, displayMetrics: MenuBarDisplaySettings(defaults: model.defaults).metrics,
                    appearance: appearance)
                ).fixedSize()
            } else if pref.style == .classic {
                let appearance =
                    NSAppearance(named: scheme == .dark ? .darkAqua : .aqua) ?? NSApp.effectiveAppearance
                Image(
                    nsImage: ClassicStatus.render(
                        model.point, level: model.level, settings: pref, appearance: appearance)
                ).fixedSize()
            } else {
                if pref.mascot && pref.style != .text,
                    let url = Bundle.main.url(forResource: model.level.glyph, withExtension: "svg"),
                    let icon = NSImage(contentsOf: url)
                {
                    Image(nsImage: icon).renderingMode(.template).resizable().scaledToFit().frame(height: 19)
                }
                ForEach(Array(pref.meters.prefix(5))) { key in
                    HStack(spacing: 3) {
                        if pref.style == .bar {
                            RoundedRectangle(cornerRadius: 2).fill(key.tint).frame(width: 4, height: 14)
                        } else if pref.style == .text {
                            Text(key.abbreviation)
                        } else if !pref.mascot || key != .temperature {
                            Image(systemName: key.symbol)
                        }
                        Text(key.display(model.point[key], short: true))
                    }
                }
                if pref.meters.count > 5 { Text("…") }
            }
        }.font(.system(size: pref.font, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(
            0.7
        )
        .padding(.horizontal, 16).frame(height: 38).controlGlass(radius: 16)
        .frame(maxWidth: .infinity).padding(.vertical, 14)
        .background(
            LinearGradient(
                colors: [.secondary.opacity(0.14), .secondary.opacity(0.05)],
                startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16))
    }
}
