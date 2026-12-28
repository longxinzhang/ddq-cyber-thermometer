import AppKit
import SwiftUI

struct TilePlacement {
    static func clamped(_ frame: NSRect, in bounds: NSRect) -> NSRect {
        NSRect(
            x: max(bounds.minX, min(frame.minX, bounds.maxX - frame.width)),
            y: max(bounds.minY, min(frame.minY, bounds.maxY - frame.height)),
            width: frame.width, height: frame.height)
    }
    static func available(size: NSSize, in screen: NSRect, occupied: [NSRect]) -> NSRect {
        let bounds = screen.insetBy(dx: 14, dy: 14)
        let options = occupied.map { $0.insetBy(dx: -9, dy: -9) }
        var best = clamped(NSRect(origin: bounds.origin, size: size), in: bounds)
        var smallest = CGFloat.infinity
        for x in stride(from: bounds.minX, through: max(bounds.minX, bounds.maxX - size.width), by: 32) {
            for top in stride(
                from: bounds.maxY, through: min(bounds.maxY, bounds.minY + size.height), by: -32)
            {
                let candidate = NSRect(x: x, y: top - size.height, width: size.width, height: size.height)
                let score = options.reduce(CGFloat.zero) { partial, other in
                    let area = other.intersection(candidate)
                    return partial + (area.isNull ? 0 : area.width * area.height)
                }
                if score == 0 { return candidate }
                if score < smallest {
                    smallest = score
                    best = candidate
                }
            }
        }
        return best
    }

    /// Only use rectangles of desktop-level windows. No screen capture or window titles.
    @MainActor static func desktopFrames() -> [NSRect] {
        guard let top = NSScreen.screens.first?.frame.maxY,
            let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        return windows.compactMap { item in
            guard let level = item[kCGWindowLayer as String] as? Int, level < 0,
                let b = item[kCGWindowBounds as String] as? [String: CGFloat],
                let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"],
                (70...1000).contains(w), (65...1000).contains(h)
            else { return nil }
            return NSRect(x: x, y: top - y - h, width: w, height: h)
        }
    }
}

/// Temporary frontmost placement is separate from the user's explicit pin preference.
@MainActor final class MovablePanel: NSPanel {
    var pinned = false
    var coordinateKey = ""
    private var returnTask: Task<Void, Never>?
    private var desktopLevel: NSWindow.Level { NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1) }
    func present(temporarily: Bool) {
        returnTask?.cancel()
        level = (pinned || temporarily) ? .floating : desktopLevel
        orderFrontRegardless()
        if temporarily && !pinned {
            returnTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(12))
                guard !Task.isCancelled, let self, !self.pinned else { return }
                self.level = self.desktopLevel
                self.orderFrontRegardless()
            }
        }
    }
    func startMoving() {
        returnTask?.cancel()
        level = .floating
        orderFrontRegardless()
    }
    func commitPosition() {
        if !coordinateKey.isEmpty {
            UserDefaults.standard.set(NSStringFromPoint(frame.origin), forKey: coordinateKey)
        }
        present(temporarily: false)
    }
    func place(avoiding obstacles: [NSRect], preferSaved: Bool) {
        let current = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let current else { return }
        if preferSaved, let saved = UserDefaults.standard.string(forKey: coordinateKey) {
            let old = NSRect(origin: NSPointFromString(saved), size: frame.size)
            if let display = NSScreen.screens.first(where: { $0.visibleFrame.intersects(old) }) {
                let adjusted = TilePlacement.clamped(old, in: display.visibleFrame)
                if !obstacles.contains(where: { $0.intersects(adjusted) }) {
                    setFrameOrigin(adjusted.origin)
                    return
                }
            }
        }
        setFrameOrigin(
            TilePlacement.available(
                size: frame.size, in: current.visibleFrame,
                occupied: obstacles + TilePlacement.desktopFrames()
            ).origin)
    }
    override func close() {
        returnTask?.cancel()
        super.close()
    }
}

/// A native first-mouse surface keeps tracking across the window edge.
/// Releasing after a drag must never also activate the underlying metric.
struct PanelGrabArea: NSViewRepresentable {
    var click: (() -> Void)?
    func makeNSView(context: Context) -> Handle { Handle(frame: .zero) }
    func updateNSView(_ view: Handle, context: Context) { view.click = click }
    final class Handle: NSView {
        var click: (() -> Void)?
        private var start: NSPoint?
        private var frameAtStart = NSRect.zero
        private var dragging = false
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) {
            guard let panel = window as? MovablePanel else { return }
            frameAtStart = panel.frame
            start = panel.convertPoint(toScreen: event.locationInWindow)
            dragging = false
        }
        override func mouseDragged(with event: NSEvent) {
            guard let start, let panel = window as? MovablePanel else { return }
            let pointer = panel.convertPoint(toScreen: event.locationInWindow)
            let dx = pointer.x - start.x, dy = pointer.y - start.y
            if !dragging {
                guard hypot(dx, dy) >= 3 else { return }
                dragging = true
                panel.startMoving()
            }
            let proposed = frameAtStart.offsetBy(dx: dx, dy: dy)
            panel.setFrameOrigin(proposed.origin)
        }
        override func mouseUp(with event: NSEvent) {
            guard start != nil, let panel = window as? MovablePanel else { return }
            start = nil
            if dragging {
                dragging = false
                if let display = panel.screen ?? NSScreen.main {
                    panel.setFrameOrigin(TilePlacement.clamped(panel.frame, in: display.visibleFrame).origin)
                }
                panel.commitPosition()
            } else {
                click?()
            }
        }
    }
}
