import AppKit
import SwiftUI

/// Keep the title bar in place when switching between a list and a draft.
@MainActor final class QuickLinkWindow: NSWindow {
    private var fittedHeight: CGFloat
    init(model: MonitorModel, addingAt slot: Int? = nil) {
        let height = QuickLinkEditor.height(count: model.quickLinks.entries.count, editing: slot != nil)
        fittedHeight = height
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 516, height: height),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        title = "管理快捷入口"
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        titleVisibility = .hidden
        isOpaque = false
        backgroundColor = .clear
        isMovableByWindowBackground = true
        let editor = QuickLinkEditor(model.quickLinks, addingAt: slot) { [weak self] height in
            self?.fit(height)
        }
        let host = NSHostingView(rootView: editor.modifier(WindowTheme(model: model)))
        contentView = WindowContainer(host: host, size: NSSize(width: 516, height: height))
        contentMinSize = NSSize(width: 440, height: min(height, 244))
        center()
    }

    private func fit(_ height: CGFloat) {
        guard height != fittedHeight else { return }
        let previous = fittedHeight
        fittedHeight = height
        let minimum = min(height, 244)
        if styleMask.contains(.fullScreen) { return }
        var next = frame
        // Respect extra space explicitly left by the user.
        next.size.height = max(height, next.height > previous + 1 ? next.height : 0)
        if let visible = screen?.visibleFrame {
            next.size.height = min(next.height, visible.height)
            next.origin.y = frame.maxY - next.height
            next = TilePlacement.clamped(next, in: visible)
        }
        contentMinSize = NSSize(width: 440, height: min(minimum, frame.height))
        if next != frame { setFrame(next, display: false) }
        contentMinSize = NSSize(width: 440, height: minimum)
        if let host = contentView?.subviews.first { WindowMotion.reveal(host) }
    }
}
