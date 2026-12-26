import Foundation

public enum LoadLevel: String, CaseIterable, Sendable, Codable {
    case normal, busy, heavy, hot, offline
    public var title: String {
        switch self {
        case .normal: "平稳"
        case .busy: "忙碌"
        case .heavy: "持续高负载"
        case .hot: "系统热警告"
        case .offline: "温度未读"
        }
    }
    public var glyph: String { "status-" + rawValue }
}

public struct LoadIndicator: Sendable {
    private var busy: Double?
    private var high: Double?
    private var calm: Double?
    private var load = LoadLevel.normal
    private var last: Double?
    public init() {}
    public mutating func update(_ p: SamplePoint) -> LoadLevel {
        let now = p.uptime
        if p.gap || last.map({ now <= $0 || now - $0 > 5 }) == true { self = Self() }
        last = now
        let cpu = p[.cpu]
        busy = (cpu ?? 0) >= 70 ? busy ?? now : nil
        high = (cpu ?? 0) >= 85 ? high ?? now : nil
        if high.map({ now - $0 >= 10 }) == true || (p[.pressure] ?? 0) >= 80 {
            load = .heavy
            calm = nil
        } else if load == .normal {
            if busy.map({ now - $0 >= 5 }) == true { load = .busy }
        } else {
            let threshold = load == .heavy ? 80.0 : 65.0
            calm = cpu.map({ $0 < threshold }) == true ? calm ?? now : nil
            if let start = calm, now - start >= 10 {
                load = (cpu ?? 0) >= 65 ? .busy : .normal
                calm = nil
            }
        }
        if p.thermalWarning { return .hot }
        if load == .heavy { return load }
        return p[.temperature] == nil ? .offline : load
    }
}
