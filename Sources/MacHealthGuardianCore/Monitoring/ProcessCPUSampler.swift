import Darwin
import Foundation

struct ProcessCPUReading: Sendable {
    let name: String
    let startedAt: UInt64
    let userTicks: UInt64
    let systemTicks: UInt64
    var footprint: UInt64 = 0
    var read: UInt64 = 0
    var write: UInt64 = 0
}

public struct ProcessCPUSample: Sendable {
    let uptimeTicks: UInt64
    let processes: [Int32: ProcessCPUReading]

    public func topProcesses(since previous: ProcessCPUSample, limit: Int = 3) -> [ProcessCPUUsage] {
        ranking(.cpu, since: previous, limit: limit).map {
            ProcessCPUUsage(pid: $0.id, name: $0.name, cpuUsage: $0.value)
        }
    }
}

public struct ProcessCPUSampler: Sendable {
    public init() {}

    public func sample(reusing previous: ProcessCPUSample? = nil) throws -> ProcessCPUSample {
        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else { throw ProcessCPUReadError.unavailable }

        var pids = [pid_t](repeating: -1, count: Int(estimatedCount) + 128)
        let count = pids.withUnsafeMutableBytes { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count))
        }
        guard count > 0 else { throw ProcessCPUReadError.unavailable }

        var processes: [Int32: ProcessCPUReading] = [:]
        processes.reserveCapacity(Int(count))
        var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        for pid in pids.prefix(min(Int(count), pids.count)) where pid >= 0 {
            try Task.checkCancellation()
            var usage = rusage_info_v2()
            let result = withUnsafeMutablePointer(to: &usage) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
                }
            }
            guard result == 0, usage.ri_proc_exit_abstime == 0 else { continue }

            // An exited process can hand its PID to a new one between scans.
            let name: String
            if let old = previous?.processes[pid], old.startedAt == usage.ri_proc_start_abstime {
                name = old.name
            } else {
                name = processName(for: pid, pathBuffer: &pathBuffer)
            }
            processes[pid] = ProcessCPUReading(
                name: name,
                startedAt: usage.ri_proc_start_abstime,
                userTicks: usage.ri_user_time,
                systemTicks: usage.ri_system_time,
                footprint: usage.ri_phys_footprint, read: usage.ri_diskio_bytesread,
                write: usage.ri_diskio_byteswritten
            )
        }
        guard !processes.isEmpty else { throw ProcessCPUReadError.unavailable }

        // rusage CPU counters and mach_absolute_time share the same platform timebase.
        return ProcessCPUSample(
            uptimeTicks: mach_absolute_time(),
            processes: processes
        )
    }

    private func processName(for pid: pid_t, pathBuffer: inout [CChar]) -> String {
        let pathLength = pathBuffer.withUnsafeMutableBytes { buffer in
            proc_pidpath(pid, buffer.baseAddress, UInt32(buffer.count))
        }
        if pathLength > 0 {
            let bytes = pathBuffer.prefix(Int(pathLength)).prefix { $0 != 0 }
            let start = bytes.lastIndex(of: 47).map { $0 + 1 } ?? bytes.startIndex
            if start < bytes.endIndex { return decodedString(bytes[start...]) }
        }

        var nameBuffer = [CChar](repeating: 0, count: 256)
        let nameLength = nameBuffer.withUnsafeMutableBytes { buffer in
            proc_name(pid, buffer.baseAddress, UInt32(buffer.count))
        }
        if nameLength > 0 {
            let name = decodedString(nameBuffer.prefix(Int(nameLength)))
            if !name.isEmpty { return name }
        }
        return "PID \(pid)"
    }

    private func decodedString(_ buffer: ArraySlice<CChar>) -> String {
        buffer.withUnsafeBytes { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

private enum ProcessCPUReadError: Error {
    case unavailable
}
