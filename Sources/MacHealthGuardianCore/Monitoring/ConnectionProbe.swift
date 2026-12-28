import Foundation
import Network

public struct ProbeResult: Sendable {
    public let milliseconds: Double?
    public let timedOut: Bool
    public let message: String
    public init(milliseconds: Double?, timedOut: Bool = false, message: String = "") {
        self.milliseconds = milliseconds
        self.timedOut = timedOut
        self.message = message
    }
}
/// One user-selected TCP endpoint. No HTTP payload, background probes or implicit public target.
@MainActor
public final class ConnectionProbe {
    private var connection: NWConnection?
    private var timer: Task<Void, Never>?
    private var generation = 0
    public init() {}
    public func stop() {
        generation += 1
        timer?.cancel()
        timer = nil
        connection?.cancel()
        connection = nil
    }
    public func check(host: String, port: UInt16 = 443, done: @escaping @MainActor (ProbeResult) -> Void) {
        stop()
        let request = generation
        guard !host.isEmpty, host.utf8.count <= 253,
            host.utf8.allSatisfy({
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                    || [45, 46, 58].contains($0)
            }),
            port != 0, let endpoint = NWEndpoint.Port(rawValue: port)
        else {
            done(ProbeResult(milliseconds: nil, message: "请输入主机名或 IP"))
            return
        }
        let start = ProcessInfo.processInfo.systemUptime
        let conn = NWConnection(host: NWEndpoint.Host(host), port: endpoint, using: .tcp)
        connection = conn
        conn.stateUpdateHandler = { [weak self] state in
            let result: ProbeResult
            switch state {
            case .ready:
                result = ProbeResult(
                    milliseconds: 1000 * (ProcessInfo.processInfo.systemUptime - start), message: "已连接")
            case .failed: result = ProbeResult(milliseconds: nil, message: "连接失败")
            default: return
            }
            Task { @MainActor in
                guard let self, self.generation == request else { return }
                self.stop()
                done(result)
            }
        }
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self, self.generation == request else { return }
            self.stop()
            done(ProbeResult(milliseconds: nil, timedOut: true, message: "连接超时"))
        }
        conn.start(queue: .main)
    }
}
