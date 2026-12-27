import MacHealthGuardianCore

/// The popover has three plots and three compact readouts. Transfer meters
/// always travel in pairs, so one slot shows both directions.
enum PanelSlot: Int, CaseIterable, Identifiable {
    case primary, left, right, first, second, third
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .primary: "主图"
        case .left: "左卡"
        case .right: "右卡"
        case .first: "第一行"
        case .second: "第二行"
        case .third: "第三行"
        }
    }
}

struct PanelLayout: Codable, Equatable {
    static let groups: [[Meter]] = [
        [.temperature, .cpu, .memory, .pressure, .swap],
        [.gpu, .gpuTemperature, .fan, .battery],
        [.power, .cpuPower, .gpuPower],
        [.download, .read, .latency],
    ]
    private static let defaults: [Meter] = [.temperature, .pressure, .power, .cpu, .fan, .download]
    private var items = defaults

    init() {}

    init(fanless: Bool, battery: Bool) {
        if fanless { items[PanelSlot.second.rawValue] = battery ? .battery : .read }
    }

    subscript(slot: PanelSlot) -> Meter { items[slot.rawValue] }

    func position(of metric: Meter) -> PanelSlot? {
        items.firstIndex(of: metric.panelKey).flatMap(PanelSlot.init)
    }

    mutating func assign(_ metric: Meter, to slot: PanelSlot) {
        let key = metric.panelKey
        if let previous = position(of: key) {
            items.swapAt(previous.rawValue, slot.rawValue)
        } else {
            items[slot.rawValue] = key
        }
    }

    func choices(fanless: Bool, battery: Bool) -> [[Meter]] {
        Self.groups.map { group in
            group.filter { metric in
                // A saved choice remains movable during a temporary sensor dropout.
                if items.contains(metric) { return true }
                if metric == .battery { return battery }
                if metric == .fan { return !fanless }
                return true
            }
        }
    }

    // A stale or damaged layout must not invalidate unrelated settings.
    init(from decoder: Decoder) throws {
        guard let raw = try? decoder.singleValueContainer().decode([String].self),
            raw.count == PanelSlot.allCases.count
        else { return }
        let decoded = raw.compactMap(Meter.init(rawValue:)).map(\.panelKey)
        if Set(decoded).count == PanelSlot.allCases.count { items = decoded }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(items.map(\.rawValue))
    }
}

extension Meter {
    var panelKey: Meter {
        switch self {
        case .upload: .download
        case .write: .read
        default: self
        }
    }
    var pairedMeter: Meter? {
        switch self {
        case .read: .write
        case .download: .upload
        default: nil
        }
    }
    var panelName: String {
        switch self {
        case .download: "网络流量"
        case .read: "磁盘读写"
        default: title
        }
    }

    /// Open submetrics on their own plot while keeping the parent selected in the sidebar.
    var detailGroup: Meter {
        switch self {
        case .pressure, .swap: .memory
        case .gpuTemperature: .gpu
        case .cpuPower, .gpuPower: .power
        case .latency, .upload: .download
        case .write: .read
        default: self
        }
    }
}
