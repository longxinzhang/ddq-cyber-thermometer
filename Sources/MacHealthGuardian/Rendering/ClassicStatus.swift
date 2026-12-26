import AppKit
import MacHealthGuardianCore

/// A fixed-width status item. Reserve space for three temperature digits and both speed suffixes.
@MainActor
enum ClassicStatus {
    static let columns: [Meter] = [.pressure, .memory, .cpu]
    static func speed(_ rate: Double?) -> String {
        guard let rate, rate.isFinite, rate >= 0 else { return "—" }
        if rate == 0 { return "0 KB" }
        var n = rate
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var i = 0
        while n >= 999.5 && i < units.count - 1 {
            n /= 1000
            i += 1
        }
        if n > 999 { return ">999PB" }
        let format = i == 0 || n >= 99.95 ? "%.0f" : n >= 9.995 ? "%.1f" : "%.2f"
        return String(format: format, n) + units[i]
    }

    static func render(
        _ point: SamplePoint, level: LoadLevel, settings: MonitorSettings, appearance: NSAppearance
    ) -> NSImage {
        let columns = settings.classicColumns
        let label = NSFont.monospacedDigitSystemFont(ofSize: settings.font, weight: .semibold)
        let small = NSFont.monospacedDigitSystemFont(
            ofSize: min(9.0, max(8.0, settings.font * 0.67)), weight: .semibold)
        let group = CGFloat(columns.count * 5 + 4)
        let temp = ceil(("100°" as NSString).size(withAttributes: [.font: label]).width)
        let speedWidth = ceil(("↓99.9MB" as NSString).size(withAttributes: [.font: small]).width) + 3
        let x = group + 2 + temp + 2
        let image = NSImage(size: NSSize(width: x + speedWidth, height: 22))
        image.lockFocus()
        appearance.performAsCurrentDrawingAppearance {
            let box = NSRect(x: 0.5, y: 3.5, width: group - 1, height: 15)
            let outline = NSBezierPath(roundedRect: box, xRadius: 3, yRadius: 3)
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            outline.fill()
            NSColor.labelColor.withAlphaComponent(0.55).setStroke()
            outline.lineWidth = 0.8
            outline.stroke()
            for (i, k) in columns.enumerated() {
                let pos = 2.5 + CGFloat(i * 5)
                NSColor.labelColor.withAlphaComponent(0.13).setFill()
                let background = NSRect(x: pos, y: 5.2, width: 4, height: 11.6)
                NSBezierPath(roundedRect: background, xRadius: 1, yRadius: 1).fill()
                guard let value = point[k], value > 0 else { continue }
                let warning = k == .pressure ? 55.0 : k == .memory ? 82 : 55
                let critical = k == .pressure ? 80.0 : k == .memory ? 92 : 85
                let color: NSColor =
                    value >= critical
                    ? .systemRed
                    : value >= warning ? .systemOrange : k == .memory ? .systemBlue : .systemGreen
                color.setFill()
                let fill = NSRect(x: pos, y: 5.2, width: 4, height: max(1.6, 11.6 * min(value / 100, 1)))
                NSBezierPath(roundedRect: fill, xRadius: 0.9, yRadius: 0.9).fill()
            }
            func printLine(
                _ text: String, at left: CGFloat, mid: CGFloat, font: NSFont, color: NSColor,
                centered: Bool = false
            ) {
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let size = (text as NSString).size(withAttributes: attributes)
                let pos = NSPoint(x: centered ? left - size.width / 2 : left, y: mid - size.height / 2)
                (text as NSString).draw(at: pos, withAttributes: attributes)
            }
            let tone: NSColor = level == .hot ? .systemRed : level == .heavy ? .systemOrange : .labelColor
            printLine(
                Meter.temperature.display(point[.temperature], short: true), at: group + 2 + temp / 2,
                mid: 11, font: label, color: tone, centered: true)
            printLine("↓" + speed(point[.download]), at: x, mid: 16.0, font: small, color: .labelColor)
            printLine("↑" + speed(point[.upload]), at: x, mid: 6.0, font: small, color: .labelColor)
        }
        image.unlockFocus()
        image.isTemplate = false
        return image
    }
}
