import SwiftUI
import MacHealthGuardianCore

/// No nested scroller: fit the longest hardware list and all six destinations in the minimum window.
struct SidebarLayout {
    static let top: CGFloat = 36
    static let deviceHeight: CGFloat = 50
    static let bottom: CGFloat = 12
    static let separator: CGFloat = 17
    static let deviceGap: CGFloat = 8
    static let reserved = top + deviceHeight + bottom + 2 * separator + deviceGap
    let row: CGFloat
    init(height: CGFloat, meters: Int) {
        row = min(37, floor((height - Self.reserved) / CGFloat(meters + 6)))
    }
}

struct MonitorSidebar: View {
    @ObservedObject var model: MonitorModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.windowClarity) private var clarity
    @Environment(\.windowFinish) private var finish
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduce
    private var keys: [Meter] {
        let h = model.snapshot.hardware
        var meters: [Meter] = [.temperature, .cpu, .memory, .download, .read]
        if h.gpu != nil || h.gpuTemperature != nil || h.gpuWatts != nil { meters.append(.gpu) }
        if !model.snapshot.fan.isFanless { meters.append(.fan) }
        if h.systemWatts != nil || h.cpuWatts != nil || h.gpuWatts != nil { meters.append(.power) }
        if h.battery != nil { meters.append(.battery) }
        return meters
    }
    private var background: Color {
        let dark = scheme == .dark
        let solid = finish == .opaque || reduce || contrast == .increased
        return Color(white: dark ? 0.155 : 0.932).opacity(solid ? 1 : 0.80 - 0.38 * clarity)
    }
    var body: some View {
        GeometryReader { bounds in
            let meters = keys
            let layout = SidebarLayout(height: bounds.size.height, meters: meters.count)
            VStack(spacing: 0) {
                device
                    .frame(height: SidebarLayout.deviceHeight)
                    .padding(.bottom, SidebarLayout.deviceGap)
                ForEach(meters) { key in
                    destination(.metric(key), symbol: key.symbol, height: layout.row, meter: key)
                }
                separator
                destination(.processes, symbol: "chart.bar.xaxis", height: layout.row)
                destination(.history, symbol: "clock.arrow.circlepath", height: layout.row)
                destination(.today, symbol: "calendar", height: layout.row)
                Spacer(minLength: 0)
                separator
                destination(.widgets, symbol: "square.grid.2x2", height: layout.row)
                destination(.storage, symbol: "externaldrive", height: layout.row)
                destination(.appearance, symbol: "slider.horizontal.3", height: layout.row)
            }
            .padding(.top, SidebarLayout.top)
            .padding(.bottom, SidebarLayout.bottom)
            .padding(.horizontal, 11)
            .frame(width: bounds.size.width, height: bounds.size.height, alignment: .top)
        }
        .frame(width: 208)
        .background(background)
        .overlay(alignment: .trailing) { Divider().opacity(0.65) }
        .symbolRenderingMode(.monochrome)
    }
    private var separator: some View {
        Divider().padding(.horizontal, 7).frame(height: SidebarLayout.separator)
    }
    private var device: some View {
        Button {
            model.screen = .device
        } label: {
            HStack(spacing: 9) {
                Image(
                    systemName: model.snapshot.hardware.battery == nil ? "desktopcomputer" : "laptopcomputer"
                )
                .font(.system(size: 23, weight: .medium)).frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(Machine.chip).font(.headline).lineLimit(1).truncationMode(.middle)
                    Text("\(Machine.processors) 核 · \(Machine.physicalMemory.gbText)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 1)
                Chevron()
            }
            .padding(.horizontal, 9).frame(height: SidebarLayout.deviceHeight)
            .background(selection(.device)).contentShape(Rectangle())
        }.touch().help("本机信息 · \(Machine.chip)")
            .accessibilityAddTraits(model.screen == .device ? .isSelected : [])
    }
    private func selection(_ screen: Screen) -> some View {
        let opacity = contrast == .increased ? 0.18 : scheme == .dark ? 0.105 : 0.075
        return RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Color.primary.opacity(model.screen == screen ? opacity : 0))
    }
    private func name(_ screen: Screen) -> String {
        switch screen {
        case .metric(.read): "磁盘读写"
        case .metric(.download): "网络流量"
        case .metric(.power): "功耗"
        default: screen.title
        }
    }
    private func destination(_ screen: Screen, symbol: String, height: CGFloat, meter: Meter? = nil)
        -> some View
    {
        let active = model.screen == screen
        return Button {
            model.selectScreen(screen)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol).frame(width: 19)
                    .foregroundStyle(active ? Color.primary : Color.secondary)
                Text(name(screen)).lineLimit(1).fontWeight(active ? .semibold : .regular)
                Spacer(minLength: 3)
                if let meter {
                    let reading = model.point[meter]
                    Text(meter.display(reading, short: true))
                        .font(.system(size: 12, weight: active ? .semibold : .medium)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.85)
                        .foregroundStyle(active ? Color.primary : Color.secondary)
                        .help(meter.title + " " + meter.display(reading))
                }
            }
            .padding(.horizontal, 9)
            .frame(height: height - 2)
            .background(selection(screen))
            .contentShape(Rectangle())
        }
        .touch(radius: 9)
        .frame(height: height)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
