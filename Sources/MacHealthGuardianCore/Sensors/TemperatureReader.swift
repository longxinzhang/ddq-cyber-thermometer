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

    func read() -> Double? {
        if let temperature = appleSiliconReader.readCoreTemperature() {
            return temperature
        }

        if let t = ["TC0P", "TC0D", "TC0E", "TC0F", "TC0H"].compactMap({ smc?.readNumeric($0) }).filter({
            (10...130).contains($0)
        }).max() {
            return t
        }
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
