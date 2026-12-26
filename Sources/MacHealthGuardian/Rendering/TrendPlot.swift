import AppKit
import SwiftUI
import MacHealthGuardianCore

/// Render the small plot directly at the current backing scale. SwiftUI retains
/// only the resulting image, with no live graphics context for each chart.
struct TrendPlot: View, Equatable {
    let size: CGSize
    @Environment(\.displayScale) private var scale
    @Environment(\.colorScheme) private var scheme
    let points: [SamplePoint]
    let meter: Meter
    let secondary: Meter?
    let detailed: Bool
    let ink: Color?
    let comparison: Color?
    let floor: Double
    let ceiling: Double
    static let axisWidth: CGFloat = 63

    // Swift arrays share their storage for an unchanged trace. Moving the
    // cursor or updating the process list need not redraw the chart bitmap.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.size == b.size && a.meter == b.meter && a.secondary == b.secondary
            && a.detailed == b.detailed && a.ink == b.ink && a.comparison == b.comparison
            && a.floor == b.floor && a.ceiling == b.ceiling && a.points == b.points
    }

    var body: some View {
        if let image = makeImage() {
            Image(decorative: image, scale: scale)
                .resizable()
                .interpolation(.high)
        } else {
            Color.clear
        }
    }

    private func makeImage() -> CGImage? {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return nil }
        let pixels = CGSize(width: ceil(size.width * scale), height: ceil(size.height * scale))
        guard pixels.width <= 16384, pixels.height <= 16384,
            let ctx = CGContext(
                data: nil, width: Int(pixels.width), height: Int(pixels.height),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.translateBy(x: 0, y: pixels.height)
        ctx.scaleBy(x: pixels.width / size.width, y: -pixels.height / size.height)
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let area = CGSize(width: max(1, size.width - (detailed ? Self.axisWidth : 0)), height: size.height)
        (appearance ?? NSApp.effectiveAppearance).performAsCurrentDrawingAppearance {
            if detailed {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
                drawAxes(in: ctx, size: area)
                NSGraphicsContext.restoreGraphicsState()
            }
            drawSeries(key: meter, in: ctx, size: area)
            if let secondary { drawSeries(key: secondary, in: ctx, size: area) }
        }
        return ctx.makeImage()
    }

    private func drawAxes(in ctx: CGContext, size: CGSize) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setStrokeColor(NSColor.secondaryLabelColor.withAlphaComponent(0.24).cgColor)
        ctx.setLineDash(phase: 0, lengths: [3, 4])
        ctx.setLineWidth(0.6)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        for i in 0...4 {
            let fraction = CGFloat(i) / 4
            let y = size.height * fraction
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: size.width, y: y))
            ctx.strokePath()
            if i.isMultiple(of: 2) {
                let level = self.ceiling - (self.ceiling - self.floor) * fraction
                let label = self.meter.display(level, short: true) as NSString
                let text = label.size(withAttributes: attributes)
                label.draw(
                    at: CGPoint(
                        x: self.size.width - text.width - 1,
                        y: max(0, min(size.height - text.height, y - text.height / 2))
                    ), withAttributes: attributes)
            }
        }
    }

    private func drawSeries(key: Meter, in ctx: CGContext, size: CGSize) {
        guard let start = self.points.first?.time, let end = self.points.last?.time else { return }
        let primary = key == self.meter
        let tint = (primary ? self.ink : self.comparison) ?? key.tint
        let color = NSColor(tint).usingColorSpace(.sRGB) ?? .labelColor
        let series = PlotPath(
            points: self.points, meter: key, size: size,
            start: start, duration: max(1, end.timeIntervalSince(start)),
            floor: self.floor, ceiling: self.ceiling)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let shades = [
            color.withAlphaComponent(self.ink == nil ? 0.25 : 0.15).cgColor,
            color.withAlphaComponent(0.01).cgColor,
        ]
        if !series.area.isEmpty,
            let gradient = CGGradient(colorsSpace: nil, colors: shades as CFArray, locations: nil)
        {
            ctx.saveGState()
            ctx.addPath(series.area)
            ctx.clip()
            ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            ctx.restoreGState()
        }
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(self.detailed ? 1.9 : 1.5)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        if !primary, self.comparison != nil { ctx.setLineDash(phase: 0, lengths: [3, 3]) }
        ctx.addPath(series.line)
        ctx.strokePath()

        func dot(_ center: CGPoint, _ radius: CGFloat, _ tint: NSColor) {
            ctx.setFillColor(tint.cgColor)
            ctx.fillEllipse(
                in: CGRect(
                    x: center.x - radius, y: center.y - radius,
                    width: radius * 2, height: radius * 2))
        }
        if let latest = series.latest {
            if self.detailed { dot(latest, 6, color.withAlphaComponent(0.18)) }
            dot(latest, self.detailed ? 3 : 1.7, color)
        }

    }
}

/// Retain gaps, including a missing last sample. Never imply a continuous
/// measurement across sleep or a period with unavailable hardware data.
struct PlotPath {
    let line = CGMutablePath()
    let area = CGMutablePath()
    private(set) var latest: CGPoint?

    init(
        points: [SamplePoint], meter: Meter, size: CGSize,
        start: Date, duration: TimeInterval, floor: Double, ceiling: Double
    ) {
        var previous: CGPoint?
        var lastTime: Date?
        let fill = area
        func finish() {
            if let previous {
                fill.addLine(to: CGPoint(x: previous.x, y: size.height))
                fill.closeSubpath()
            }
            previous = nil
        }
        let dx = size.width / duration
        let dy = size.height / (ceiling - floor)
        for sample in points {
            if sample.gap || lastTime.map({ sample.time.timeIntervalSince($0) > 5 }) == true {
                finish()
            }
            lastTime = sample.time
            guard let value = sample[meter] else {
                finish()
                continue
            }
            let point = CGPoint(
                x: sample.time.timeIntervalSince(start) * dx,
                y: size.height - (value - floor) * dy)
            if previous == nil {
                line.move(to: point)
                fill.move(to: CGPoint(x: point.x, y: size.height))
            } else {
                line.addLine(to: point)
            }
            fill.addLine(to: point)
            previous = point
        }
        latest = previous
        finish()
    }
}
