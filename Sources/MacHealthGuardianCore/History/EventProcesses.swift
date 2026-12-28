import Foundation

/// Deliberately exclude the PID, executable path, arguments and the full process list.
public struct EventProcesses: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public let name: String
        public let value: Double
        init(_ row: Contributor) {
            let leaf = row.name.split(separator: "/").last.map(String.init) ?? "进程"
            name = String(
                leaf.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(48))
            value = row.value
        }
    }
    public let sampledAt: Date
    public let cpu: [Entry]
    public let memory: [Entry]
    public let read: [Entry]
    public let write: [Entry]

    public init(sampledAt: Date, rankings: [Resource: [Contributor]]) {
        self.sampledAt = sampledAt
        func top(_ key: Resource) -> [Entry] {
            (rankings[key] ?? []).filter { $0.value.isFinite && $0.value > 0 }.prefix(3).map(Entry.init)
        }
        cpu = top(.cpu)
        memory = top(.memory)
        read = top(.read)
        write = top(.write)
    }

    public subscript(_ kind: Resource) -> [Entry] {
        switch kind {
        case .cpu: cpu
        case .memory: memory
        case .read: read
        case .write: write
        case .growth: []
        }
    }

    public static func capture() async throws -> EventProcesses {
        let sampler = ProcessCPUSampler()
        let base = try sampler.sample()
        try await Task.sleep(for: .seconds(1))
        try Task.checkCancellation()
        let current = try sampler.sample(reusing: base)
        var history = ProcessRanks()
        _ = history.push(base)
        return EventProcesses(sampledAt: Date(), rankings: history.push(current))
    }
}
