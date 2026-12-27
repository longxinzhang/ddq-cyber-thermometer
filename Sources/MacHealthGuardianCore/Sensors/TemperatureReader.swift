import Foundation

final class TemperatureReader: @unchecked Sendable {
    private let smc = AppleSMCReader()
    private let shell: Shell
    private let appleSiliconReader: AppleSiliconTemperatureReader
    private let command: TemperatureCommand?

    init(shell: Shell) {
        self.shell = shell
        self.appleSiliconReader = AppleSiliconTemperatureReader()
        self.command = TemperatureCommand.detect(shell: shell)
    }

    var gpuTemperature: Double? { appleSiliconReader.gpuTemperature }

    func read(refresh: Bool = false) -> ChipTemperature {
        Self.resolve(
            hid: appleSiliconReader.readSensors(refresh: refresh),
            smc: { self.smc?.readNumeric($0) }, command: readCommand)
    }

    static func resolve(
        hid sensors: [TemperatureSensor], smc: (String) -> Double?,
        command: () -> Double?
    ) -> ChipTemperature {
        if !sensors.isEmpty { return ChipTemperature(source: .hid, sensors: sensors) }

        let smcSensors = ["TC0P", "TC0D", "TC0E", "TC0F", "TC0H"].compactMap { key in
            smc(key).flatMap { TemperatureSensor(name: key, celsius: $0) }
        }
        if !smcSensors.isEmpty { return ChipTemperature(source: .smc, sensors: smcSensors) }
        return ChipTemperature(commandReading: command())
    }

    private func readCommand() -> Double? {
        guard let command else { return nil }
        switch command {
        case .osxCPUTemp(let path):
            return Self.lastReasonableNumber(in: shell.run(path, []))
        case .istats(let path):
            return Self.lastReasonableNumber(in: shell.run(path, ["cpu", "temp"]))
        case .smc(let path):
            return Self.lastReasonableNumber(in: shell.run(path, ["-k", "TC0P", "-r"]))
        }
    }

    private static func lastReasonableNumber(in text: String) -> Double? {
        let pattern = #"([0-9]+(?:\.[0-9]+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }

        let range = NSRange(text.startIndex..., in: text)
        let values =
            regex
            .matches(in: text, range: range)
            .compactMap { match -> Double? in
                guard let valueRange = Range(match.range(at: 1), in: text) else { return nil }
                return Double(text[valueRange])
            }

        return values.reversed().first { $0 >= 10 && $0 <= 130 }
    }
}
