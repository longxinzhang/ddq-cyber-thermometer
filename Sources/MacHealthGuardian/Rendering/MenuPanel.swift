import SwiftUI
import MacHealthGuardianCore

struct MenuPanel: View {
    @ObservedObject var model: MonitorModel
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var hoveredMetric: Meter?
    @State private var pane = 0
    @State private var expanded = false
    @State private var month = Date()
    private static let logo =
        Bundle.main.url(forResource: "Chick", withExtension: "png").flatMap { NSImage(contentsOf: $0) }
        ?? NSApplication.shared.applicationIconImage ?? NSImage(size: NSSize(width: 30, height: 30))
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: Self.logo).resizable().frame(width: 30, height: 30)
                Text("赛博体温计").fontWeight(.semibold)
                if model.level != .normal {
                    Text(model.level.title).foregroundStyle(model.level.color).font(.caption.bold())
                }
                Spacer()
                Button {
                    model.action?(.pin)
                } label: {
                    Image(systemName: "pin")
                }.touch(glass: true, radius: 15).help("固定实时小窗")
                Button {
                    model.action?(.open(.appearance))
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }.touch(glass: true, radius: 15).help("字号、指标与样式")
                Menu {
                    Button("简约总览") { model.action?(.overview) }.keyboardShortcut("1")
                    Button("刚才卡了 · 标记") { model.bookmark() }
                    Button("本机信息") { model.action?(.open(.device)) }
                    Button("桌面组件") { model.action?(.open(.widgets)) }
                    Button("数据管理") { model.action?(.open(.storage)) }
                    Divider()
                    Button("刷新") { model.action?(.refresh) }.keyboardShortcut("r")
                    Button("复制诊断信息") { model.action?(.diagnose) }
                    Button(model.loginEnabled ? "✓ 开机启动" : "开机启动") { model.action?(.login) }
                    Button("检查更新…") { model.action?(.update) }
                    Text(AppVersion.menuTitle)
                    Divider()
                    Button("退出") { model.action?(.quit) }.keyboardShortcut("q")
                } label: {
                    Image(systemName: "ellipsis").frame(width: 20, height: 22)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.font(.system(size: 15)).frame(height: 52)
            Divider()
            ScrollView {
                if pane == 0 { readings }
                if pane == 1 { calendar }
                if pane == 2 { shortcuts }
            }
            Divider()
            HStack(spacing: 7) {
                Button {
                    pane = pane == 1 ? 0 : 1
                } label: {
                    Label("日历", systemImage: "calendar").padding(5)
                }.foregroundStyle(pane == 1 ? Color.accentColor : Color.secondary)
                Button {
                    pane = pane == 2 ? 0 : 2
                } label: {
                    Label("快捷", systemImage: "link").padding(5).help("快捷入口")
                }.foregroundStyle(pane == 2 ? Color.accentColor : Color.secondary)
                Spacer(minLength: 0)
                Button {
                    model.action?(.overview)
                } label: {
                    Label("总览", systemImage: "rectangle.split.2x2").padding(5)
                }.help("简约总览").accessibilityLabel("简约总览")
                Button {
                    model.action?(.open(.metric(.temperature)))
                } label: {
                    HStack {
                        Text("监控窗口")
                        Image(systemName: "arrow.up.right")
                    }.fontWeight(.semibold).padding(.horizontal, 14).padding(.vertical, 9)
                        .foregroundStyle(.white).background(Color.accentColor, in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.8))
                        .shadow(color: Color.accentColor.opacity(0.23), radius: 5, y: 2)
                }
            }.frame(height: 56)
        }
        .touch().font(.system(size: model.preferences.panel))
        .padding(.horizontal, 17).frame(width: model.preferences.panel > 14 ? 415 : 368, height: height)
        .background(WindowSurface(accent: .cyan, radius: 18, insidePopover: true))
        .onDisappear {
            hoveredMetric = nil
            expanded = false
            pane = 0
        }
        .animation(reduce ? nil : .easeOut(duration: 0.11), value: hoveredMetric)
        .animation(reduce ? nil : .easeInOut(duration: 0.16), value: pane)
        .animation(reduce ? nil : .easeInOut(duration: 0.16), value: expanded)
        .monitorTheme(model.preferences)
    }
    private var height: CGFloat {
        let desired =
            Double(pane == 0 ? (expanded ? 673 : 550) : pane == 1 ? 435 : 337)
            + (model.preferences.panel - 13) * 11
        return min(desired, (NSScreen.main?.visibleFrame.height ?? 800) - 45)
    }
    private var readings: some View {
        VStack(spacing: 0) {
            Button {
                model.action?(.open(.metric(.temperature)))
            } label: {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Text("核心温度")
                            Image(systemName: "arrow.up.right").font(.caption).opacity(
                                hoveredMetric == .temperature ? 1 : 0)
                        }.foregroundStyle(
                            hoveredMetric == .temperature ? Meter.temperature.tint : Color.secondary)
                        Text(Meter.temperature.display(model.point[.temperature])).font(
                            .system(size: 43, weight: .semibold, design: .rounded)
                        ).monospacedDigit()
                        HStack(spacing: 5) {
                            Circle().fill(model.point.thermalWarning ? Color.red : Color.green).frame(
                                width: 7, height: 7)
                            Text(model.snapshot.thermalStateText).font(.caption)
                        }
                    }
                    VStack(spacing: 8) {
                        let history = model.points.recent(seconds: 60)
                        HStack {
                            Text("近 60 秒")
                            Spacer()
                            Text(
                                "峰值 "
                                    + Meter.temperature.display(history.compactMap { $0[.temperature] }.max())
                            )
                        }.font(.caption).foregroundStyle(.secondary)
                        Trend(points: history, meter: .temperature).frame(height: 60)
                    }
                }.padding(.horizontal, 7).padding(.vertical, 12).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .onHover { hoveredMetric = $0 ? .temperature : nil }
                .padding(.vertical, 5)
                .help("查看核心温度曲线")
            HStack(spacing: 12) {
                card(.cpu)
                card(.memory)
            }.padding(.bottom, 9)
            row("gauge.medium", "内存压力", .memory) {
                Text("估算 " + Meter.pressure.display(model.point[.pressure])).font(.caption).foregroundStyle(
                    .secondary)
                if model.point[.pressure] != nil {
                    Text(model.snapshot.memory.pressure.level.displayText).foregroundStyle(
                        (model.point[.pressure] ?? 0) >= 55 ? Color.orange : Color.green)
                }
            }
            row("fanblades", "风扇转速", .fan) {
                Text(model.snapshot.fan.isFanless ? "无风扇" : Meter.fan.display(model.point[.fan]))
            }
            row("network", "网络", .download) {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.down").foregroundStyle(.purple)
                    Text(Meter.download.display(model.point[.download]))
                }
                HStack(spacing: 3) {
                    Image(systemName: "arrow.up").foregroundStyle(.pink)
                    Text(Meter.upload.display(model.point[.upload]))
                }
            }
            Button {
                expanded.toggle()
            } label: {
                HStack {
                    Image(systemName: "chart.bar").frame(width: 19).foregroundStyle(.secondary)
                    Text("高占用进程")
                    Spacer()
                    if !expanded, let first = model.ranks[.cpu]?.first {
                        Text(first.name + " · " + first.value.percentText).fontWeight(.medium).lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Chevron().rotationEffect(.degrees(expanded ? 90 : 0))
                }.frame(height: 39).contentShape(Rectangle())
            }
            if expanded { RankList(model: model).padding(.horizontal, 8).padding(.bottom, 6) }
            HStack {
                Button("刚才卡了？") { model.bookmark() }.foregroundStyle(Color.accentColor)
                Spacer()
                Button("查看排行") { model.action?(.open(.processes)) }
                Text(model.snapshot.updatedAt.timeText).monospacedDigit()
            }.foregroundStyle(.secondary).font(.caption).padding(.top, 6)
        }
    }
    private func card(_ key: Meter) -> some View {
        Button {
            model.action?(.open(.metric(key)))
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    MetricLabel(meter: key).fontWeight(.medium)
                    Spacer()
                    Chevron()
                }
                HStack(alignment: .lastTextBaseline) {
                    Text(key.display(model.point[key])).font(
                        .system(size: model.preferences.panel * 1.9, weight: .semibold, design: .rounded)
                    ).monospacedDigit()
                    Spacer(minLength: 2)
                    let memory = String(
                        format: "%.1f/%.0f GB", model.snapshot.memory.usedGB, model.snapshot.memory.totalGB)
                    Text(key == .cpu ? "\(Machine.processors) 核" : memory).font(.system(size: 11))
                        .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.82)
                }
                Trend(points: model.points.recent(seconds: 60), meter: key).frame(height: 32)
            }.padding(11).surface(key.tint, radius: 15)
                .overlay {
                    RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(
                        key.tint.opacity(hoveredMetric == key ? 0.32 : 0), lineWidth: 1
                    ).allowsHitTesting(false)
                }
        }.buttonStyle(.plain).onHover { hoveredMetric = $0 ? key : nil }
    }
    private func row<V: View>(_ symbol: String, _ text: String, _ key: Meter, @ViewBuilder content: () -> V)
        -> some View
    {
        Button {
            model.action?(.open(.metric(key)))
        } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol).frame(width: 19).foregroundStyle(.secondary)
                Text(text)
                Spacer(minLength: 4)
                Group { content() }.monospacedDigit().fontWeight(.medium)
                Chevron()
            }.frame(height: 39).contentShape(Rectangle())
        }
    }
    private var calendar: some View {
        let grid = MonthCalendarGrid.grid(monthContaining: month)
        return VStack(spacing: 9) {
            HStack {
                Button {
                    month = MonthCalendarGrid.month(offsetBy: -1, from: month)
                } label: {
                    Image(systemName: "chevron.left")
                }
                Spacer()
                Text(grid.title).font(.headline)
                Spacer()
                Button {
                    month = MonthCalendarGrid.month(offsetBy: 1, from: month)
                } label: {
                    Image(systemName: "chevron.right")
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 6) {
                ForEach(MonthCalendarGrid.weekdayTitles, id: \.self) { Text($0).foregroundStyle(.secondary) }
                ForEach(grid.days.indices, id: \.self) { i in
                    let day = grid.days[i]
                    Text(day.map { String($0.day) } ?? "").frame(width: 27, height: 27)
                        .foregroundStyle(day?.isToday == true ? Color.white : Color.primary)
                        .background(day?.isToday == true ? Color.accentColor : Color.clear, in: Circle())
                }
            }
            Button("回到今天") { month = Date() }.foregroundStyle(Color.accentColor)
        }.padding()
    }
    private var shortcuts: some View {
        let links = model.quickLinks.links
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                model.action?(.editLinks)
            } label: {
                Label("管理快捷入口", systemImage: "plus.circle")
            }.foregroundStyle(Color.accentColor)
            Divider()
            if links.compactMap({ $0 }).isEmpty { Text("暂无入口，请先添加。").foregroundStyle(.secondary) }
            ForEach(links.indices, id: \.self) { index in
                if let link = links[index] {
                    Button {
                        model.action?(.openLink(index))
                    } label: {
                        HStack {
                            Image(systemName: "arrow.up.right.square")
                            Text(link.title).lineLimit(1)
                            Spacer()
                        }.frame(height: 29).contentShape(Rectangle())
                    }.help(link.url?.host ?? link.title)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
    }
}
