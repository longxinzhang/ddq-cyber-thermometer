import Foundation
import Darwin
import XCTest
@testable import MacHealthGuardianCore

final class ProbeTests: XCTestCase {
    @MainActor
    func testInvalidTargetAndCancellation() async {
        let probe = ConnectionProbe()
        var accepted: Bool?
        probe.check(host: "https://invalid.example/path") { accepted = $0.milliseconds != nil }
        XCTAssertEqual(accepted, false)
        probe.stop()
    }

    @MainActor
    func testLocalConnection() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["DDQ_LIVE"] == "1", "Enable local-only TCP test")
        let socketFD = socket(AF_INET, SOCK_STREAM, 0)
        guard socketFD >= 0 else { throw POSIXError(.EBADF) }
        defer { close(socketFD) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(address.sin_len)
        let resultCode = withUnsafeMutablePointer(to: &address) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                guard Darwin.bind(socketFD, $0, length) == 0, listen(socketFD, 2) == 0 else {
                    return Int32(-1)
                }
                return getsockname(socketFD, $0, &length)
            }
        }
        XCTAssertEqual(resultCode, 0)
        let port = UInt16(bigEndian: address.sin_port)
        XCTAssertGreaterThan(port, 0)
        let probe = ConnectionProbe()
        var result: ProbeResult?
        probe.check(host: "127.0.0.1", port: port) { result = $0 }
        for _ in 0..<90 where result == nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNotNil(result?.milliseconds, result?.message ?? "no response")
        result = nil
        probe.check(host: "127.0.0.1", port: port) { result = $0 }
        probe.stop()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(result)
    }
}
