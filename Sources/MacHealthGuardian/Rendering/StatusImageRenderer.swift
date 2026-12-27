import AppKit
import SwiftUI
import MacHealthGuardianCore

@MainActor
final class StatusImageRenderer {
    private var glyphs: [LoadLevel: NSImage] = [:]
    private var widths: [Meter: CGFloat] = [:]
    private var tintCache: [String: NSImage] = [:]
    private var lastAppearance: NSAppearance.Name?
    private var lastContent = ""
    private var lastProfile: MonitorSettings?
    private var lastLevel = LoadLevel.normal

    func apply(to button: NSStatusBarButton, model: MonitorModel, maximum: CGFloat) {
        let settings = model.preferences
        let p = model.point, level = model.level
        if let previous = lastProfile, previous.style != settings.style, !WindowMotion.reduced {
            button.wantsLayer = true
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.16
            button.layer?.add(fade, forKey: "bar-mode")
        }
        if settings.style != lastProfile?.style || settings.font != lastProfile?.font
            || settings.meters != lastProfile?.meters || settings.legacyColumns != lastProfile?.legacyColumns
            || settings.mascot != lastProfile?.mascot
        {
            widths.removeAll()
            lastProfile = settings
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: settings.font, weight: .semibold)
        let content = NSMutableAttributedString()
        let appearance = button.effectiveAppearance
        let active = level == .normal ? NSColor.labelColor : NSColor(level.color)
        let style = settings.style
        let keys =
            style == .classic
            ? settings.classicColumns + [.temperature, .download, .upload] : settings.meters
        let description =
            level.title + " · "
            + keys.map { $0.title + " " + $0.display(p[$0]) }.joined(separator: "  ")
            + (keys.contains(.temperature) ? "\n" + model.snapshot.hardware.chipTemperature.hint : "")
            + "\n单击打开\(settings.menuClick.title) · ⌥ 单击打开\(settings.menuClick.alternate.title) · 右键显示设置"
        let rateKey =
            style == .classic ? ClassicStatus.speed(p[.download]) + ClassicStatus.speed(p[.upload]) : ""
        let signature =
            "\(rateKey)\(description)|\(maximum)|\(settings.font)|\(style.rawValue)|\(settings.mascot)"
        if appearance.name != lastAppearance {
            tintCache.removeAll()
            lastAppearance = appearance.name
        } else if lastContent == signature {
            return
        }
        lastContent = signature
        if style == .classic {
            button.attributedTitle = NSAttributedString(string: "")
            button.imagePosition = .imageOnly
            button.image = ClassicStatus.render(p, level: level, settings: settings, appearance: appearance)
            button.toolTip = description
            button.setAccessibilityLabel(description)
            lastLevel = level
            return
        }
        if button.image != nil {
            button.image = nil
            button.imagePosition = .noImage
        }
        func text(_ s: String, _ color: NSColor = .labelColor) -> NSAttributedString {
            NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
        }
        func image(_ value: NSImage, height: CGFloat, ratio: CGFloat = 1) -> NSAttributedString {
            let part = NSTextAttachment()
            part.image = value
            part.bounds = NSRect(
                x: 0, y: round((font.capHeight - height) / 2), width: height * ratio, height: height)
            return NSAttributedString(attachment: part)
        }
        func painted(_ icon: NSImage, _ color: NSColor, _ key: String) -> NSImage {
            if let cached = tintCache[key] { return cached }
            let result = NSImage(size: icon.size)
            result.lockFocus()
            appearance.performAsCurrentDrawingAppearance {
                icon.draw(in: NSRect(origin: .zero, size: icon.size))
                color.setFill()
                NSRect(origin: .zero, size: icon.size).fill(using: .sourceAtop)
            }
            result.unlockFocus()
            tintCache[key] = result
            return result
        }
        let chick = settings.mascot && style != .text
        if chick {
            if glyphs[level] == nil, let url = Bundle.main.url(forResource: level.glyph, withExtension: "svg")
            {
                glyphs[level] = NSImage(contentsOf: url)
            }
            if let face = glyphs[level]
                ?? NSImage(systemSymbolName: "bird.fill", accessibilityDescription: level.title)
            {
                content.append(
                    image(
                        painted(face, active, level.rawValue), height: 18, ratio: level == .normal ? 1 : 1.2))
                content.append(text(" "))
            }
        } else if level != .normal {
            content.append(text(level.title + " ", active))
        }
        for (index, k) in settings.meters.enumerated() {
            let group = NSMutableAttributedString()
            if index > 0 { group.append(text("  ")) }
            let value = p[k]
            if !(index == 0 && k == .temperature && chick) {
                if style == .bar {
                    let bar = NSImage(size: NSSize(width: 5, height: 15))
                    bar.lockFocus()
                    NSColor.secondaryLabelColor.withAlphaComponent(0.3).setFill()
                    NSBezierPath(
                        roundedRect: NSRect(x: 0, y: 0, width: 5, height: 15), xRadius: 2, yRadius: 2
                    ).fill()
                    if let value {
                        let scale: Double
                        switch k {
                        case .fan: scale = 5000
                        case .download, .upload, .read, .write: scale = 1_048_576 * 100
                        case .swap: scale = 500
                        default: scale = 100
                        }
                        NSColor(k.tint).setFill()
                        NSBezierPath(
                            roundedRect: NSRect(
                                x: 0, y: 0, width: 5, height: CGFloat(15 * min(1, value / scale))),
                            xRadius: 1.5, yRadius: 1.5
                        ).fill()
                    }
                    bar.unlockFocus()
                    group.append(image(bar, height: 15, ratio: 1 / 3))
                } else if style == .icon,
                    let symbol = NSImage(systemSymbolName: k.symbol, accessibilityDescription: k.title)
                {
                    group.append(
                        image(painted(symbol, .labelColor, k.symbol), height: settings.font, ratio: 1.1))
                } else {
                    group.append(text(k.abbreviation))
                }
                group.append(text(" "))
            }
            let number = text(
                k.display(value, short: true), k == .temperature && level == .hot ? active : .labelColor)
            group.append(number)
            let width = max(number.size().width, widths[k] ?? 0)
            widths[k] = width
            let padding = width - number.size().width
            if padding > 0.5 {
                group.append(image(NSImage(size: NSSize(width: 1, height: 1)), height: 1, ratio: padding))
            }
            if index > 0 && content.size().width + group.size().width > maximum {
                content.append(text(" …"))
                break
            }
            content.append(group)
        }
        button.attributedTitle = content
        button.toolTip = description
        button.setAccessibilityLabel(button.toolTip)
        if lastLevel != level && (level == .heavy || level == .hot)
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        {
            button.wantsLayer = true
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1
            pulse.toValue = 0.52
            pulse.duration = 0.28
            pulse.autoreverses = true
            pulse.repeatCount = level == .hot ? 2 : 1
            button.layer?.add(pulse, forKey: "alert")
        }
        lastLevel = level
    }
}
