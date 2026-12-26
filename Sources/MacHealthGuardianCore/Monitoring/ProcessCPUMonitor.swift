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

        samplingTask = Task { [weak self] in
            var ranks = ProcessRanks()
            var previous: ProcessCPUSample?
            while !Task.isCancelled, self != nil {
                let delay: Duration
                do {
                    let current = try await Task.detached(priority: .utility) { [previous] in
                        try ProcessCPUSampler().sample(reusing: previous)
                    }.value
                    try Task.checkCancellation()

                    let table = ranks.push(current)
                    self?.onRanks?(table)
                    if previous != nil {
                        let top = (table[.cpu] ?? []).prefix(3).map {
                            ProcessCPUUsage(pid: $0.id, name: $0.name, cpuUsage: $0.value)
                        }
                        self?.onUpdate?(.ready(top))
                        delay = .seconds(2)
                    } else {
                        delay = .seconds(1)
                    }
                    previous = current
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.onUpdate?(.unavailable)
                    previous = nil
                    ranks = ProcessRanks()
                    self?.onRanks?([:])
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

    public func stop() {
        samplingTask?.cancel()
        samplingTask = nil
    }
}
