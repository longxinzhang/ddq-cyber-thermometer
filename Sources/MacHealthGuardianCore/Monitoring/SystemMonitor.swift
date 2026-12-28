import Foundation

@MainActor
public final class SystemMonitor {
    public var onSnapshot: ((SystemSnapshot) -> Void)?

    private let sampler = SystemSampler()
    private var timer: Timer?
    private var isRefreshing = false
    private var generation = 0
    public private(set) var interval: TimeInterval = 1

    public init() {}

    public func start() {
        guard timer == nil else { return }
        refresh()
        schedule()
    }
    public func changeInterval(_ seconds: TimeInterval) {
        let next = max(1, min(3, seconds))
        guard interval != next else { return }
        let faster = next < interval
        interval = next
        if timer != nil {
            timer?.invalidate()
            schedule()
            if faster { refresh() }
        }
    }
    private func schedule() {
        let scheduled = Timer(fire: Date().addingTimeInterval(interval), interval: interval, repeats: true) {
            [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        scheduled.tolerance = interval * 0.06
        RunLoop.main.add(scheduled, forMode: .common)
        timer = scheduled
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        generation += 1
        isRefreshing = false
    }

    public func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        let current = generation

        DispatchQueue.global(qos: .utility).async { [sampler, weak self] in
            let snapshot = sampler.sample()
            DispatchQueue.main.async { [weak self] in
                guard let self, current == self.generation else { return }
                self.isRefreshing = false
                self.onSnapshot?(snapshot)
            }
        }
    }
}
