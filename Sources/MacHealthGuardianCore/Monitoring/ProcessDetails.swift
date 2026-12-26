import Foundation
import Darwin

public enum Resource: String, CaseIterable, Sendable {
    case cpu = "CPU", memory = "内存", growth = "一分钟增长", read = "读取", write = "写入"
}

public struct Contributor: Identifiable, Sendable {
    public let id: Int32
    public let name: String
    public let value: Double
}

/// Visible rankings are short. Keep a sorted prefix instead of retaining and
/// sorting a copy of every process for each resource.
private struct Leaders {
    let limit: Int
    private var items: [Contributor] = []
    init(limit: Int) { self.limit = limit }
    private static func higher(_ a: Contributor, _ b: Contributor) -> Bool {
        a.value == b.value ? a.id < b.id : a.value > b.value
    }
    mutating func add(_ candidate: Contributor) {
        // Avoid quadratic insertion cost for callers requesting a full ranking.
        if limit > 32 {
            items.append(candidate)
            return
        }
        if items.count == limit, let tail = items.last {
            guard Self.higher(candidate, tail) else { return }
            items.removeLast()
        }
        let position = items.firstIndex { Self.higher(candidate, $0) } ?? items.endIndex
        items.insert(candidate, at: position)
    }
    var result: [Contributor] {
        if limit > 32 { return Array(items.sorted(by: Self.higher).prefix(limit)) }
        return items
    }
}

extension ProcessCPUSample {
    fileprivate var seconds: Double {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return Double(uptimeTicks) * Double(tb.numer) / Double(tb.denom) / 1e9
    }
    public func ranking(_ kind: Resource, since earlier: Self, limit: Int = 5) -> [Contributor] {
        guard limit > 0, uptimeTicks > earlier.uptimeTicks else { return [] }
        let elapsed = seconds - earlier.seconds
        guard kind == .cpu || (elapsed > 0 && elapsed <= (kind == .growth ? 80 : 10)) else { return [] }
        let ticks = Double(uptimeTicks - earlier.uptimeTicks)
        var result = Leaders(limit: limit)
        for (pid, p) in processes {
            let value: Double?
            if kind == .memory {
                value = Double(p.footprint)
            } else {
                guard let prior = earlier.processes[pid], prior.startedAt == p.startedAt else { continue }
                switch kind {
                case .cpu:
                    guard p.userTicks >= prior.userTicks, p.systemTicks >= prior.systemTicks else { continue }
                    let busy =
                        Double(p.userTicks - prior.userTicks) + Double(p.systemTicks - prior.systemTicks)
                    // A fully occupied logical core is 100%. Keep idle processes for tie ordering.
                    value = busy / ticks * 100
                case .growth:
                    value =
                        elapsed >= 59 && p.footprint > prior.footprint
                        ? Double(p.footprint - prior.footprint) : nil
                case .read: value = HardwareReader.rate(p.read, prior.read, elapsed)
                case .write: value = HardwareReader.rate(p.write, prior.write, elapsed)
                default: value = nil
                }
            }
            if let value, value > 0 || kind == .cpu {
                result.add(Contributor(id: pid, name: p.name, value: value))
            }
        }
        return result.result
    }
}
public struct ProcessRanks: Sendable {
    /// Retain only PID, process start and footprint for one-minute comparisons.
    /// The full CPU and I/O readings are needed for just the preceding interval.
    private struct Footprint: Sendable {
        let birth: UInt64
        let size: UInt64
    }
    private var previous: ProcessCPUSample?
    private var history: [(time: Double, bytes: [Int32: Footprint])] = []
    public init() {}
    public mutating func push(_ sample: ProcessCPUSample) -> [Resource: [Contributor]] {
        let now = sample.seconds
        defer {
            previous = sample
            if history.last.map({ now - $0.time >= 3.8 }) ?? true {
                let frames = sample.processes.mapValues { Footprint(birth: $0.startedAt, size: $0.footprint) }
                history.append((now, frames))
            }
        }
        guard let earlier = previous, now > earlier.seconds, now - earlier.seconds <= 6 else {
            history = []
            return [:]
        }
        history.removeAll { now - $0.time > 70 }
        var out = [Resource: [Contributor]]()
        for key in [Resource.cpu, .memory, .read, .write] { out[key] = sample.ranking(key, since: earlier) }
        if let baseline = history.last(where: { now - $0.time >= 60 }) {
            var growth = Leaders(limit: 5)
            for (pid, p) in sample.processes {
                guard let old = baseline.bytes[pid], old.birth == p.startedAt, p.footprint > old.size else {
                    continue
                }
                growth.add(Contributor(id: pid, name: p.name, value: Double(p.footprint - old.size)))
            }
            out[.growth] = growth.result
        }
        return out
    }
}
