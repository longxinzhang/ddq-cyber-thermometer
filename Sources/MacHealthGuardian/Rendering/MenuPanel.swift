import SwiftUI
import MacHealthGuardianCore

struct MenuPanel: View {
    @ObservedObject var model: MonitorModel
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var editing: Bool
    @State private var pane = 0
    @State private var expanded = false
    @State private var month = Date()
    private static let logo =
        Bundle.main.url(forResource: "Chick", withExtension: "png").flatMap { NSImage(contentsOf: $0) }
        ?? NSApplication.shared.applicationIconImage ?? NSImage(size: NSSize(width: 30, height: 30))
    init(model: MonitorModel, editing: Bool = false) {
        self.model = model
        _editing = State(initialValue: editing)
    }

    // These 15 pt SF Symbols have different ink centers. Move the glyph
    // inside the shared 18 pt label box, leaving the hit area and glass in place.
    private func headerButton(
        _ title: String, symbol: String, opticalY: CGFloat, help: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 18, height: 18)
                .offset(y: opticalY)
        }
        .touch(glass: true, radius: 15)
        .accessibilityLabel(title)
        .help(help ?? title)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: Self.logo).resizable().frame(width: 30, height: 30)
                if editing {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("编辑面板").fontWeight(.semibold)
                        Text("点指标更换，重复选择会交换位置").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        editing = false
                    } label: {
                        Label("完成", systemImage: "checkmark").font(.callout.bold())
                            .foregroundStyle(Color.accentColor)
                    }.touch(glass: true, radius: 15)
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("赛博体温计").fontWeight(.semibold).lineLimit(1)
                        if model.level != .normal {
                            Text(model.level.title).foregroundStyle(model.level.color).font(.caption.bold())
                        }
                    }
                    Spacer(minLength: 0)
                    headerButton(
                        "编辑面板", symbol: "square.and.pencil", opticalY: -1,
                        help: "编辑面板 · 更换图表与列表指标"
                    ) {
                        pane = 0
                        expanded = false
                        editing = true
                    }
                    headerButton("固定实时小窗", symbol: "pin", opticalY: 1) {
                        model.action?(.pin)
                    }
                    headerButton("显示设置", symbol: "slider.horizontal.3", opticalY: -0.5, help: "字号、指标与样式") {
                        model.action?(.open(.appearance))
                    }
                    Menu {
                        Button("简约总览") { model.action?(.menuOverview) }.keyboardShortcut("1")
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
                }
            }.font(.system(size: 15)).frame(height: 52)
            Divider()
            ScrollView {
                if pane == 0 { readings }
                if pane == 1 { calendar }
                if pane == 2 { shortcuts }
            }
            Divider()
            if editing {
                HStack {
                    Button("还原面板") { model.preferences.customPanel = nil }
                        .disabled(model.preferences.customPanel == nil)
                        .touch(glass: true, radius: 15)
                    Spacer()
                    Text("更改自动保存").font(.caption).foregroundStyle(.secondary)
                }.frame(height: 56)
            } else {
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
                        model.action?(.menuOverview)
                    } label: {
                        Label("总览", systemImage: "rectangle.split.2x2").padding(5)
                    }.help("简约总览").accessibilityLabel("简约总览")
                    Button {
                        model.action?(.open(.metric(model.panelLayout[.primary])))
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
        }
        .touch().font(.system(size: model.preferences.panel))
        .padding(.horizontal, 17).frame(width: model.preferences.panel > 14 ? 415 : 368, height: height)
        .background(WindowSurface(accent: .cyan, radius: 18, insidePopover: true))
        .onDisappear {
            editing = false
            expanded = false
            pane = 0
        }
        .animation(reduce ? nil : .easeOut(duration: 0.13), value: editing)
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
            PanelMetrics(model: model, editing: editing)
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chart.bar").frame(width: 19).foregroundStyle(.secondary)
                    Text("高占用进程").lineLimit(1).fixedSize()
                    Spacer(minLength: 2)
                    if expanded {
                        Text("CPU 前三").font(.caption).foregroundStyle(.secondary)
                    } else if let first = model.ranks[.cpu]?.first {
                        Text(first.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        Text(first.value.percentText).fontWeight(.semibold).monospacedDigit().fixedSize()
                    } else {
                        Text(model.processUnavailable ? "暂时无法读取" : "采样中…").font(.caption).foregroundStyle(
                            .secondary)
                    }
                    Chevron().rotationEffect(.degrees(expanded ? 90 : 0))
                }.padding(.horizontal, 7).frame(height: 37).contentShape(Rectangle())
            }.touch(radius: 10)
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                .padding(.top, 4)
                .help(expanded ? "收起进程排行" : "查看 CPU 占用前三名")
            if expanded { RankList(model: model).padding(.horizontal, 8).padding(.vertical, 6) }
            if !editing {
                HStack {
                    Button("刚才卡了？") { model.bookmark() }.foregroundStyle(Color.accentColor)
                    Spacer()
                    Button("查看排行") { model.action?(.open(.processes)) }
                    Text(model.snapshot.updatedAt.timeText).monospacedDigit()
                }.foregroundStyle(.secondary).font(.caption).padding(.top, 8)
            }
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
                model.action?(.downloads)
            } label: {
                Label("打开访达下载文件夹", systemImage: "folder")
            }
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
