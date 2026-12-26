import Darwin
import Foundation

final class MemorySampler: @unchecked Sendable {
    private var previous: (UInt64, Double)?
    private(set) var valid = false
    private(set) var swapValid = false

    func sample(at time: Double, reset: Bool) -> MemorySnapshot {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vm) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        valid = result == KERN_SUCCESS
        guard valid else {
            previous = nil
            return .empty
        }
        let factor = Double(getpagesize()) / 1_073_741_824
        let totalGB = Machine.physicalMemory
        let freeGB = (Double(vm.free_count) + Double(vm.purgeable_count)) * factor
        let inactiveGB = Double(vm.inactive_count) * factor
        let wiredGB = Double(vm.wire_count) * factor
        let compressedGB = Double(vm.compressor_page_count) * factor
        let activeGB = Double(vm.active_count) * factor
        let availableGB = min(totalGB, freeGB + inactiveGB * 0.65)
        let usedGB = totalGB - availableGB
        let usedPercent = usedGB / totalGB * 100
        var swap = xsw_usage()
        var bytes = MemoryLayout.size(ofValue: swap)
        swapValid = sysctlbyname("vm.swapusage", &swap, &bytes, nil, 0) == 0
        let swapUsedGB = Double(swap.xsu_used) / 1_073_741_824
        let swapOutsPerSecond =
            HardwareReader.rate(vm.swapouts, reset ? nil : previous?.0, previous.map { time - $0.1 }) ?? 0
        previous = (vm.swapouts, time)

        let pressure = MemoryPressureCalculator.calculate(
            totalGB: totalGB,
            availableGB: availableGB,
            compressedGB: compressedGB,
            wiredGB: wiredGB,
            swapUsedGB: swapUsedGB,
            swapOutsPerSecond: swapOutsPerSecond
        )

        return MemorySnapshot(
            totalGB: totalGB,
            usedGB: usedGB,
            usedPercent: usedPercent,
            availableGB: availableGB,
            activeGB: activeGB,
            wiredGB: wiredGB,
            compressedGB: compressedGB,
            pressure: pressure
        )
    }

}
