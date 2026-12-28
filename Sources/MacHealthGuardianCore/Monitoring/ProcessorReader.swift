import Foundation
import Darwin

extension CPUTicks {
    func change(from old: Self) -> ProcessorBreakdown? {
        guard user >= old.user, system >= old.system, nice >= old.nice, idle >= old.idle else { return nil }
        let app = Double(user - old.user) + Double(nice - old.nice)
        let kernel = Double(system - old.system)
        let total = app + kernel + Double(idle - old.idle)
        guard total > 0 else { return nil }
        return ProcessorBreakdown(user: app / total * 100, system: kernel / total * 100)
    }
}

struct ProcessorReader {
    private var last = CPUTicks.current()
    private var perCore: [CPUTicks] = []

    mutating func read(reset: Bool, into values: inout HardwareSnapshot) {
        let latest = CPUTicks.current()
        let cores = Self.readCores()
        defer {
            last = latest
            perCore = cores
        }
        if !reset, let last, let latest { values.cpu = latest.change(from: last) }
        values.hasCPUReading = values.cpu != nil
        guard !reset, cores.count == perCore.count else { return }
        values.cores = zip(cores, perCore).map { $0.change(from: $1)?.total ?? 0 }
    }

    private static func readCores() -> [CPUTicks] {
        var count: natural_t = 0
        var data: processor_info_array_t?
        var size: mach_msg_type_number_t = 0
        guard
            host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &data, &size)
                == KERN_SUCCESS, let data
        else { return [] }
        defer {
            vm_deallocate(
                mach_task_self_, vm_address_t(bitPattern: data),
                vm_size_t(size) * UInt(MemoryLayout<integer_t>.stride))
        }
        guard size >= count * UInt32(CPU_STATE_MAX) else { return [] }
        return (0..<Int(count)).map { index in
            func ticks(_ state: Int32) -> UInt64 {
                UInt64(UInt32(bitPattern: data[index * Int(CPU_STATE_MAX) + Int(state)]))
            }
            return CPUTicks(
                user: ticks(CPU_STATE_USER), nice: ticks(CPU_STATE_NICE), system: ticks(CPU_STATE_SYSTEM),
                idle: ticks(CPU_STATE_IDLE))
        }
    }
}
