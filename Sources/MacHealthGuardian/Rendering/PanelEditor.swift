import SwiftUI
import MacHealthGuardianCore

/// One picker for edit mode, the quick context menu and Display Settings.
struct PanelChoices: View {
    let model: MonitorModel
    let slot: PanelSlot

    var body: some View {
        let layout = model.panelLayout
        let groups = layout.choices(
            fanless: model.snapshot.fan.isFanless, battery: model.snapshot.hardware.battery != nil)
        ForEach(groups.indices, id: \.self) { section in
            if section > 0 { Divider() }
            ForEach(groups[section]) { key in
                let current = layout.position(of: key)
                let suffix =
                    current.map { $0 == slot ? "" : "  ·  \($0.title)" }
                    ?? (key == .latency ? "  ·  手动测量" : "")
                Button {
                    model.assignPanelMetric(key, to: slot)
                } label: {
                    Label(
                        key.panelName + suffix, systemImage: current == slot ? "checkmark" : key.panelSymbol)
                }
            }
        }
    }
}

extension Meter {
    var panelSymbol: String {
        switch self {
        case .read: "internaldrive"
        case .download: "network"
        default: symbol
        }
    }
}

struct PanelPicker<Content: View>: View {
    let model: MonitorModel
    let slot: PanelSlot
    @ViewBuilder var content: () -> Content

    var body: some View {
        Menu {
            PanelChoices(model: model, slot: slot)
        } label: {
            content().contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel("更换\(slot.title)指标，当前为\(model.panelLayout[slot].panelName)")
        .help("选择\(slot.title)指标")
    }
}

struct PanelSettings: View {
    @ObservedObject var model: MonitorModel

    var body: some View {
        SectionBox("菜单栏弹窗") {
            if model.preferences.usesCustomBar {
                HStack {
                    Text("单击菜单栏")
                    Spacer()
                    Segments(entries: MenuClick.allCases, selected: $model.preferences.menuClick) { $0.title }
                        .frame(maxWidth: 275)
                }
                Text("点总览右上角的「独立窗口」可拖动或置顶。⌥ 单击临时切换，右键打开显示设置。")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
            }
            let layout = model.panelLayout
            HStack(alignment: .top, spacing: 14) {
                group([.primary, .left, .right], layout)
                group([.first, .second, .third], layout)
            }
            HStack {
                Text("弹窗与顶栏分别设置。选择已显示的指标会交换位置。")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button("还原面板") { model.preferences.customPanel = nil }
                    .touch(glass: true, radius: 15)
                    .disabled(model.preferences.customPanel == nil)
            }
        }
    }

    private func group(_ slots: [PanelSlot], _ layout: PanelLayout) -> some View {
        VStack(spacing: 7) {
            ForEach(slots) { slot in
                let key = layout[slot]
                PanelPicker(model: model, slot: slot) {
                    HStack(spacing: 6) {
                        Text(slot.title).font(.caption).frame(width: 39).foregroundStyle(.secondary)
                        Image(systemName: key.panelSymbol).foregroundStyle(key.tint).frame(width: 16)
                        Text(key.panelName).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 1)
                        Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(
                            .secondary)
                    }
                    .padding(.horizontal, 9).frame(maxWidth: .infinity, minHeight: 34)
                    .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }.frame(maxWidth: .infinity)
    }
}
