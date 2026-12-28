import Foundation

public enum ProcessCPUState: Sendable {
    case sampling
    case ready([ProcessCPUUsage])
    case unavailable
}

@MainActor
public final class ProcessCPUMonitor {
    public var onUpdate: ((ProcessCPUState) -> Void)?

    public var onRanks: (([Resource: [Contributor]]) -> Void)?
    private var samplingTask: Task<Void, Never>?

    public init() {}

    public func start() {
        stop()
        onUpdate?(.sampling)

        samplingTask = Task.detached(priority: .utility) { [weak self] in
            var ranks = ProcessRanks()
            var previous: ProcessCPUSample?
            while !Task.isCancelled, self != nil {
                let delay: Duration
                do {
                    let current = try ProcessCPUSampler().sample(reusing: previous)
                    let table = ranks.push(current)
                    try Task.checkCancellation()
                    await self?.publish(table, first: previous == nil)
                    delay = previous == nil ? .seconds(1) : .seconds(2)
                    previous = current
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    await self?.publish(nil, first: false)
                    previous = nil
                    ranks = ProcessRanks()
                    delay = .seconds(2)
                }

                do {
                    try await Task.sleep(for: delay)
                } catch {
                    return
                }
            }
        }
    }

    private func publish(_ table: [Resource: [Contributor]]?, first: Bool) {
        guard !Task.isCancelled else { return }
        onRanks?(table ?? [:])
        guard let table else {
            onUpdate?(.unavailable)
            return
        }
        if !first {
            let top = (table[.cpu] ?? []).prefix(3).map {
                ProcessCPUUsage(pid: $0.id, name: $0.name, cpuUsage: $0.value)
            }
            onUpdate?(.ready(top))
        }
    }

    public func stop() {
        samplingTask?.cancel()
        samplingTask = nil
    }
}
