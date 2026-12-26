import Foundation
import Darwin

/// Optional Apple Silicon energy counters. Keep this nonpublic ABI separate from system power (PSTR).
final class EnergyReader {
    typealias Group = @convention(c) (CFString, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFDictionary>?
    typealias Subscribe =
        @convention(c) (
            CFTypeRef?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64,
            CFTypeRef?
        ) -> Unmanaged<CFTypeRef>?
    typealias Sample = @convention(c) (CFTypeRef, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    typealias Field = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    typealias Counter = @convention(c) (CFDictionary, Int32) -> Int64

    private let subscription: CFTypeRef
    private let channels: CFMutableDictionary
    private let sample: Sample
    private let name: Field
    private let unit: Field
    private let value: Counter
    private var selection: [(Int, String, String)] = []
    private var previous = [String: (Double, Double, Double?)]()
    nonisolated(unsafe) private static let library: UnsafeMutableRawPointer? = dlopen(
        "/usr/lib/libIOReport.dylib", RTLD_LAZY | RTLD_LOCAL)
    private static func function<T>(_ symbol: String, _ type: T.Type) -> T? {
        guard let library, let address = dlsym(library, symbol) else { return nil }
        return unsafeBitCast(address, to: type)
    }

    init?() {
        guard let group = Self.function("IOReportCopyChannelsInGroup", Group.self),
            let subscribe = Self.function("IOReportCreateSubscription", Subscribe.self),
            let sample = Self.function("IOReportCreateSamples", Sample.self),
            let name = Self.function("IOReportChannelGetChannelName", Field.self),
            let unit = Self.function("IOReportChannelGetUnitLabel", Field.self),
            let value = Self.function("IOReportSimpleGetIntegerValue", Counter.self),
            let found = group("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue(),
            let channels = CFDictionaryCreateMutableCopy(nil, 0, found)
        else { return nil }
        var selected: Unmanaged<CFMutableDictionary>?
        guard let sub = subscribe(nil, channels, &selected, 0, nil)?.takeRetainedValue() else { return nil }
        self.channels = selected?.takeRetainedValue() ?? channels
        self.subscription = sub
        self.sample = sample
        self.name = name
        self.unit = unit
        self.value = value
    }

    static func joules(_ value: Int64, unit: String) -> Double? {
        guard value >= 0 else { return nil }
        switch unit {
        case "J": return Double(value)
        case "mJ": return Double(value) * 1e-3
        case "uJ", "µJ", "μJ": return Double(value) * 1e-6
        case "nJ": return Double(value) * 1e-9
        default: return nil
        }
    }
    func read(at time: Double, reset: Bool) -> (cpu: Double?, gpu: Double?) {
        guard let packet = sample(subscription, channels, nil)?.takeRetainedValue() as? [String: Any],
            let list = packet["IOReportChannels"] as? [NSDictionary]
        else {
            previous.removeAll()
            return (nil, nil)
        }
        if selection.isEmpty || reset {
            selection = list.enumerated().compactMap { idx, item in
                let row = item as CFDictionary
                guard let key = name(row)?.takeUnretainedValue() as String?,
                    let kind = ["CPU", "GPU"].first(where: { key.hasSuffix($0 + " Energy") }),
                    let label = unit(row)?.takeUnretainedValue() as String?
                else { return nil }
                return (idx, kind, label)
            }
        }
        var totals = [String: Double]()
        for (idx, kind, label) in selection {
            guard idx < list.count else {
                selection = []
                previous.removeAll()
                return (nil, nil)
            }
            let row = list[idx] as CFDictionary
            guard let key = name(row)?.takeUnretainedValue() as String?, key.hasSuffix(kind + " Energy"),
                let energy = Self.joules(value(row, 0), unit: label)
            else {
                selection = []
                previous.removeAll()
                return (nil, nil)
            }
            totals[kind, default: 0] += energy
        }
        if reset { previous.removeAll() }
        func watts(_ key: String) -> Double? {
            guard let end = totals[key] else {
                previous[key] = nil
                return nil
            }
            guard let (last, start, prior) = previous[key], end >= start, time > last, time - last <= 5 else {
                previous[key] = (time, end, nil)
                return nil
            }
            if end == start && time - last < 3 { return prior }
            let w = (end - start) / (time - last)
            let result = w < 1000 && (key != "CPU" || w > 0) ? w : nil
            previous[key] = (time, end, result)
            return result
        }
        return (watts("CPU"), watts("GPU"))
    }
}
